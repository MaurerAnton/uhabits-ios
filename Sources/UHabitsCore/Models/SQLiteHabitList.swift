// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Model factory mirroring `ModelFactory` / `SQLModelFactory`.
public final class ModelFactory {
    public let habitList: HabitList

    public init(habitList: HabitList) {
        self.habitList = habitList
    }

    public func buildHabit() -> Habit {
        if let sqliteList = habitList as? SQLiteHabitList,
           let sqliteEntryList = sqliteList.buildEntryList() {
            let orig = sqliteEntryList
            return Habit(computedEntries: EntryList(), originalEntries: orig)
        }
        return Habit()
    }
}

/// SQLite-backed EntryList matching `org.isoron.uhabits.core.models.sqlite.SQLiteEntryList`.
public final class SQLiteEntryList: EntryList {
    public let repository: EntryRepository
    public var habitId: Int64?
    public var isLoaded: Bool = false

    public init(repository: EntryRepository) {
        self.repository = repository
        super.init()
    }

    private func loadRecords() {
        guard !isLoaded else { return }
        guard let id = habitId else { return }
        // Load raw records directly into memory cache without triggering DB writes
        if let records = try? repository.findAllByHabitId(id) {
            for rec in records {
                let date = LocalDate.fromUnixTime(rec.timestamp)
                super.add(Entry(date: date, value: rec.value, notes: rec.notes))
            }
        }
        isLoaded = true
    }

    public override func get(_ date: LocalDate) -> Entry {
        loadRecords()
        return super.get(date)
    }

    public override func getByInterval(from: LocalDate, to: LocalDate) -> [Entry] {
        loadRecords()
        return super.getByInterval(from: from, to: to)
    }

    public override func add(_ entry: Entry) {
        loadRecords()
        if let id = habitId {
            try? repository.deleteByHabitIdAndTimestamp(habitId: id, timestamp: entry.date.unixTime)
            let data = EntryData(
                habitId: id,
                timestamp: entry.date.unixTime,
                value: entry.value,
                notes: entry.notes
            )
            _ = try? repository.insert(data)
        }
        super.add(entry)
    }

    public override func getKnown() -> [Entry] {
        loadRecords()
        return super.getKnown()
    }

    public override func clear() {
        super.clear()
        if let id = habitId {
            try? repository.deleteByHabitId(id)
        }
    }

    /// Used by internal recompute/completion so unmodified rows don't churn DB unless persisted.
    public func addWithoutPersist(_ entry: Entry) {
        loadRecords()
        super.add(entry)
    }
}

/// SQLite-backed HabitList matching `org.isoron.uhabits.core.models.sqlite.SQLiteHabitList`.
public final class SQLiteHabitList: HabitList {
    private let repository: HabitRepository
    private let entryRepository: EntryRepository
    private let list: MemoryHabitList
    private var loaded: Bool = false
    public let observable = ModelObservable()

    public var filter: HabitMatcher {
        get { list.filter }
        set { list.filter = newValue }
    }

    public var primaryOrder: HabitOrder {
        get { list.primaryOrder }
        set {
            list.primaryOrder = newValue
            observable.notifyListeners()
        }
    }

    public var secondaryOrder: HabitOrder {
        get { list.secondaryOrder }
        set {
            list.secondaryOrder = newValue
            observable.notifyListeners()
        }
    }

    public init(database: SQLiteDatabase) {
        self.repository = HabitRepository(db: database)
        self.entryRepository = EntryRepository(db: database)
        self.list = MemoryHabitList()
    }

    internal func buildEntryList() -> EntryList? {
        let entryList = SQLiteEntryList(repository: entryRepository)
        return entryList
    }

    private func loadRecords() {
        if loaded { return }
        loaded = true
        list.removeAll()
        guard let records = try? repository.findAll() else { return }
        var shouldRebuildOrder = false
        for (expectedPosition, rec) in records.enumerated() {
            if rec.position != expectedPosition { shouldRebuildOrder = true }
            let orig = SQLiteEntryList(repository: entryRepository)
            let h = Habit(computedEntries: EntryList(), originalEntries: orig)
            SQLiteHabitList.copyTo(rec, h)
            orig.habitId = h.id
            list.add(h)
        }
        if shouldRebuildOrder {
            rebuildOrder()
        }
    }

    public func add(_ habit: Habit) {
        loadRecords()
        if list.indexOf(habit) >= 0 { return }
        habit.position = size()
        let data = SQLiteHabitList.copyFrom(habit)
        if let id = try? repository.insert(data) {
            habit.id = id
            if let sqlEntry = habit.originalEntries as? SQLiteEntryList {
                sqlEntry.habitId = id
            }
            // Persist any entries that were added before habit existed in DB
            let pending = habit.originalEntries.getKnown()
            for e in pending {
                sqlEntryPersist(entry: e, habitId: id)
            }
        }
        list.add(habit)
        observable.notifyListeners()
    }

    private func sqlEntryPersist(entry: Entry, habitId: Int64) {
        try? entryRepository.deleteByHabitIdAndTimestamp(habitId: habitId, timestamp: entry.date.unixTime)
        let data = EntryData(
            habitId: habitId,
            timestamp: entry.date.unixTime,
            value: entry.value,
            notes: entry.notes
        )
        _ = try? entryRepository.insert(data)
    }

    public func getById(_ id: Int64) -> Habit? {
        loadRecords()
        return list.getById(id)
    }

    public func getByUUID(_ uuid: String?) -> Habit? {
        loadRecords()
        return list.getByUUID(uuid)
    }

    public func getByPosition(_ position: Int) -> Habit? {
        loadRecords()
        return list.getByPosition(position)
    }

    public func getFiltered(_ matcher: HabitMatcher?) -> HabitList {
        loadRecords()
        return list.getFiltered(matcher)
    }

    public func indexOf(_ habit: Habit) -> Int {
        loadRecords()
        return list.indexOf(habit)
    }

    public func remove(_ habit: Habit) {
        loadRecords()
        list.remove(habit)
        habit.originalEntries.clear()
        if let id = habit.id {
            try? repository.delete(id)
        }
        rebuildOrder()
        observable.notifyListeners()
    }

    public func removeAll() {
        list.removeAll()
        try? repository.execSQL("DELETE FROM Habits")
        try? entryRepository.execSQL("DELETE FROM Repetitions")
        observable.notifyListeners()
    }

    public func reorder(from: Habit, to: Habit) {
        loadRecords()
        let fromPos = from.position
        let toPos = to.position
        list.reorder(from: from, to: to)
        if toPos < fromPos {
            try? repository.execSQL(
                "UPDATE Habits SET position = position + 1 WHERE position >= \(toPos) AND position < \(fromPos)"
            )
        } else if toPos > fromPos {
            try? repository.execSQL(
                "UPDATE Habits SET position = position - 1 WHERE position > \(fromPos) AND position <= \(toPos)"
            )
        }
        var data = SQLiteHabitList.copyFrom(from)
        data.position = toPos
        try? repository.update(data)
        observable.notifyListeners()
    }

    public func moveBefore(_ habit: Habit, ref: Habit) {
        move(habit, ref: ref, before: true)
    }

    public func moveAfter(_ habit: Habit, ref: Habit) {
        move(habit, ref: ref, before: false)
    }

    private func move(_ habit: Habit, ref: Habit, before: Bool) {
        loadRecords()
        let fromPos = habit.position
        if before {
            list.moveBefore(habit, ref: ref)
        } else {
            list.moveAfter(habit, ref: ref)
        }
        let toPos = habit.position
        if toPos < fromPos {
            try? repository.execSQL(
                "UPDATE Habits SET position = position + 1 WHERE position >= \(toPos) AND position < \(fromPos)"
            )
        } else if toPos > fromPos {
            try? repository.execSQL(
                "UPDATE Habits SET position = position - 1 WHERE position > \(fromPos) AND position <= \(toPos)"
            )
        }
        var data = SQLiteHabitList.copyFrom(habit)
        data.position = toPos
        try? repository.update(data)
        observable.notifyListeners()
    }

    public func repair() {
        loadRecords()
        rebuildOrder()
        observable.notifyListeners()
    }

    private func rebuildOrder() {
        guard let records = try? repository.findAll() else { return }
        for (pos, var r) in records.enumerated() {
            if r.position != pos {
                r.position = pos
                try? repository.update(r)
            }
        }
    }

    public func size() -> Int {
        loadRecords()
        return list.size()
    }

    public func update(_ habits: [Habit]) {
        loadRecords()
        list.update(habits)
        for h in habits {
            let data = SQLiteHabitList.copyFrom(h)
            try? repository.update(data)
        }
        observable.notifyListeners()
    }

    public func resort() {
        list.resort()
        observable.notifyListeners()
    }

    public func reload() {
        loaded = false
    }

    public static func copyFrom(_ habit: Habit) -> HabitData {
        HabitData(
            id: habit.id,
            name: habit.name,
            description: habit.description,
            question: habit.question,
            freqNum: habit.frequency.numerator,
            freqDen: habit.frequency.denominator,
            color: habit.color.paletteIndex,
            position: habit.position,
            reminderHour: habit.reminder?.hour,
            reminderMin: habit.reminder?.minute,
            reminderDays: habit.reminder?.days.toInteger() ?? 0,
            highlight: 0,
            archived: habit.isArchived ? 1 : 0,
            type: habit.type.rawValue,
            targetValue: habit.targetValue,
            targetType: habit.targetType.rawValue,
            unit: habit.unit,
            uuid: habit.uuid,
            category: habit.category
        )
    }

    public static func copyTo(_ data: HabitData, _ habit: Habit) {
        habit.id = data.id
        habit.name = data.name
        habit.description = data.description
        habit.question = data.question
        habit.frequency = Frequency(data.freqNum, data.freqDen)
        habit.color = PaletteColor(data.color)
        habit.isArchived = data.archived != 0
        habit.type = HabitType.fromInt(data.type)
        habit.targetType = NumericalHabitType.fromInt(data.targetType)
        habit.targetValue = data.targetValue
        habit.unit = data.unit
        habit.position = data.position
        habit.uuid = data.uuid ?? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        habit.category = data.category
        if let hour = data.reminderHour, let min = data.reminderMin {
            habit.reminder = Reminder(hour: hour, minute: min, days: WeekdayList(packedList: data.reminderDays))
        } else {
            habit.reminder = nil
        }
    }
}
