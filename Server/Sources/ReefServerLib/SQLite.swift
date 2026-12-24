import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite  // Linux: system libsqlite3
#endif

/// Thin wrapper around the SQLite C interface of macOS (no third-party library).
public enum SQLiteError: Error, CustomStringConvertible {
    case openFailed(String)
    case exec(String, sql: String)
    public var description: String {
        switch self {
        case .openFailed(let m): "SQLite open: \(m)"
        case .exec(let m, let sql): "SQLite: \(m) — \(sql)"
        }
    }
}

/// Value for parameters and result columns.
public enum SQLValue: Sendable, Equatable {
    case null, integer(Int64), real(Double), text(String)

    /// Only finite numbers: SQLite can hold infinity (e.g. in a foreign file), JSON cannot.
    public var double: Double? {
        switch self {
        case .real(let d): d.isFinite ? d : nil
        case .integer(let i): Double(i)
        default: nil
        }
    }
    public var int: Int? {
        switch self {
        case .integer(let i): Int(i)
        case .real(let d): d.isFinite && abs(d) < 9e15 ? Int(d) : nil   // Int(d) traps on infinity and huge values
        default: nil
        }
    }
    public var string: String? { if case .text(let s) = self { s } else { nil } }
}

extension Optional where Wrapped == Double {
    var sql: SQLValue { map { .real($0) } ?? .null }
}
extension Optional where Wrapped == String {
    var sql: SQLValue { map { .text($0) } ?? .null }
}
extension Optional where Wrapped == Int {
    var sql: SQLValue { map { .integer(Int64($0)) } ?? .null }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// One connection. Not thread-safe; access goes through the actor `Store`.
public final class SQLiteConnection {
    let db: OpaquePointer

    public init(pathname: String, readOnly: Bool = false) throws {
        var h: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        guard sqlite3_open_v2(pathname, &h, flags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let h else {
            let m = h.map { String(cString: sqlite3_errmsg($0)) } ?? "unbekannt"
            sqlite3_close(h)
            throw SQLiteError.openFailed("\(pathname): \(m)")
        }
        db = h
        sqlite3_busy_timeout(db, 5000)
    }

    deinit { sqlite3_close_v2(db) }

    /// Time limit of `limitUntrusted`, read by the progress handler.
    private final class Deadline { let end: Date; init(_ seconds: Double) { end = Date().addingTimeInterval(seconds) } }
    private var deadline: Deadline?

    /// For a database file from someone else (an uploaded AquaCalculator copy; security review 2026-12-06): its views and triggers may
    /// not call functions with side effects (`trusted_schema`), strings and blobs stay below 10 MB, and every statement stops once
    /// `seconds` have passed since this call (a view with an endless recursion would otherwise hold a thread for good).
    public func limitUntrusted(seconds: Double = 30) throws {
        try exec("PRAGMA trusted_schema = OFF")
        sqlite3_limit(db, SQLITE_LIMIT_LENGTH, 10_000_000)
        let d = Deadline(seconds)
        deadline = d
        sqlite3_progress_handler(db, 10_000, { p in
            guard let p else { return 0 }
            return Date() > Unmanaged<Deadline>.fromOpaque(p).takeUnretainedValue().end ? 1 : 0
        }, Unmanaged.passUnretained(d).toOpaque())
    }

    public func exec(_ sql: String) throws {
        var failure: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &failure) != SQLITE_OK {
            let m = failure.map { String(cString: $0) } ?? "unbekannt"
            sqlite3_free(failure)
            throw SQLiteError.exec(m, sql: sql)
        }
    }

    /// Executes a statement and returns all rows as column name → value.
    @discardableResult
    public func query(_ sql: String, _ parameter: [SQLValue] = []) throws -> [[String: SQLValue]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.exec(String(cString: sqlite3_errmsg(db)), sql: sql)
        }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in parameter.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .null: sqlite3_bind_null(stmt, idx)
            case .integer(let v): sqlite3_bind_int64(stmt, idx, v)
            case .real(let v): if v.isFinite { sqlite3_bind_double(stmt, idx, v) } else { sqlite3_bind_null(stmt, idx) }
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            }
        }
        var rows: [[String: SQLValue]] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else {
                throw SQLiteError.exec(String(cString: sqlite3_errmsg(db)), sql: sql)
            }
            var row: [String: SQLValue] = [:]
            for c in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, c))
                switch sqlite3_column_type(stmt, c) {
                case SQLITE_INTEGER: row[name] = .integer(sqlite3_column_int64(stmt, c))
                case SQLITE_FLOAT: row[name] = .real(sqlite3_column_double(stmt, c))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, c)))
                default: row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    public var lastID: Int { Int(sqlite3_last_insert_rowid(db)) }
    public var changed: Int { Int(sqlite3_changes(db)) }

    /// Consistent copy of the whole database into a new single file (SQLite online backup API, also while others write; WAL is
    /// included). The copy is switched to rollback journal (one file, no -wal/-shm) and checked with `integrity_check`.
    public func backup(to target: String) throws {
        for suffix in ["", "-wal", "-shm", "-journal"] { try? FileManager.default.removeItem(atPath: target + suffix) }
        do {
            let copy = try SQLiteConnection(pathname: target)
            guard let b = sqlite3_backup_init(copy.db, "main", db, "main") else {
                throw SQLiteError.exec(String(cString: sqlite3_errmsg(copy.db)), sql: "backup to \(target)")
            }
            var rc: Int32
            repeat {
                rc = sqlite3_backup_step(b, -1)
                if rc == SQLITE_BUSY || rc == SQLITE_LOCKED { sqlite3_sleep(50) }
            } while rc == SQLITE_OK || rc == SQLITE_BUSY || rc == SQLITE_LOCKED
            sqlite3_backup_finish(b)
            guard rc == SQLITE_DONE else { throw SQLiteError.exec(String(cString: sqlite3_errmsg(copy.db)), sql: "backup to \(target)") }
            try copy.exec("PRAGMA journal_mode = DELETE")
            guard try copy.query("PRAGMA integrity_check").first?.values.first?.string == "ok" else {
                throw SQLiteError.exec("integrity check failed", sql: "backup to \(target)")
            }
        }   // the copy is closed here
        // the copy took over WAL mode from the source; switching back leaves an unused -shm file behind
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: target + suffix) }
    }

    /// Inside another transaction the block simply runs along with it (an import calls functions that open their own).
    public func transaction<T>(_ block: () throws -> T) throws -> T {
        guard sqlite3_get_autocommit(db) != 0 else { return try block() }
        try exec("BEGIN IMMEDIATE")
        do {
            let r = try block()
            try exec("COMMIT")
            return r
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
