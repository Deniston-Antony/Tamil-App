import Foundation
import SQLite3

public enum SQLValue: Hashable, Sendable { case text(String), int(Int64), real(Double), blob(Data), null }

public protocol SQLBindable { var sqlValue: SQLValue { get } }
extension String: SQLBindable { public var sqlValue: SQLValue { .text(self) } }
extension Int: SQLBindable { public var sqlValue: SQLValue { .int(Int64(self)) } }
extension Int64: SQLBindable { public var sqlValue: SQLValue { .int(self) } }
extension Double: SQLBindable { public var sqlValue: SQLValue { .real(self) } }
extension Bool: SQLBindable { public var sqlValue: SQLValue { .int(self ? 1 : 0) } }
extension Data: SQLBindable { public var sqlValue: SQLValue { .blob(self) } }
extension Optional: SQLBindable where Wrapped: SQLBindable {
    public var sqlValue: SQLValue { self?.sqlValue ?? .null }
}

public struct SQLRow {
    let columns: [String: SQLValue]
    public func string(_ name: String) -> String {
        switch columns[name] {
        case .text(let s): s
        case .int(let i): String(i)
        default: ""
        }
    }
    public func int(_ name: String) -> Int64 {
        switch columns[name] {
        case .int(let i): i
        case .real(let d): Int64(d)
        default: 0
        }
    }
    public func optionalInt(_ name: String) -> Int64? { if case .int(let i)? = columns[name] { i } else { nil } }
    public func double(_ name: String) -> Double {
        switch columns[name] {
        case .real(let d): d
        case .int(let i): Double(i)
        default: 0
        }
    }
    public func data(_ name: String) -> Data? { if case .blob(let d)? = columns[name] { d } else { nil } }
    public func bool(_ name: String) -> Bool { int(name) != 0 }
}

public struct SQLiteError: LocalizedError {
    public let message: String
    public var errorDescription: String? { "Database problem: \(message)" }
}

/// A thin, locked wrapper around SQLite. Safe to use from background tasks.
public final class SQLite: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else { throw failure() }
        sqlite3_busy_timeout(db, 3000)
    }

    deinit { sqlite3_close_v2(db) }

    private func failure() -> SQLiteError { SQLiteError(message: String(cString: sqlite3_errmsg(db))) }

    public func exec(_ script: String) throws {
        lock.lock(); defer { lock.unlock() }
        guard sqlite3_exec(db, script, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    @discardableResult
    public func rows(_ sql: String, _ arguments: [SQLBindable?] = []) throws -> [SQLRow] {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        for (i, argument) in arguments.enumerated() {
            let n = Int32(i + 1)
            switch argument?.sqlValue ?? .null {
            case .text(let s): sqlite3_bind_text(statement, n, s, -1, Self.transient)
            case .int(let v): sqlite3_bind_int64(statement, n, v)
            case .real(let v): sqlite3_bind_double(statement, n, v)
            case .blob(let d): _ = d.withUnsafeBytes { sqlite3_bind_blob(statement, n, $0.baseAddress, Int32(d.count), Self.transient) }
            case .null: sqlite3_bind_null(statement, n)
            }
        }
        var names: [String] = [], out: [SQLRow] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                if names.isEmpty { names = (0..<sqlite3_column_count(statement)).map { String(cString: sqlite3_column_name(statement, $0)) } }
                var columns: [String: SQLValue] = [:]
                for (i, name) in names.enumerated() {
                    let c = Int32(i)
                    switch sqlite3_column_type(statement, c) {
                    case SQLITE_INTEGER: columns[name] = .int(sqlite3_column_int64(statement, c))
                    case SQLITE_FLOAT: columns[name] = .real(sqlite3_column_double(statement, c))
                    case SQLITE_TEXT: columns[name] = .text(String(cString: sqlite3_column_text(statement, c)))
                    case SQLITE_BLOB:
                        let count = Int(sqlite3_column_bytes(statement, c))
                        columns[name] = .blob(sqlite3_column_blob(statement, c).map { Data(bytes: $0, count: count) } ?? Data())
                    default: columns[name] = .null
                    }
                }
                out.append(SQLRow(columns: columns))
            case SQLITE_DONE: return out
            default: throw failure()
            }
        }
    }

    @discardableResult
    public func insert(_ sql: String, _ arguments: [SQLBindable?] = []) throws -> Int64 {
        lock.lock(); defer { lock.unlock() }
        try rows(sql, arguments)
        return sqlite3_last_insert_rowid(db)
    }

    public func count(_ sql: String, _ arguments: [SQLBindable?] = []) throws -> Int {
        guard case .int(let n)? = try rows(sql, arguments).first?.columns.values.first else { return 0 }
        return Int(n)
    }

    public func transaction<T>(_ work: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        try exec("BEGIN IMMEDIATE")
        do {
            let value = try work()
            try exec("COMMIT")
            return value
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
