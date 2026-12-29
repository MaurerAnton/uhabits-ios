// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Row record mirroring `org.isoron.uhabits.core.database.HabitData`.
public struct HabitData: Hashable, Codable, Sendable {
    public var id: Int64?
    public var name: String
    public var description: String
    public var question: String
    public var freqNum: Int
    public var freqDen: Int
    public var color: Int
    public var position: Int
    public var reminderHour: Int?
    public var reminderMin: Int?
    public var reminderDays: Int
    public var highlight: Int
    public var archived: Int
    public var type: Int
    public var targetValue: Double
    public var targetType: Int
    public var unit: String
    public var uuid: String?
    public var category: String

    public init(
        id: Int64? = nil,
        name: String = "",
        description: String = "",
        question: String = "",
        freqNum: Int = 1,
        freqDen: Int = 1,
        color: Int = 0,
        position: Int = 0,
        reminderHour: Int? = nil,
        reminderMin: Int? = nil,
        reminderDays: Int = 0,
        highlight: Int = 0,
        archived: Int = 0,
        type: Int = 0,
        targetValue: Double = 0.0,
        targetType: Int = 0,
        unit: String = "",
        uuid: String? = nil,
        category: String = ""
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.question = question
        self.freqNum = freqNum
        self.freqDen = freqDen
        self.color = color
        self.position = position
        self.reminderHour = reminderHour
        self.reminderMin = reminderMin
        self.reminderDays = reminderDays
        self.highlight = highlight
        self.archived = archived
        self.type = type
        self.targetValue = targetValue
        self.targetType = targetType
        self.unit = unit
        self.uuid = uuid
        self.category = category
    }
}

/// Exact port of `org.isoron.uhabits.core.database.HabitRepository`.
public final class HabitRepository {
    private let db: SQLiteDatabase

    public init(db: SQLiteDatabase) {
        self.db = db
    }

    public func findAll() throws -> [HabitData] {
        try db.query("""
            SELECT id, name, description, question, freq_num, freq_den, color,
                   position, reminder_hour, reminder_min, reminder_days, highlight,
                   archived, type, target_value, target_type, unit, uuid, category
            FROM Habits ORDER BY position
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

    public func insert(_ data: HabitData) throws -> Int64 {
        if let id = data.id {
            try db.run("""
                INSERT INTO Habits(id, name, description, question, freq_num, freq_den,
                   color, position, reminder_hour, reminder_min, reminder_days,
                   highlight, archived, type, target_value, target_type, unit, uuid, category)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, bind: bindValues(for: data, includeId: id))
            return id
        } else {
            try db.run("""
                INSERT INTO Habits(name, description, question, freq_num, freq_den,
                   color, position, reminder_hour, reminder_min, reminder_days,
                   highlight, archived, type, target_value, target_type, unit, uuid, category)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """, bind: bindValues(for: data, includeId: nil))
            return try db.queryLong("SELECT last_insert_rowid()")
        }
    }

    public func update(_ data: HabitData) throws {
        guard let id = data.id else { return }
        var bind = bindValues(for: data, includeId: nil)
        bind.append(.int(id))
        try db.run("""
            UPDATE Habits SET name=?, description=?, question=?, freq_num=?,
               freq_den=?, color=?, position=?, reminder_hour=?, reminder_min=?,
               reminder_days=?, highlight=?, archived=?, type=?, target_value=?,
               target_type=?, unit=?, uuid=?, category=? WHERE id=?
            """, bind: bind)
    }

    public func delete(_ id: Int64) throws {
        try db.run("DELETE FROM Habits WHERE id = ?", bind: [.int(id)])
    }

    public func execSQL(_ sql: String) throws {
        try db.run(sql)
    }

    private func bindValues(for data: HabitData, includeId: Int64?) -> [SQLiteValue] {
        var vals: [SQLiteValue] = []
        if let id = includeId {
            vals.append(.int(id))
        }
        vals.append(.text(data.name))
        vals.append(.text(data.description))
        vals.append(.text(data.question))
        vals.append(.int(Int64(data.freqNum)))
        vals.append(.int(Int64(data.freqDen)))
        vals.append(.int(Int64(data.color)))
        vals.append(.int(Int64(data.position)))
        vals.append(data.reminderHour.map { .int(Int64($0)) } ?? .null)
        vals.append(data.reminderMin.map { .int(Int64($0)) } ?? .null)
        vals.append(.int(Int64(data.reminderDays)))
        vals.append(.int(Int64(data.highlight)))
        vals.append(.int(Int64(data.archived)))
        vals.append(.int(Int64(data.type)))
        vals.append(.real(data.targetValue))
        vals.append(.int(Int64(data.targetType)))
        vals.append(.text(data.unit))
        vals.append(data.uuid.map { .text($0) } ?? .null)
        vals.append(.text(data.category))
        return vals
    }
}
