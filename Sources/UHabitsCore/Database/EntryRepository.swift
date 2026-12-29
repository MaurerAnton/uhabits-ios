// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Row record mirroring `org.isoron.uhabits.core.database.EntryData`.
public struct EntryData: Hashable, Codable, Sendable {
    public var id: Int64?
    public var habitId: Int64?
    public var timestamp: Int64
    public var value: Int
    public var notes: String

    public init(
        id: Int64? = nil,
        habitId: Int64? = nil,
        timestamp: Int64 = 0,
        value: Int = 0,
        notes: String = ""
    ) {
        self.id = id
        self.habitId = habitId
        self.timestamp = timestamp
        self.value = value
        self.notes = notes
    }
}

/// Exact port of `org.isoron.uhabits.core.database.EntryRepository`.
public final class EntryRepository {
    private let db: SQLiteDatabase

    public init(db: SQLiteDatabase) {
        self.db = db
    }

    public func findAllByHabitId(_ habitId: Int64) throws -> [EntryData] {
        try db.query(
            "SELECT id, habit, timestamp, value, notes FROM Repetitions WHERE habit = ? ORDER BY timestamp DESC",
            bind: [.int(habitId)]
        ) { row in
            let notes = row.isNull(4) ? "" : row.text(4)
            return EntryData(
                id: row.long(0),
                habitId: row.long(1),
                timestamp: row.long(2),
                value: row.int(3),
                notes: notes
            )
        }
    }

    public func insert(_ data: EntryData) throws -> Int64 {
        guard let habitId = data.habitId else { return 0 }
        try db.run(
            "INSERT INTO Repetitions(habit, timestamp, value, notes) VALUES (?, ?, ?, ?)",
            bind: [.int(habitId), .int(data.timestamp), .int(Int64(data.value)), .text(data.notes)]
        )
        return try db.queryLong("SELECT last_insert_rowid()")
    }

    public func deleteByHabitIdAndTimestamp(habitId: Int64, timestamp: Int64) throws {
        try db.run(
            "DELETE FROM Repetitions WHERE habit = ? AND timestamp = ?",
            bind: [.int(habitId), .int(timestamp)]
        )
    }

    public func deleteByHabitId(_ habitId: Int64) throws {
        try db.run("DELETE FROM Repetitions WHERE habit = ?", bind: [.int(habitId)])
    }

    public func execSQL(_ sql: String) throws {
        try db.run(sql)
    }
}
