// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import SQLite3

public let DATABASE_FILENAME = "uhabits.db"
public let DATABASE_VERSION = 26

public struct UnsupportedDatabaseVersionException: Error, LocalizedError, Sendable {
    public let version: Int
    public init(version: Int) { self.version = version }
    public var errorDescription: String? {
        "Unsupported database version \(version) (max supported: \(DATABASE_VERSION))"
    }
}

/// SQL comment-aware statement splitter, ported from `org.isoron.uhabits.core.database.SQLParser`.
public enum SQLParser {
    private static let stateNone = 0
    private static let stateString = 1
    private static let stateComment = 2
    private static let stateCommentBlock = 3

    public static func parse(_ input: String) -> [String] {
        var commands: [String] = []
        var sb = ""
        var state = stateNone
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if state == stateCommentBlock {
                if c == "*" && i + 1 < chars.count && chars[i + 1] == "/" {
                    state = stateNone
                    i += 2
                    continue
                }
                i += 1
                continue
            } else if state == stateComment {
                if c == "\r" || c == "\n" {
                    state = stateNone
                }
                i += 1
                continue
            } else if state == stateNone && c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                state = stateCommentBlock
                i += 2
                continue
            } else if state == stateNone && c == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
                state = stateComment
                i += 2
                continue
            } else if state == stateNone && c == ";" {
                let command = sb.trimmingCharacters(in: .whitespacesAndNewlines)
                if !command.isEmpty {
                    commands.append(command)
                }
                sb.removeAll(keepingCapacity: true)
                i += 1
                continue
            } else if state == stateNone && c == "'" {
                state = stateString
            } else if state == stateString && c == "'" {
                state = stateNone
            }
            if state == stateNone || state == stateString {
                if state == stateNone && (c == "\r" || c == "\n" || c == "\t" || c == " ") {
                    if !sb.isEmpty && sb.last != " " {
                        sb.append(" ")
                    }
                } else {
                    sb.append(c)
                }
            }
            i += 1
        }
        let remaining = sb.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remaining.isEmpty {
            commands.append(remaining)
        }
        return commands
    }
}

/// SQLite value wrapper for parameter binding.
public enum SQLiteValue: Sendable {
    case null
    case int(Int64)
    case real(Double)
    case text(String)
}

/// Lightweight native SQLite3 wrapper matching `org.isoron.platform.io.Database`.
public final class SQLiteDatabase {
    public enum DBError: Error, LocalizedError {
        case openFailed(String)
        case prepareFailed(String, sql: String)
        case stepFailed(String, sql: String)
        case invalidHandle

        public var errorDescription: String? {
            switch self {
            case .openFailed(let m): return "SQLite open failed: \(m)"
            case .prepareFailed(let m, let sql): return "SQLite prepare failed: \(m) in \(sql)"
            case .stepFailed(let m, let sql): return "SQLite step failed: \(m) in \(sql)"
            case .invalidHandle: return "Database handle is closed"
            }
        }
    }

    public var handle: OpaquePointer?
    public let path: String

    public init(path: String) throws {
        self.path = path
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "rc=\(rc)"
            if let d = db { sqlite3_close(d) }
            throw DBError.openFailed(msg)
        }
        self.handle = opened
        sqlite3_busy_timeout(opened, 3000)
    }

    deinit {
        close()
    }

    public func close() {
        if let h = handle {
            sqlite3_close(h)
            handle = nil
        }
    }

    public func lastErrorMsg() -> String {
        guard let h = handle else { return "closed" }
        return String(cString: sqlite3_errmsg(h))
    }

    public func exec(_ sql: String) throws {
        guard let h = handle else { throw DBError.invalidHandle }
        var errPtr: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(h, sql, nil, nil, &errPtr)
        if rc != SQLITE_OK {
            let msg = errPtr.map { String(cString: $0) } ?? lastErrorMsg()
            if let e = errPtr { sqlite3_free(e) }
            throw DBError.stepFailed(msg, sql: sql)
        }
    }

    public func run(_ sql: String, bind: [SQLiteValue] = []) throws {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bindValues(stmt, bind)
        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE && rc != SQLITE_ROW {
            throw DBError.stepFailed(lastErrorMsg(), sql: sql)
        }
    }

    public func query<T>(_ sql: String, bind: [SQLiteValue] = [], map: (SQLiteRow) throws -> T) throws -> [T] {
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        try bindValues(stmt, bind)
        var results: [T] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                results.append(try map(SQLiteRow(stmt: stmt)))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw DBError.stepFailed(lastErrorMsg(), sql: sql)
            }
        }
        return results
    }

    public func querySingle<T>(_ sql: String, bind: [SQLiteValue] = [], map: (SQLiteRow) throws -> T) throws -> T? {
        try query(sql, bind: bind, map: map).first
    }

    public func queryLong(_ sql: String, bind: [SQLiteValue] = []) throws -> Int64 {
        let res = try querySingle(sql, bind: bind) { row in row.long(0) }
        return res ?? 0
    }

    public func begin() throws {
        try exec("BEGIN TRANSACTION")
    }

    public func commit() throws {
        try exec("COMMIT")
    }

    public func rollback() throws {
        try exec("ROLLBACK")
    }

    public func getVersion() throws -> Int {
        let v = try querySingle("PRAGMA user_version") { row in Int(row.int(0)) }
        return v ?? 0
    }

    public func setVersion(_ version: Int) throws {
        try exec("PRAGMA user_version = \(version)")
    }

    /// Exact port of `Database.migrateTo(targetVersion)` with embedded Loop migrations 09..26.
    public func migrateTo(_ targetVersion: Int, migrationProvider: ((Int) throws -> String)? = nil) throws {
        var version = try getVersion()
        if version > targetVersion {
            throw UnsupportedDatabaseVersionException(version: version)
        }
        while version < targetVersion {
            version += 1
            let sql: String
            if let provider = migrationProvider {
                sql = try provider(version)
            } else {
                sql = SQLiteDatabase.builtinMigrationSQL(version: version)
            }
            if sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DBError.stepFailed("Missing migration SQL for version \(version)", sql: "")
            }
            try exec("PRAGMA foreign_keys=OFF")
            for stmt in SQLParser.parse(sql) {
                try exec(stmt)
            }
            try setVersion(version)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let h = handle else { throw DBError.invalidHandle }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(h, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            throw DBError.prepareFailed(lastErrorMsg(), sql: sql)
        }
        return prepared
    }

    private func bindValues(_ stmt: OpaquePointer, _ values: [SQLiteValue]) throws {
        for (idx, val) in values.enumerated() {
            let pos = Int32(idx + 1)
            switch val {
            case .null:
                sqlite3_bind_null(stmt, pos)
            case .int(let v):
                sqlite3_bind_int64(stmt, pos, v)
            case .real(let v):
                sqlite3_bind_double(stmt, pos, v)
            case .text(let s):
                sqlite3_bind_text(stmt, pos, s, -1, SQLITE_TRANSIENT)
            }
        }
    }

    /// Embedded migrations matching `uhabits-core/assets/main/migrations/09.sql`..`26.sql`.
    public static func builtinMigrationSQL(version: Int) -> String {
        switch version {
        case 9:
            return """
            alter table habits add column position integer;
            update habits set position = id;
            """
        case 10:
            return """
            alter table habits add column reminder_hour integer;
            alter table habits add column reminder_min integer;
            """
        case 11:
            return """
            alter table habits add column reminder_days integer;
            alter table habits add column reminder_days_v2 integer;
            """
        case 12:
            return """
            alter table habits add column highlight integer;
            """
        case 13:
            return """
            alter table habits add column archived integer;
            """
        case 14:
            return """
            alter table habits add column color integer;
            """
        case 15:
            return """
            alter table habits add column freq_num integer;
            alter table habits add column freq_den integer;
            alter table habits add column name text;
            alter table habits add column question text;
            alter table habits add column description text;
            """
        case 16:
            return """
            alter table habits add column type integer;
            alter table habits add column target_value real;
            alter table habits add column target_type integer;
            alter table habits add column unit text;
            """
        case 17:
            return """
            alter table habits add column target_value real;
            alter table habits add column target_type integer;
            alter table habits add column unit text;
            """
        case 18:
            return """
            create table if not exists checkmarks (
                id integer primary key autoincrement,
                habit integer not null references habits(id),
                timestamp integer not null,
                value integer not null,
                unique(habit, timestamp)
            );
            create table if not exists score (
                id integer primary key autoincrement,
                habit integer not null references habits(id),
                timestamp integer not null,
                score real not null,
                unique(habit, timestamp)
            );
            create table if not exists streak (
                id integer primary key autoincrement,
                habit integer not null references habits(id),
                start integer not null,
                end integer not null
            );
            """
        case 19:
            return """
            alter table checkmarks add column notes text;
            """
        case 20:
            return """
            drop table if exists checkmarks;
            drop table if exists streak;
            drop table if exists score;
            """
        case 21:
            return """
            update habits set color=19 where color=12;
            update habits set color=17 where color=11;
            update habits set color=15 where color=10;
            update habits set color=14 where color=9;
            update habits set color=13 where color=8;
            update habits set color=10 where color=7;
            update habits set color=9 where color=6;
            update habits set color=8 where color=5;
            update habits set color=7 where color=4;
            update habits set color=5 where color=3;
            update habits set color=4 where color=2;
            update habits set color=0 where color<0 or color>19;
            """
        case 22:
            return """
            delete from repetitions where habit not in (select id from habits);
            delete from repetitions where timestamp is null;
            delete from repetitions where habit is null;
            delete from repetitions where rowid not in (
                select min(rowid) from repetitions group by habit, timestamp
            );
            alter table Repetitions rename to RepetitionsBak;
            create table Repetitions (
                id integer primary key autoincrement,
                habit integer not null references habits(id),
                timestamp integer not null,
                value integer not null);
            drop index if exists idx_repetitions_habit_timestamp;
            create unique index idx_repetitions_habit_timestamp on Repetitions(habit, timestamp);
            insert into Repetitions select * from RepetitionsBak;
            drop table RepetitionsBak;
            pragma foreign_keys=ON;
            """
        case 23:
            return """
            alter table Habits add column question text;
            update Habits set question = description;
            update Habits set description = '';
            """
        case 24:
            return """
            alter table habits add column uuid text;
            update habits set uuid = lower(hex(randomblob(16) || id));
            """
        case 25:
            return """
            alter table Repetitions add column notes text;
            """
        case 26:
            return """
            alter table habits add column category text not null default '';
            """
        default:
            return ""
        }
    }

    /// Creates the current-version (v26) Loop Habit Tracker schema from scratch.
    public func createSchema() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS Habits (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL DEFAULT '',
            description TEXT NOT NULL DEFAULT '',
            question TEXT NOT NULL DEFAULT '',
            freq_num INTEGER NOT NULL DEFAULT 1,
            freq_den INTEGER NOT NULL DEFAULT 1,
            color INTEGER NOT NULL DEFAULT 0,
            position INTEGER NOT NULL DEFAULT 0,
            reminder_hour INTEGER,
            reminder_min INTEGER,
            reminder_days INTEGER NOT NULL DEFAULT 0,
            highlight INTEGER NOT NULL DEFAULT 0,
            archived INTEGER NOT NULL DEFAULT 0,
            type INTEGER NOT NULL DEFAULT 0,
            target_value REAL NOT NULL DEFAULT 0.0,
            target_type INTEGER NOT NULL DEFAULT 0,
            unit TEXT NOT NULL DEFAULT '',
            uuid TEXT,
            category TEXT NOT NULL DEFAULT ''
        );
        CREATE TABLE IF NOT EXISTS Repetitions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            habit INTEGER NOT NULL REFERENCES Habits(id),
            timestamp INTEGER NOT NULL,
            value INTEGER NOT NULL,
            notes TEXT NOT NULL DEFAULT ''
        );
        CREATE UNIQUE INDEX IF NOT EXISTS idx_repetitions_habit_timestamp
            ON Repetitions(habit, timestamp);
        """)
        try setVersion(DATABASE_VERSION)
    }
}

/// Convenience row accessor for SQL queries.
public struct SQLiteRow {
    public let stmt: OpaquePointer

    public init(stmt: OpaquePointer) {
        self.stmt = stmt
    }

    public func isNull(_ col: Int32) -> Bool {
        sqlite3_column_type(stmt, col) == SQLITE_NULL
    }

    public func long(_ col: Int32) -> Int64 {
        sqlite3_column_int64(stmt, col)
    }

    public func longOrNull(_ col: Int32) -> Int64? {
        isNull(col) ? nil : long(col)
    }

    public func int(_ col: Int32) -> Int {
        Int(sqlite3_column_int64(stmt, col))
    }

    public func intOrNull(_ col: Int32) -> Int? {
        isNull(col) ? nil : int(col)
    }

    public func real(_ col: Int32) -> Double {
        sqlite3_column_double(stmt, col)
    }

    public func realOrNull(_ col: Int32) -> Double? {
        isNull(col) ? nil : real(col)
    }

    public func text(_ col: Int32) -> String {
        textOrNull(col) ?? ""
    }

    public func textOrNull(_ col: Int32) -> String? {
        guard let ptr = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: ptr)
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
