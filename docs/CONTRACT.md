# Noti: module contract (Phase 0-2)

`SPEC.md` is the product source of truth. This file fixes the boundaries between
independently built modules. HTTP boundary: SPEC 4.3 and 4.5 are authoritative.
Do not change a signature here on your own: report the need to the orchestrator.
Adding extra API is fine. Phase 3 (macOS, watchOS, device group) is approved and specified in `docs/CONTRACT-PHASE3.md`.

## Ownership (no writes outside your own paths, no git commits)

| Slice | Paths |
| :-- | :-- |
| BACKEND | `backend/**` |
| CORE | `apple/Packages/NotiCore/**` except `Theme/` and `Resources/Fonts/` |
| SETUP | `.gitignore`, `README.md`, `assets/`, `scripts/`, `Resources/Fonts/`, `apple/project.yml`, `apple/Config.xcconfig`, plists, entitlements, asset catalog |
| THEME / UI (design) | `NotiCore/Sources/NotiCore/Theme/**`, `apple/Targets/iOSApp/Views/**` |
| APP | `apple/Targets/iOSApp/App/**`, `apple/Targets/NotificationService/*.swift`, `apple/Targets/NotiUITests/**` |

## Decisions where the spec leaves room

- Store: SQLite (system `SQLite3`, WAL, busy timeout), no SwiftData. App and extension write
  concurrently. File protection `completeUntilFirstUserAuthentication`, so the extension can write
  while the phone is locked.
- Summary filter: shows channels that have at least one event of that level in the last 24 h
  (matches what the counters count).
- Language: English only, whatever the system language is (user decision, 2026-12-28).
- xcodebuild scheme is `Noti-iOS`, app target `Noti-iOS`, extension target `NotificationService`,
  UI test target `NotiUITests`. Product name `Noti`. iPhone only, portrait, dark only, iOS 17+.
- `aps-environment` and `NotiAPNsEnvironment` come from the build configuration:
  Debug = `development` / `sandbox`, Release = `production` / `production`.

## Info.plist keys (filled from Config.xcconfig, read through `NotiConfig`)

`NotiAPIBaseURL`, `NotiAppGroup`, `NotiAPNsEnvironment` (`sandbox|production`).

## NotiCore public API (Swift 6, everything `Sendable`)

```swift
public struct NotiConfig: Sendable {
  public let apiBaseURL: URL; public let appGroup: String; public let apnsEnvironment: String; public let bundleID: String
  public init(apiBaseURL: URL, appGroup: String, apnsEnvironment: String, bundleID: String)
  public init(bundle: Bundle) throws            // throws NotiConfigError.missing(key)
}

public enum AlertLevel: String, Codable, Sendable, CaseIterable { case red, yellow, green
  public init(lenient raw: String?) }            // unknown or nil -> .green
public enum ChannelStatus: String, Codable, Sendable { case idle, green, yellow, red
  public init(_ level: AlertLevel) }

public struct LocalChannel: Identifiable, Hashable, Codable, Sendable {
  public var hookToken: String; public var name: String; public var webhookURL: URL
  public var snoozedUntil: Date?; public var lastLevel: ChannelStatus
  public var lastMessage: String?; public var lastEventAt: Date?; public var createdAt: Date
  public var id: String { hookToken }            // plus a public memberwise init with defaults
  public func isSnoozed(at now: Date) -> Bool }

public struct LocalEvent: Identifiable, Hashable, Codable, Sendable {
  public var id: UUID; public var hookToken: String; public var channelName: String
  public var level: AlertLevel; public var title: String; public var body: String
  public var url: URL?; public var receivedAt: Date; public var isRead: Bool }   // public init

public struct RemoteChannel: Codable, Hashable, Sendable {   // snake_case JSON, unix seconds
  public let hookToken: String; public let webhookURL: URL; public let name: String
  public let snoozedUntil: Date?; public let createdAt: Date }

/// Parses APNs userInfo (`aps.alert` + `noti`). nil when `noti` is absent or invalid.
/// Only http/https `url` is kept. receivedAt = sent_at, else now.
public enum PushPayload { public static func event(from userInfo: [AnyHashable: Any], now: Date) -> LocalEvent? }

public enum SnoozePreset: String, CaseIterable, Identifiable, Sendable { case off, m15, h1, h8, tomorrow8
  public var titleKey: String }                  // "snooze.off", "snooze.15m", ...
public enum SnoozeCalculator {
  public static func until(_ preset: SnoozePreset, from now: Date, calendar: Calendar) -> Date?  // DST safe
  public static func isActive(_ until: Date?, now: Date) -> Bool
  public static func untilText(_ until: Date, timeZone: TimeZone) -> String        // "UNTIL 14:30"
  public static func remainingText(_ until: Date, now: Date) -> String }           // "45M", "1H 05M"

public struct AlertSummary: Equatable, Sendable { public var red, yellow, green: Int; public var total: Int }
public enum SummaryFilter: String, CaseIterable, Sendable { case all, red, yellow, green }
public enum SummaryAggregator {
  public static func summarize(_ events: [LocalEvent], now: Date) -> AlertSummary    // last 24 h
  public static func filter(_ events: [LocalEvent], by: SummaryFilter, now: Date) -> [LocalEvent]
  public static func channels(_ channels: [LocalChannel], events: [LocalEvent], matching: SummaryFilter, now: Date) -> [LocalChannel] }

public actor AppGroupStore {
  public init(databaseURL: URL) throws
  public static func open(appGroup: String) throws -> AppGroupStore
  public func channels() throws -> [LocalChannel]                    // newest created first
  public func channel(_ hookToken: String) throws -> LocalChannel?
  public func sync(remote: [RemoteChannel]) throws                   // upsert + remove missing; keeps last* fields
  public func upsert(_ remote: RemoteChannel) throws
  public func setSnooze(_ until: Date?, for hookToken: String) throws
  public func deleteChannel(_ hookToken: String) throws              // removes its events too
  /// Idempotent by id. Updates channel last* only when newer. Prunes. Returns false for a duplicate.
  @discardableResult public func insert(_ event: LocalEvent) throws -> Bool
  public func events(for hookToken: String, limit: Int) throws -> [LocalEvent]      // newest first
  public func events(since: Date) throws -> [LocalEvent]
  public func markRead(hookToken: String) throws
  public func globalSnooze() throws -> Date?
  public func setGlobalSnooze(_ until: Date?) throws
  public func prune(now: Date) throws }                              // 100 per channel, 30 days

public struct KeychainStore: Sendable {
  public init(service: String, accessGroup: String?)
  public func deviceSecret() throws -> String }                      // creates once, 64 lowercase hex

public enum NotiAPIError: Error, Equatable, Sendable {
  case unauthorized, notFound, gone, rateLimited(retryAfter: Int?), http(Int), offline, invalidResponse }
public struct NotiAPIClient: Sendable {
  public init(baseURL: URL, deviceSecret: String, session: URLSession)
  public func registerDevice(apnsToken: String, environment: String, bundleID: String) async throws -> Date?
  public func setGlobalSnooze(until: Date?) async throws -> Date?
  public func listChannels() async throws -> [RemoteChannel]
  public func createChannel(name: String) async throws -> RemoteChannel
  public func setSnooze(until: Date?, hookToken: String) async throws -> Date?
  public func deleteChannel(hookToken: String) async throws
  public func sendTest(to webhookURL: URL) async throws }            // exact body from SPEC 5.4 view 2

public enum L10n { public static func string(_ key: String) -> String
  public static func format(_ key: String, _ args: any CVarArg...) -> String }   // package bundle
```

## Theme public API (design slice)

```swift
public enum NotiColor { bgPrimary, bgElevated, bgSurfaceActive, gridLine, borderSubtle, borderActive,
  textPrimary, textSecondary, textMuted, actionPrimaryBg, actionPrimaryFg,
  statusGreen, statusYellow, statusRed, statusIdle : Color;  static func status(_: ChannelStatus) -> Color
  static func level(_: AlertLevel) -> Color }
public enum NotiMetrics { grid 24, border 1, dot 8, chamfer 6, ... }
public enum NotiFonts { static func register()   // idempotent, thread safe
  static let postScriptNames: [String] }
extension Font { notiBrand, notiTitle, notiHeadline, notiButton, notiBody, notiCounter, notiBadge, notiMono }
public struct NotiLogoShape: Shape; public struct NotiLogoView: View { init(color: Color) }
public struct ChamferedShape: InsettableShape { init(chamfer: CGFloat) }
public struct AmbientGridBackground: View
```

## iOS app boundary (APP provides, UI consumes)

```swift
@MainActor @Observable final class AppModel {
  private(set) var channels: [LocalChannel]; private(set) var summary: AlertSummary
  private(set) var globalSnoozeUntil: Date?; private(set) var isSyncing: Bool
  private(set) var notificationsDenied: Bool
  private(set) var revision: Int                 // bumps on every store change; use in .task(id:)
  var filter: SummaryFilter; var visibleChannels: [LocalChannel]
  var path: [String]                             // NavigationStack path of hookTokens
  var errorMessage: String?                      // localised, UI shows it and sets nil
  func toggleFilter(_ f: SummaryFilter)
  func refresh() async                           // delivered notifications + store + server
  func createChannel(name: String) async throws -> LocalChannel
  func deleteChannel(_ hookToken: String) async -> Bool
  func setSnooze(_ preset: SnoozePreset, for hookToken: String) async
  func setGlobalSnooze(_ preset: SnoozePreset) async
  func sendTest(to channel: LocalChannel) async throws
  func events(for hookToken: String) async -> [LocalEvent]
  func openNotificationSettings()
  static func preview(empty: Bool = false) -> AppModel     // DEBUG only, in-memory sample data
}
struct RootView: View                            // UI provides; reads @Environment(AppModel.self)
```

Accessibility identifiers (UI sets, UI tests use): `list.add`, `list.globalSnooze`, `summary.red`,
`summary.yellow`, `summary.green`, `channel.row.<name>`, `channel.copy.<name>`, `empty.add`,
`create.name`, `create.submit`, `create.url`, `create.copy`, `create.test`, `create.done`,
`detail.back`, `detail.copyUrl`, `detail.copyCurl`, `detail.snooze.<preset rawValue>`,
`detail.event.<index>`, `detail.delete`, `globalSnooze.<preset rawValue>`.
