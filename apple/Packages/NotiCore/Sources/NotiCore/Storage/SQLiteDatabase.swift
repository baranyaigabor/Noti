import Foundation
import SQLite3

/// A bound SQL parameter. Values are always bound, never spliced into SQL text.
enum SQLiteValue: Sendable {
    case null
    case int(Int64)
    case double(Double)
    case text(String)

    static func date(_ date: Date?) -> SQLiteValue {
        guard let date else { return .null }
        return .double(date.timeIntervalSince1970)
    }
}

/// Minimal wrapper over the system SQLite C API. One instance per connection, owned by one actor,
/// never shared across threads. Statements are prepared per call and always finalised.
final class SQLiteDatabase {
    /// `SQLITE_TRANSIENT`: tells SQLite to copy bound text, since Swift strings are not kept alive.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Read-only view of the current result row. Valid only inside the `rows` closure.
    struct Row {
        fileprivate let statement: OpaquePointer

        func int(_ column: Int32) -> Int64 {
            sqlite3_column_int64(statement, column)
        }

        func double(_ column: Int32) -> Double? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : sqlite3_column_double(statement, column)
        }

        func text(_ column: Int32) -> String? {
            guard sqlite3_column_type(statement, column) != SQLITE_NULL,
                  let pointer = sqlite3_column_text(statement, column)
            else { return nil }
            return String(cString: UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self))
        }
    }

    private let handle: OpaquePointer

    init(path: String) throws {
        var pointer: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(path, &pointer, flags, nil)
        guard status == SQLITE_OK, let opened = pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 failed"
            if let pointer { sqlite3_close_v2(pointer) }
            throw AppGroupStoreError.sqlite(code: status, message: message)
        }
        handle = opened
        // Two processes (app and extension) share this file. Wait for the other writer instead of failing.
        sqlite3_busy_timeout(handle, 5_000)
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Runs SQL without parameters or results (DDL, PRAGMAs, transaction control).
    func exec(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw currentError(sqlite3_errcode(handle))
        }
    }

    /// Runs a write statement and returns the number of rows it changed.
    @discardableResult
    func run(_ sql: String, _ values: [SQLiteValue] = []) throws -> Int {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        let status = sqlite3_step(statement)
        guard status == SQLITE_DONE else { throw currentError(status) }
        return Int(sqlite3_changes(handle))
    }

    /// Runs a query and maps every row. The closure must not keep the `Row`.
    func rows<T>(_ sql: String, _ values: [SQLiteValue] = [], map: (Row) throws -> T) throws -> [T] {
        let statement = try prepare(sql, values)
        defer { sqlite3_finalize(statement) }
        var result: [T] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw currentError(status) }
            result.append(try map(Row(statement: statement)))
        }
        return result
    }

    /// `BEGIN IMMEDIATE` takes the write lock up front. A deferred transaction could fail with
    /// SQLITE_BUSY when it upgrades from read to write. Any error rolls back.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try exec("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try exec("COMMIT")
            return result
        } catch {
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    func userVersion() throws -> Int {
        try rows("PRAGMA user_version") { Int($0.int(0)) }.first ?? 0
    }

    private func prepare(_ sql: String, _ values: [SQLiteValue]) throws -> OpaquePointer {
        var pointer: OpaquePointer?
        let status = sqlite3_prepare_v2(handle, sql, -1, &pointer, nil)
        guard status == SQLITE_OK, let statement = pointer else {
            if let pointer { sqlite3_finalize(pointer) }
            throw currentError(status)
        }
        for (offset, value) in values.enumerated() {
            let position = Int32(offset + 1)
            let bindStatus: Int32
            switch value {
            case .null:
                bindStatus = sqlite3_bind_null(statement, position)
            case .int(let number):
                bindStatus = sqlite3_bind_int64(statement, position, number)
            case .double(let number):
                bindStatus = sqlite3_bind_double(statement, position, number)
            case .text(let string):
                bindStatus = sqlite3_bind_text(statement, position, string, -1, Self.transient)
            }
            guard bindStatus == SQLITE_OK else {
                sqlite3_finalize(statement)
                throw currentError(bindStatus)
            }
        }
        return statement
    }

    private func currentError(_ code: Int32) -> AppGroupStoreError {
        AppGroupStoreError.sqlite(code: code, message: String(cString: sqlite3_errmsg(handle)))
    }
}
