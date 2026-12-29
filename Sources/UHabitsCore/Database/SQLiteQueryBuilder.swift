// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// SQL query builder and batch persistence helpers for native SQLite3 Loop schema.
/// Provides prepared-safe bulk operations, date range queries, and aggregation helpers.
public final class SQLiteQueryBuilder {
    private var sqlClauses: [String] = []
    private var bindValues: [SQLiteValue] = []

    public init() {}

    @discardableResult
    public func select(_ columns: String = "*") -> SQLiteQueryBuilder {
        sqlClauses.append("SELECT \(columns)")
        return self
    }

    @discardableResult
    public func from(_ table: String) -> SQLiteQueryBuilder {
        sqlClauses.append("FROM \(table)")
        return self
    }

    @discardableResult
    public func whereClause(_ condition: String, bind: [SQLiteValue] = []) -> SQLiteQueryBuilder {
        sqlClauses.append("WHERE \(condition)")
        bindValues.append(contentsOf: bind)
        return self
    }

    @discardableResult
    public func andClause(_ condition: String, bind: [SQLiteValue] = []) -> SQLiteQueryBuilder {
        sqlClauses.append("AND \(condition)")
        bindValues.append(contentsOf: bind)
        return self
    }

    @discardableResult
    public func orderBy(_ clause: String) -> SQLiteQueryBuilder {
        sqlClauses.append("ORDER BY \(clause)")
        return self
    }

    @discardableResult
    public func limit(_ count: Int, offset: Int = 0) -> SQLiteQueryBuilder {
        sqlClauses.append("LIMIT \(max(0, count)) OFFSET \(max(0, offset))")
        return self
    }

    public func build() -> (sql: String, bind: [SQLiteValue]) {
        (sqlClauses.joined(separator: " "), bindValues)
    }
}

/// High-throughput batch repository operations over `Habits` and `Repetitions`.
public final class SQLiteBatchRepository {
    private let db: SQLiteDatabase
    private let habitRepo: HabitRepository
    private let entryRepo: EntryRepository

    public init(database: SQLiteDatabase) {
        self.db = database
        self.habitRepo = HabitRepository(db: database)
        self.entryRepo = EntryRepository(db: database)
    }

    /// Inserts a batch of entries for a single habit within one SQLite transaction.
    @discardableResult
    public func replaceEntries(forHabitId habitId: Int64, with entries: [Entry]) throws -> Int {
        try db.begin()
        do {
            try entryRepo.deleteByHabitId(habitId)
            var inserted = 0
            for e in entries {
                _ = try entryRepo.insert(EntryData(
                    habitId: habitId,
                    timestamp: e.date.unixTime,
                    value: e.value,
                    notes: e.notes
                ))
                inserted += 1
            }
            try db.commit()
            return inserted
        } catch {
            try? db.rollback()
            throw error
        }
    }

    /// Fetches all repetitions for a habit within `[from, to]` inclusive ordered newest first.
    public func entries(forHabitId habitId: Int64, from: LocalDate, to: LocalDate) throws -> [Entry] {
        let minTs = from.unixTime
        let maxTs = to.plus(1).unixTime
        return try db.query(
            """
            SELECT timestamp, value, notes
            FROM Repetitions
            WHERE habit = ? AND timestamp >= ? AND timestamp < ?
            ORDER BY timestamp DESC
            """,
            bind: [.int(habitId), .int(minTs), .int(maxTs)]
        ) { row in
            let date = LocalDate.fromUnixTime(row.long(0))
            let value = row.int(1)
            let notes = row.isNull(2) ? "" : row.text(2)
            return Entry(date: date, value: value, notes: notes)
        }
    }

    /// Counts repetitions grouped by habit id.
    public func repetitionCountsByHabit() throws -> [Int64: Int] {
        let rows = try db.query(
            "SELECT habit, COUNT(*) FROM Repetitions GROUP BY habit"
        ) { row in
            (row.long(0), row.int(1))
        }
        var map: [Int64: Int] = [:]
        for (hid, cnt) in rows {
            map[hid] = cnt
        }
        return map
    }

    /// Computes SQL-side sum of numeric values in a date window for a habit.
    public func numericSum(forHabitId habitId: Int64, from: LocalDate, to: LocalDate) throws -> Int64 {
        let minTs = from.unixTime
        let maxTs = to.plus(1).unixTime
        let sum = try db.queryLong(
            """
            SELECT COALESCE(SUM(value), 0)
            FROM Repetitions
            WHERE habit = ? AND timestamp >= ? AND timestamp < ? AND value > 0
            """,
            bind: [.int(habitId), .int(minTs), .int(maxTs)]
        )
        return sum
    }

    /// Counts manual completions (`value = 2`) for a habit.
    public func manualCompletionCount(forHabitId habitId: Int64) throws -> Int {
        let count = try db.queryLong(
            "SELECT COUNT(*) FROM Repetitions WHERE habit = ? AND value = ?",
            bind: [.int(habitId), .int(Int64(Entry.yesManual))]
        )
        return Int(count)
    }

    /// Finds all habits with active reminders ordered by hour, minute, position.
    public func habitsWithReminders() throws -> [HabitData] {
        try db.query("""
            SELECT id, name, description, question, freq_num, freq_den, color,
                   position, reminder_hour, reminder_min, reminder_days, highlight,
                   archived, type, target_value, target_type, unit, uuid, category
            FROM Habits
            WHERE reminder_hour IS NOT NULL AND reminder_min IS NOT NULL AND archived = 0
            ORDER BY reminder_hour ASC, reminder_min ASC, position ASC
            """) { row in
            HabitData(
                id: row.long(0),
                name: row.text(1),
                description: row.text(2),
                question: row.text(3),
                freqNum: row.int(4),
                freqDen: row.int(5),
                color: row.int(6),
                position: row.int(7),
                reminderHour: row.intOrNull(8),
                reminderMin: row.intOrNull(9),
                reminderDays: row.int(10),
                highlight: row.int(11),
                archived: row.int(12),
                type: row.int(13),
                targetValue: row.real(14),
                targetType: row.int(15),
                unit: row.text(16),
                uuid: row.textOrNull(17),
                category: row.text(18)
            )
        }
    }

    /// Updates positions for a list of habits atomically in one transaction.
    public func persistOrder(_ habits: [Habit]) throws {
        try db.begin()
        do {
            for (idx, h) in habits.enumerated() {
                h.position = idx
                var data = SQLiteHabitList.copyFrom(h)
                data.position = idx
                try habitRepo.update(data)
            }
            try db.commit()
        } catch {
            try? db.rollback()
            throw error
        }
    }

    /// Exports all habits and entries as raw SQL INSERT statements for text debugging.
    public func dumpSQLScript() throws -> String {
        var script = "-- Loop Habit Tracker SQLite Dump\n"
        let habits = try habitRepo.findAll()
        for h in habits {
            let escapedName = h.name.replacingOccurrences(of: "'", with: "''")
            script += "INSERT INTO Habits(id, name, freq_num, freq_den, color, position, archived, type, target_value, uuid) VALUES (\(h.id ?? 0), '\(escapedName)', \(h.freqNum), \(h.freqDen), \(h.color), \(h.position), \(h.archived), \(h.type), \(h.targetValue), '\(h.uuid ?? "")');\n"
            if let hid = h.id {
                let entries = try entryRepo.findAllByHabitId(hid)
                for e in entries {
                    script += "INSERT INTO Repetitions(habit, timestamp, value, notes) VALUES (\(hid), \(e.timestamp), \(e.value), '\(e.notes.replacingOccurrences(of: "'", with: "''"))');\n"
                }
            }
        }
        return script
    }
}
