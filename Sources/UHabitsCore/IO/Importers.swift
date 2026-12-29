// SPDX-License-Identifier: GPL-3.0-only

import Foundation

public enum FileExtensions {
    public static func getExtension(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return (last as NSString).pathExtension.lowercased()
    }

    public static func removeExtension(_ path: String) -> String {
        let ns = path as NSString
        return ns.deletingPathExtension
    }

    /// Checks SQLite 3 file magic header `"SQLite format 3\0"`.
    public static func isSQLite3File(data: Data) -> Bool {
        let magic = Array("SQLite format 3".utf8)
        guard data.count >= magic.count else { return false }
        let prefix = Array(data.prefix(magic.count))
        return prefix == magic
    }
}

/// Abstract importer matching `org.isoron.uhabits.core.io.AbstractImporter`.
public protocol AbstractImporter: AnyObject {
    func canHandle(filePath: String) -> Bool
    func importHabitsFromFile(_ filePath: String)
}

/// Port of `HabitBullCSVImporter`.
public final class HabitBullCSVImporter: AbstractImporter {
    private let habitList: HabitList
    private let modelFactory: ModelFactory
    public var logHandler: ((String) -> Void)?

    public init(habitList: HabitList, modelFactory: ModelFactory) {
        self.habitList = habitList
        self.modelFactory = modelFactory
    }

    public func canHandle(filePath: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              let text = String(data: data, encoding: .utf8) else {
            return false
        }
        let lines = CSVCodec.splitLines(text).filter { !$0.isEmpty }
        guard let first = lines.first else { return false }
        return first.hasPrefix("HabitName,HabitDescription,HabitCategory")
    }

    public func importHabitsFromFile(_ filePath: String) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        importFromText(text)
    }

    public func importFromText(_ text: String) {
        let lines = CSVCodec.splitLines(text)
        var map: [String: Habit] = [:]
        var order: [String] = []

        for line in lines {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cols = CSVCodec.parseLine(line)
            if cols.count < 6 { continue }
            let name = cols[0]
            if name == "HabitName" { continue }
            let description = cols[1]
            let category = cols[2].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let date = parseDate(cols[3]) else { continue }

            let habit = map[name]
            if habit == nil {
                let h = modelFactory.buildHabit()
                h.name = name
                h.description = description
                h.category = category
                h.frequency = .daily
                habitList.add(h)
                map[name] = h
                order.append(name)
                logHandler?("Creating habit: \(name)")
            }
            guard let h = map[name] else { continue }
            let notes = cols[5]
            let value = parseInt(cols[4])
            switch value {
            case 0:
                h.originalEntries.add(Entry(date: date, value: Entry.no, notes: notes))
            case 1:
                h.originalEntries.add(Entry(date: date, value: Entry.yesManual, notes: notes))
            default:
                if value > 1 && h.type != .numerical {
                    logHandler?("Found a value of \(value), considering this habit as numerical.")
                    h.type = .numerical
                }
                h.originalEntries.add(Entry(date: date, value: value * 1000, notes: notes))
            }
        }

        for name in order {
            map[name]?.recompute()
        }
        habitList.resort()
    }

    private func parseDate(_ raw: String) -> LocalDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("-") {
            let parts = trimmed.split(separator: "-")
            guard parts.count == 3,
                  let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
                return nil
            }
            return LocalDate(year: y, month: m, day: d)
        }
        if trimmed.contains("/") {
            let parts = trimmed.split(separator: "/")
            guard parts.count == 3,
                  let m = Int(parts[0]), let d = Int(parts[1]), let y = Int(parts[2]) else {
                return nil
            }
            return LocalDate(year: y, month: m, day: d)
        }
        return nil
    }

    private func parseInt(_ raw: String) -> Int {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let v = Int(trimmed) { return v }
        logHandler?("Could not parse int: \(raw). Replacing by zero.")
        return 0
    }
}

/// Port of `LoopDBImporter`.
public final class LoopDBImporter: AbstractImporter {
    private let habitList: HabitList
    private let modelFactory: ModelFactory
    private let runner: CommandRunner
    public var logHandler: ((String) -> Void)?

    public init(
        habitList: HabitList,
        modelFactory: ModelFactory,
        runner: CommandRunner
    ) {
        self.habitList = habitList
        self.modelFactory = modelFactory
        self.runner = runner
    }

    public func canHandle(filePath: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              FileExtensions.isSQLite3File(data: data) else {
            return false
        }
        guard let db = try? SQLiteDatabase(path: filePath) else { return false }
        defer { db.close() }
        var canHandle = true
        let count = (try? db.querySingle(
            "SELECT count(*) FROM SQLITE_MASTER WHERE name='Habits' OR name='Repetitions'"
        ) { $0.int(0) }) ?? 0
        if count != 2 {
            logHandler?("Cannot handle file: tables not found")
            canHandle = false
        }
        let version = (try? db.getVersion()) ?? 0
        if version > DATABASE_VERSION {
            logHandler?("Cannot handle file: incompatible version: \(version) > \(DATABASE_VERSION)")
            canHandle = false
        }
        return canHandle
    }

    public func importHabitsFromFile(_ filePath: String) {
        guard let db = try? SQLiteDatabase(path: filePath) else { return }
        defer { db.close() }
        do {
            try db.migrateTo(DATABASE_VERSION)
        } catch {
            logHandler?("Migration failed: \(error.localizedDescription)")
            return
        }

        let habitDataList = loadHabits(db: db)
        for habitData in habitDataList {
            var habit = habitList.getByUUID(habitData.uuid)
            if habit == nil {
                let h = modelFactory.buildHabit()
                var imported = habitData
                imported.id = nil
                SQLiteHabitList.copyTo(imported, h)
                runner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: h))
            } else if let existing = habit, let existingId = existing.id {
                let modified = modelFactory.buildHabit()
                var copy = habitData
                copy.id = existingId
                SQLiteHabitList.copyTo(copy, modified)
                runner.run(EditHabitCommand(habitList: habitList, habitId: existingId, modified: modified))
            }

            if let uuid = habitData.uuid {
                habit = habitList.getByUUID(uuid)
            } else if let hid = habitData.id {
                habit = habitList.getById(hid)
            }
            guard let targetHabit = habit, let oldId = habitData.id else { continue }
            let entries = targetHabit.originalEntries

            let records = (try? db.query(
                "SELECT timestamp, value, notes FROM Repetitions WHERE habit = ? ORDER BY timestamp DESC",
                bind: [.int(oldId)]
            ) { row -> Entry? in
                guard let ts = row.longOrNull(0), let val = row.intOrNull(1) else { return nil }
                let notes = row.textOrNull(2) ?? ""
                let date = LocalDate.fromUnixTime(ts)
                return Entry(date: date, value: val, notes: notes)
            }) ?? []

            for rec in records {
                guard let entry = rec else { continue }
                let existing = entries.get(entry.date)
                if existing.value != entry.value || existing.notes != entry.notes {
                    entries.add(entry)
                }
            }
            targetHabit.recompute()
        }
        habitList.resort()
    }

    private func loadHabits(db: SQLiteDatabase) -> [HabitData] {
        let result = (try? db.query("""
            SELECT id, name, description, question, freq_num, freq_den, color,
                   position, reminder_hour, reminder_min, reminder_days, highlight,
                   archived, type, target_value, target_type, unit, uuid, category
            FROM Habits ORDER BY position
            """) { row in
            HabitData(
                id: row.longOrNull(0),
                name: row.textOrNull(1) ?? "",
                description: row.textOrNull(2) ?? "",
                question: row.textOrNull(3) ?? "",
                freqNum: row.intOrNull(4) ?? 1,
                freqDen: row.intOrNull(5) ?? 1,
                color: row.intOrNull(6) ?? 0,
                position: row.intOrNull(7) ?? 0,
                reminderHour: row.intOrNull(8),
                reminderMin: row.intOrNull(9),
                reminderDays: row.intOrNull(10) ?? 0,
                highlight: row.intOrNull(11) ?? 0,
                archived: row.intOrNull(12) ?? 0,
                type: row.intOrNull(13) ?? 0,
                targetValue: row.realOrNull(14) ?? 0.0,
                targetType: row.intOrNull(15) ?? 0,
                unit: row.textOrNull(16) ?? "",
                uuid: row.textOrNull(17),
                category: row.text(18)
            )
        }) ?? []
        return result
    }
}

/// Port of `RewireDBImporter`.
public final class RewireDBImporter: AbstractImporter {
    private let habitList: HabitList
    private let modelFactory: ModelFactory

    public init(habitList: HabitList, modelFactory: ModelFactory) {
        self.habitList = habitList
        self.modelFactory = modelFactory
    }

    public func canHandle(filePath: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              FileExtensions.isSQLite3File(data: data) else {
            return false
        }
        guard let db = try? SQLiteDatabase(path: filePath) else { return false }
        defer { db.close() }
        let count = (try? db.querySingle(
            "SELECT count(*) FROM SQLITE_MASTER WHERE name='CHECKINS' OR name='UNIT'"
        ) { $0.int(0) }) ?? 0
        return count == 2
    }

    public func importHabitsFromFile(_ filePath: String) {
        guard let db = try? SQLiteDatabase(path: filePath) else { return }
        defer { db.close() }
        try? db.begin()
        createHabits(db: db)
        try? db.commit()
    }

    private func createHabits(db: SQLiteDatabase) {
        let records = (try? db.query("""
            SELECT _id, name, description, schedule, active_days, repeating_count, days, period
            FROM habits
            """) { row -> (Int, String, String, Int, String?, Int, Int, Int) in
            (
                row.int(0),
                row.text(1),
                row.textOrNull(2) ?? "",
                row.int(3),
                row.textOrNull(4),
                row.int(5),
                row.int(6),
                row.int(7)
            )
        }) ?? []

        let periods = [7, 31, 365]
        for (id, name, description, schedule, activeDays, repeatingCount, days, periodIndex) in records {
            let habit = modelFactory.buildHabit()
            habit.name = name
            habit.description = description
            let numerator: Int
            let denominator: Int
            switch schedule {
            case 0:
                let parts = (activeDays ?? "").split(separator: ",").count
                numerator = parts
                denominator = 7
            case 1:
                numerator = days
                denominator = (periodIndex >= 0 && periodIndex < periods.count) ? periods[periodIndex] : 7
            case 2:
                numerator = 1
                denominator = max(1, repeatingCount)
            default:
                continue
            }
            habit.frequency = Frequency(numerator, denominator)
            habitList.add(habit)
            createReminder(db: db, habit: habit, rewireHabitId: id)
            createCheckmarks(db: db, habit: habit, rewireHabitId: id)
        }
    }

    private func createCheckmarks(db: SQLiteDatabase, habit: Habit, rewireHabitId: Int) {
        let rows = (try? db.query(
            "SELECT DISTINCT date FROM checkins WHERE habit_id=? AND type=2",
            bind: [.int(Int64(rewireHabitId))]
        ) { $0.text(0) }) ?? []
        for dateStr in rows {
            guard dateStr.count >= 8,
                  let year = Int(dateStr.prefix(4)),
                  let month = Int(dateStr.dropFirst(4).prefix(2)),
                  let day = Int(dateStr.dropFirst(6).prefix(2)) else { continue }
            habit.originalEntries.add(Entry(date: LocalDate(year: year, month: month, day: day), value: Entry.yesManual))
        }
        habit.recompute()
    }

    private func createReminder(db: SQLiteDatabase, habit: Habit, rewireHabitId: Int) {
        let rawOpt = try? db.querySingle(
            "SELECT time, active_days FROM reminders WHERE habit_id=? LIMIT 1",
            bind: [.int(Int64(rewireHabitId))]
        ) { row -> Reminder? in
            let rewireReminder = row.int(0)
            if rewireReminder <= 0 || rewireReminder >= 1440 { return nil }
            var reminderDays = [Bool](repeating: false, count: 7)
            let activeDaysStr = row.textOrNull(1) ?? ""
            for d in activeDaysStr.split(separator: ",") {
                if let v = Int(d) {
                    let idx = (v + 1) % 7
                    reminderDays[idx] = true
                }
            }
            let hour = rewireReminder / 60
            let minute = rewireReminder % 60
            return Reminder(hour: hour, minute: minute, days: WeekdayList(reminderDays))
        }
        let reminderOpt: Reminder? = rawOpt ?? nil
        if let reminder = reminderOpt {
            habit.reminder = reminder
            habitList.update(habit)
        }
    }
}

/// Port of `TickmateDBImporter`.
public final class TickmateDBImporter: AbstractImporter {
    private let habitList: HabitList
    private let modelFactory: ModelFactory

    public init(habitList: HabitList, modelFactory: ModelFactory) {
        self.habitList = habitList
        self.modelFactory = modelFactory
    }

    public func canHandle(filePath: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
              FileExtensions.isSQLite3File(data: data) else {
            return false
        }
        guard let db = try? SQLiteDatabase(path: filePath) else { return false }
        defer { db.close() }
        let count = (try? db.querySingle(
            "SELECT count(*) FROM SQLITE_MASTER WHERE name='tracks' OR name='track2groups'"
        ) { $0.int(0) }) ?? 0
        return count == 2
    }

    public func importHabitsFromFile(_ filePath: String) {
        guard let db = try? SQLiteDatabase(path: filePath) else { return }
        defer { db.close() }
        try? db.begin()
        createHabits(db: db)
        try? db.commit()
    }

    private func createHabits(db: SQLiteDatabase) {
        let rows = (try? db.query("SELECT _id, name, description FROM tracks") { row in
            (row.int(0), row.text(1), row.textOrNull(2) ?? "")
        }) ?? []
        for (id, name, description) in rows {
            let habit = modelFactory.buildHabit()
            habit.name = name
            habit.description = description
            habit.category = firstGroupName(db: db, trackId: id)
            habit.frequency = .daily
            habitList.add(habit)
            createCheckmarks(db: db, habit: habit, tickmateTrackId: id)
        }
    }

    private func createCheckmarks(db: SQLiteDatabase, habit: Habit, tickmateTrackId: Int) {
        let rows = (try? db.query(
            "SELECT DISTINCT year, month, day FROM ticks WHERE _track_id=?",
            bind: [.int(Int64(tickmateTrackId))]
        ) { row in (row.int(0), row.int(1), row.int(2)) }) ?? []
        for (year, monthZeroBased, day) in rows {
            habit.originalEntries.add(Entry(date: LocalDate(year: year, month: monthZeroBased + 1, day: day), value: Entry.yesManual))
        }
        habit.recompute()
    }

    private func firstGroupName(db: SQLiteDatabase, trackId: Int) -> String {
        let res = try? db.querySingle("""
            SELECT g.name FROM groups AS g
            JOIN track2groups AS t2g ON t2g._group_id = g._id
            WHERE t2g._track_id = ?
            ORDER BY g."order" ASC, g._id ASC LIMIT 1
            """, bind: [.int(Int64(trackId))]) { $0.text(0) }
        return res ?? ""
    }
}

/// Port of `GenericImporter`, delegating to LoopDB, Rewire, Tickmate, and HabitBull importers.
public final class GenericImporter: AbstractImporter {
    public var importers: [AbstractImporter]

    public init(
        loopDB: LoopDBImporter,
        rewireDB: RewireDBImporter,
        tickmateDB: TickmateDBImporter,
        habitBullCSV: HabitBullCSVImporter
    ) {
        self.importers = [loopDB, rewireDB, tickmateDB, habitBullCSV]
    }

    public func canHandle(filePath: String) -> Bool {
        importers.contains { $0.canHandle(filePath: filePath) }
    }

    public func importHabitsFromFile(_ filePath: String) {
        for importer in importers where importer.canHandle(filePath: filePath) {
            importer.importHabitsFromFile(filePath)
        }
    }
}

/// Backup exporter: creates a complete standalone SQLite database copy for full backup.
public enum LoopDBExporter {
    public static func writeBackup(from sourceDBPath: String, to destinationPath: String) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationPath) {
            try fm.removeItem(atPath: destinationPath)
        }
        try fm.copyItem(atPath: sourceDBPath, toPath: destinationPath)
    }
}
