import Foundation

public enum AppGroupStoreError: Error, Equatable, Sendable {
    /// The App Group container does not exist (missing entitlement, or a wrong group id).
    case containerUnavailable(appGroup: String)
    /// A SQLite call failed. `code` is the SQLite result code.
    case sqlite(code: Int32, message: String)
    /// The file was written by a newer build. Opening it could corrupt it, so the store refuses.
    case schemaTooNew(version: Int)
    /// A row did not match the expected column types.
    case corruptRow(table: String)
}

/// Local store in the App Group container, shared by the app and the Notification Service Extension.
///
/// Each process opens its own connection to the same file. WAL lets readers run during a write, and
/// the busy timeout makes a writer wait for the other process. Every public method is one short transaction.
///
/// Channel rules:
/// - `insert(_:)` never creates a channel row. An event for an unknown channel is kept, so it still counts
///   in the 24 h summary, but the channel is not recreated. A channel deleted locally therefore stays
///   deleted when a late push arrives.
/// - `sync(remote:)` is authoritative for which channels exist. A channel missing from the server list is
///   removed together with its events. A deleted channel is not resurrected, because the server no longer lists it.
public actor AppGroupStore {
    static let currentSchemaVersion = 2
    static let maxEventsPerChannel = 100
    static let retention: TimeInterval = 30 * 24 * 60 * 60
    static let databaseFileName = "noti.sqlite"

    private static let globalSnoozeKey = "global_snooze_until"
    private static let channelColumns =
        "hook_token, name, webhook_url, snoozed_until, last_level, last_message, last_event_at, created_at, open_target"
    private static let eventColumns =
        "id, hook_token, channel_name, level, title, body, url, received_at, is_read, subtitle, card, open_path"

    /// Schema 2 is additive (docs/CONTRACT-RICH.md). Existing rows keep NULL in the new columns.
    private static let schemaV2 = """
        ALTER TABLE events ADD COLUMN subtitle TEXT;
        ALTER TABLE events ADD COLUMN card TEXT;
        ALTER TABLE events ADD COLUMN open_path TEXT;
        ALTER TABLE channels ADD COLUMN open_target TEXT;
        """

    private static let schemaV1 = """
        CREATE TABLE channels (
          hook_token TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          webhook_url TEXT NOT NULL,
          snoozed_until REAL,
          last_level TEXT NOT NULL DEFAULT 'idle',
          last_message TEXT,
          last_event_at REAL,
          created_at REAL NOT NULL
        );
        -- No foreign key from events: events of an unknown channel are kept on purpose (see the type comment).
        CREATE TABLE events (
          id TEXT PRIMARY KEY,
          hook_token TEXT NOT NULL,
          channel_name TEXT NOT NULL,
          level TEXT NOT NULL,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          url TEXT,
          received_at REAL NOT NULL,
          is_read INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX events_by_channel ON events(hook_token, received_at);
        CREATE INDEX events_by_time ON events(received_at);
        CREATE TABLE meta (key TEXT PRIMARY KEY, value REAL);
        """

    private let database: SQLiteDatabase

    public init(databaseURL: URL) throws {
        database = try SQLiteDatabase(path: databaseURL.path)
        try database.exec("PRAGMA journal_mode = WAL")
        try database.exec("PRAGMA synchronous = NORMAL")
        try Self.migrate(database)
        // Set after migration, because the -wal and -shm files exist only once something has been written.
        try Self.applyFileProtection(to: databaseURL)
    }

    /// Opens `noti.sqlite` inside the App Group container.
    public static func open(appGroup: String) throws -> AppGroupStore {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw AppGroupStoreError.containerUnavailable(appGroup: appGroup)
        }
        return try AppGroupStore(databaseURL: container.appendingPathComponent(databaseFileName))
    }

    func schemaVersion() throws -> Int {
        try database.userVersion()
    }

    // MARK: Channels

    /// Newest created first.
    public func channels() throws -> [LocalChannel] {
        try database.rows("SELECT \(Self.channelColumns) FROM channels ORDER BY created_at DESC, hook_token") {
            try Self.channel(from: $0)
        }
    }

    public func channel(_ hookToken: String) throws -> LocalChannel? {
        try database.rows(
            "SELECT \(Self.channelColumns) FROM channels WHERE hook_token = ?",
            [.text(hookToken)]
        ) { try Self.channel(from: $0) }.first
    }

    /// Replaces the set of channels with `remote`. Removes channels that are missing and their events.
    /// Keeps the `last*` fields of channels that remain.
    public func sync(remote: [RemoteChannel]) throws {
        try database.transaction { () throws -> Void in
            let keep = Set(remote.map(\.hookToken))
            let existing = try database.rows("SELECT hook_token FROM channels") { $0.text(0) }
            for hookToken in existing.compactMap({ $0 }) where !keep.contains(hookToken) {
                try database.run("DELETE FROM events WHERE hook_token = ?", [.text(hookToken)])
                try database.run("DELETE FROM channels WHERE hook_token = ?", [.text(hookToken)])
            }
            for channel in remote {
                try upsertRow(channel)
            }
            try backfillLastFields()
        }
    }

    public func upsert(_ remote: RemoteChannel) throws {
        try database.transaction { () throws -> Void in
            try upsertRow(remote)
            try backfillLastFields()
        }
    }

    /// Sets or clears the channel's tap target. It stays on this device: `sync(remote:)` never changes it.
    public func setTarget(_ target: ChannelTarget?, for hookToken: String) throws {
        let json = try target.map { target -> SQLiteValue in
            let data = try JSONEncoder().encode(target)
            return .text(String(decoding: data, as: UTF8.self))
        } ?? .null
        try database.run("UPDATE channels SET open_target = ? WHERE hook_token = ?", [json, .text(hookToken)])
    }

    public func setSnooze(_ until: Date?, for hookToken: String) throws {
        try database.run(
            "UPDATE channels SET snoozed_until = ? WHERE hook_token = ?",
            [.date(until), .text(hookToken)]
        )
    }

    /// Removes the channel and all of its events.
    public func deleteChannel(_ hookToken: String) throws {
        try database.transaction { () throws -> Void in
            try database.run("DELETE FROM events WHERE hook_token = ?", [.text(hookToken)])
            try database.run("DELETE FROM channels WHERE hook_token = ?", [.text(hookToken)])
        }
    }

    // MARK: Events

    /// Idempotent by `id`. Returns false for a duplicate. Updates the channel's `last*` fields only when
    /// this event is newer. Prunes that channel to its newest 100 events.
    @discardableResult
    public func insert(_ event: LocalEvent) throws -> Bool {
        try database.transaction { () throws -> Bool in
            let inserted = try database.run(
                """
                INSERT INTO events (\(Self.eventColumns))
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO NOTHING
                """,
                Self.values(for: event)
            ) > 0
            guard inserted else { return false }

            let receivedAt = SQLiteValue.double(event.receivedAt.timeIntervalSince1970)
            try database.run(
                """
                UPDATE channels SET last_level = ?, last_message = ?, last_event_at = ?
                WHERE hook_token = ? AND (last_event_at IS NULL OR last_event_at < ?)
                """,
                [
                    .text(event.level.rawValue),
                    .text(event.headline),
                    receivedAt,
                    .text(event.hookToken),
                    receivedAt,
                ]
            )
            try pruneChannel(event.hookToken)
            return true
        }
    }

    /// Newest first.
    public func events(for hookToken: String, limit: Int) throws -> [LocalEvent] {
        try database.rows(
            "SELECT \(Self.eventColumns) FROM events WHERE hook_token = ? ORDER BY received_at DESC, id LIMIT ?",
            [.text(hookToken), .int(Int64(limit))]
        ) { try Self.event(from: $0) }
    }

    /// Events received at or after `since`, across all channels, newest first.
    public func events(since: Date) throws -> [LocalEvent] {
        try database.rows(
            "SELECT \(Self.eventColumns) FROM events WHERE received_at >= ? ORDER BY received_at DESC, id",
            [.double(since.timeIntervalSince1970)]
        ) { try Self.event(from: $0) }
    }

    public func markRead(hookToken: String) throws {
        try database.run(
            "UPDATE events SET is_read = 1 WHERE hook_token = ? AND is_read = 0",
            [.text(hookToken)]
        )
    }

    /// Deletes events whose channel no longer exists. One statement, so a channel created meanwhile is safe.
    public func purgeOrphanEvents() throws {
        try database.run("DELETE FROM events WHERE hook_token NOT IN (SELECT hook_token FROM channels)")
    }

    // MARK: Global snooze

    public func globalSnooze() throws -> Date? {
        let values = try database.rows(
            "SELECT value FROM meta WHERE key = ?",
            [.text(Self.globalSnoozeKey)]
        ) { $0.double(0) }
        return (values.first ?? nil).map { Date(timeIntervalSince1970: $0) }
    }

    public func setGlobalSnooze(_ until: Date?) throws {
        try database.transaction { () throws -> Void in
            guard let until else {
                try database.run("DELETE FROM meta WHERE key = ?", [.text(Self.globalSnoozeKey)])
                return
            }
            try database.run(
                "INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                [.text(Self.globalSnoozeKey), .double(until.timeIntervalSince1970)]
            )
        }
    }

    /// Drops events older than 30 days, then keeps the newest 100 per channel.
    public func prune(now: Date) throws {
        try database.transaction { () throws -> Void in
            let cutoff = now.addingTimeInterval(-Self.retention).timeIntervalSince1970
            try database.run("DELETE FROM events WHERE received_at < ?", [.double(cutoff)])
            try database.run(
                """
                DELETE FROM events WHERE rowid IN (
                  SELECT rowid FROM (
                    SELECT rowid, ROW_NUMBER() OVER (PARTITION BY hook_token ORDER BY received_at DESC) AS position
                    FROM events
                  ) WHERE position > ?
                )
                """,
                [.int(Int64(Self.maxEventsPerChannel))]
            )
        }
    }

    // MARK: Private

    private func upsertRow(_ remote: RemoteChannel) throws {
        try database.run(
            """
            INSERT INTO channels (hook_token, name, webhook_url, snoozed_until, created_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(hook_token) DO UPDATE SET
              name = excluded.name,
              webhook_url = excluded.webhook_url,
              snoozed_until = excluded.snoozed_until,
              created_at = excluded.created_at
            """,
            [
                .text(remote.hookToken),
                .text(remote.name),
                .text(remote.webhookURL.absoluteString),
                .date(remote.snoozedUntil),
                .double(remote.createdAt.timeIntervalSince1970),
            ]
        )
    }

    /// A channel that appears after its events arrived takes the newest event as its `last*` fields.
    private func backfillLastFields() throws {
        try database.run(
            """
            UPDATE channels SET
              last_level = (SELECT level FROM events e WHERE e.hook_token = channels.hook_token
                            ORDER BY received_at DESC, id LIMIT 1),
              last_message = (SELECT CASE WHEN title = channel_name AND body <> '' THEN body ELSE title END FROM events e
                              WHERE e.hook_token = channels.hook_token ORDER BY received_at DESC, id LIMIT 1),
              last_event_at = (SELECT received_at FROM events e WHERE e.hook_token = channels.hook_token
                               ORDER BY received_at DESC, id LIMIT 1)
            WHERE last_event_at IS NULL
              AND EXISTS (SELECT 1 FROM events e WHERE e.hook_token = channels.hook_token)
            """
        )
    }

    private func pruneChannel(_ hookToken: String) throws {
        try database.run(
            """
            DELETE FROM events WHERE hook_token = ? AND id NOT IN (
              SELECT id FROM events WHERE hook_token = ? ORDER BY received_at DESC, id LIMIT ?
            )
            """,
            [.text(hookToken), .text(hookToken), .int(Int64(Self.maxEventsPerChannel))]
        )
    }

    private static func migrate(_ database: SQLiteDatabase) throws {
        try database.transaction { () throws -> Void in
            // BEGIN IMMEDIATE means two processes cannot both run the migration.
            let version = try database.userVersion()
            guard version <= currentSchemaVersion else {
                throw AppGroupStoreError.schemaTooNew(version: version)
            }
            if version < 1 {
                try database.exec(schemaV1)
            }
            if version < 2 {
                try database.exec(schemaV2)
            }
            try database.exec("PRAGMA user_version = \(currentSchemaVersion)")
        }
    }

    private static func applyFileProtection(to databaseURL: URL) throws {
        #if os(iOS) || os(watchOS)
        // The extension writes while the phone is locked, after the first unlock. So the class must be
        // "until first user authentication", not "complete".
        let paths = [databaseURL.path, databaseURL.path + "-wal", databaseURL.path + "-shm"]
        for path in paths where FileManager.default.fileExists(atPath: path) {
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: path
            )
        }
        #endif
    }

    private static func values(for event: LocalEvent) -> [SQLiteValue] {
        [
            .text(event.id.uuidString),
            .text(event.hookToken),
            .text(event.channelName),
            .text(event.level.rawValue),
            .text(event.title),
            .text(event.body),
            event.url.map { SQLiteValue.text($0.absoluteString) } ?? .null,
            .double(event.receivedAt.timeIntervalSince1970),
            .int(event.isRead ? 1 : 0),
            event.subtitle.map { SQLiteValue.text($0) } ?? .null,
            encodedCard(event.card),
            event.openPath.map { SQLiteValue.text($0) } ?? .null,
        ]
    }

    /// The card as JSON text. Nil when there is none, or when it cannot be encoded (the event is still stored).
    private static func encodedCard(_ card: NotiCard?) -> SQLiteValue {
        guard let card, let data = try? JSONEncoder().encode(card) else { return .null }
        return .text(String(decoding: data, as: UTF8.self))
    }

    private static func channel(from row: SQLiteDatabase.Row) throws -> LocalChannel {
        guard let hookToken = row.text(0),
              let name = row.text(1),
              let webhookText = row.text(2),
              let webhookURL = URL(string: webhookText),
              let createdAt = row.double(7)
        else {
            throw AppGroupStoreError.corruptRow(table: "channels")
        }
        return LocalChannel(
            hookToken: hookToken,
            name: name,
            webhookURL: webhookURL,
            snoozedUntil: row.double(3).map { Date(timeIntervalSince1970: $0) },
            lastLevel: ChannelStatus(rawValue: row.text(4) ?? "") ?? .idle,
            lastMessage: row.text(5),
            lastEventAt: row.double(6).map { Date(timeIntervalSince1970: $0) },
            createdAt: Date(timeIntervalSince1970: createdAt),
            target: decodedTarget(row.text(8))
        )
    }

    /// A target that does not decode, or whose link is refused now, reads as no target.
    private static func decodedTarget(_ json: String?) -> ChannelTarget? {
        guard let json, let data = json.data(using: .utf8),
              let target = try? JSONDecoder().decode(ChannelTarget.self, from: data)
        else { return nil }
        if case .link(let url) = target, !ChannelTarget.isAllowedLink(url) { return nil }
        return target
    }

    private static func decodedCard(_ json: String?) -> NotiCard? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(NotiCard.self, from: data)
    }

    private static func event(from row: SQLiteDatabase.Row) throws -> LocalEvent {
        guard let idText = row.text(0),
              let id = UUID(uuidString: idText),
              let hookToken = row.text(1),
              let channelName = row.text(2),
              let title = row.text(4),
              let body = row.text(5),
              let receivedAt = row.double(7)
        else {
            throw AppGroupStoreError.corruptRow(table: "events")
        }
        return LocalEvent(
            id: id,
            hookToken: hookToken,
            channelName: channelName,
            level: AlertLevel(lenient: row.text(3)),
            title: title,
            body: body,
            url: row.text(6).flatMap { URL(string: $0) },
            receivedAt: Date(timeIntervalSince1970: receivedAt),
            isRead: row.int(8) != 0,
            subtitle: row.text(9),
            card: decodedCard(row.text(10)),
            openPath: row.text(11)
        )
    }
}
