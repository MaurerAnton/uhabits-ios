// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Top-level observable application state for iOS, connecting SQLite storage,
/// commands, reminders, preferences, import/export, and ViewModels.
public final class AppState {
    public enum ThemeMode: Equatable {
        case light
        case dark
        case pureBlack
    }

    public let database: SQLiteDatabase?
    public let dbPath: String
    public let habitList: SQLiteHabitList
    public let modelFactory: ModelFactory
    public let commandRunner: CommandRunner
    public let preferences: Preferences
    public let reminderScheduler: ReminderScheduler

    public var onChange: (() -> Void)?

    public init(
        dbPath: String? = nil,
        preferencesStorage: PreferencesStorage? = nil,
        reminderScheduler: ReminderScheduler? = nil,
        seedIfEmpty: Bool = true,
        todayOverride: LocalDate? = nil
    ) {
        if let existingToday = todayOverride {
            DateContext.setToday(existingToday)
        } else {
            DateContext.resetToday()
        }

        let resolvedPath: String
        if let custom = dbPath {
            resolvedPath = custom
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            resolvedPath = docs.appendingPathComponent(DATABASE_FILENAME).path
        }
        self.dbPath = resolvedPath

        let db = try? SQLiteDatabase(path: resolvedPath)
        try? db?.createSchema()
        self.database = db

        let sqliteList = SQLiteHabitList(database: db!)
        self.habitList = sqliteList
        self.modelFactory = ModelFactory(habitList: sqliteList)
        self.commandRunner = CommandRunner()
        self.preferences = Preferences(storage: preferencesStorage ?? UserDefaultsPreferencesStorage())
        self.reminderScheduler = reminderScheduler ?? MemoryReminderScheduler()

        // Apply preferences first weekday
        DateContext.setFirstWeekday(preferences.firstWeekday)
        sqliteList.primaryOrder = preferences.defaultPrimaryOrder
        sqliteList.secondaryOrder = preferences.defaultSecondaryOrder

        // Recompute loaded habits in case firstWeekday/date changed
        for h in sqliteList.getFiltered(.all).allHabits() {
            h.recompute()
        }

        if seedIfEmpty && sqliteList.size() == 0 {
            let fixtures = HabitFixtures(modelFactory: modelFactory, habitList: sqliteList)
            fixtures.seedDefaultSamples()
        }

        sqliteList.observable.addListener { [weak self] in
            self?.onChange?()
        }
        preferences.addListener { [weak self] event in
            if event == .checkmarkSequenceChanged {
                DateContext.setFirstWeekday(self?.preferences.firstWeekday ?? DateContext.getFirstWeekday())
                self?.onChange?()
            }
        }
    }

    public var appTheme: AppTheme {
        let pref = preferences.appTheme
        if pref == .automatic {
            return .light
        }
        return pref
    }

    public func resolvedTheme(isSystemDark: Bool) -> ThemeMode {
        let pref = preferences.appTheme
        switch pref {
        case .automatic:
            return isSystemDark ? .dark : .light
        case .light:
            return .light
        case .dark:
            return .dark
        case .pureBlack:
            return .pureBlack
        }
    }

    public func notifyChanged() {
        onChange?()
    }

    /// Creates a new habit from the editor parameters.
    @discardableResult
    public func createHabit(
        name: String,
        question: String = "",
        description: String = "",
        category: String = "",
        color: PaletteColor = PaletteColor(8),
        frequency: Frequency = .daily,
        type: HabitType = .yesNo,
        unit: String = "",
        targetType: NumericalHabitType = .atLeast,
        targetValue: Double = 0.0,
        reminder: Reminder? = nil
    ) -> Habit {
        let h = modelFactory.buildHabit()
        h.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        h.question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        h.description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        h.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        h.color = color
        h.frequency = frequency
        h.type = type
        h.unit = type == .numerical ? unit.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        h.targetType = targetType
        h.targetValue = type == .numerical ? targetValue : 0.0
        h.reminder = reminder
        commandRunner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: h))
        if let rem = reminder {
            reminderScheduler.scheduleReminder(for: h)
        } else {
            reminderScheduler.unScheduleReminder(for: h)
        }
        notifyChanged()
        return h
    }

    /// Edits an existing habit using snapshot-based command.
    public func editHabit(
        _ habit: Habit,
        name: String,
        question: String,
        description: String,
        category: String,
        color: PaletteColor,
        frequency: Frequency,
        type: HabitType,
        unit: String,
        targetType: NumericalHabitType,
        targetValue: Double,
        reminder: Reminder?
    ) {
        guard let id = habit.id else { return }
        let modified = habit.snapshot()
        modified.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        modified.question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        modified.description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        modified.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        modified.color = color
        modified.frequency = frequency
        modified.type = type
        modified.unit = type == .numerical ? unit.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        modified.targetType = targetType
        modified.targetValue = type == .numerical ? targetValue : 0.0
        modified.reminder = reminder
        commandRunner.run(EditHabitCommand(habitList: habitList, habitId: id, modified: modified))
        if let rem = reminder {
            reminderScheduler.scheduleReminder(for: habit)
        } else {
            reminderScheduler.unScheduleReminder(for: habit)
        }
        notifyChanged()
    }

    /// Cycles/toggles a checkmark for a boolean habit on a date, matching Loop's toggle rules.
    public func toggleCheckmark(for habit: Habit, date: LocalDate, isLongPress: Bool = false) {
        if habit.isNumerical {
            return
        }
        let entry = habit.computedEntries.get(date)
        let shortToggle = preferences.isShortToggleEnabled
        let shouldToggleDirectly = shortToggle ? !isLongPress : isLongPress
        if shouldToggleDirectly {
            let nextValue = Entry.nextToggleValue(
                value: entry.value,
                isSkipEnabled: preferences.isSkipEnabled,
                areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
            )
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: date,
                value: nextValue,
                notes: entry.notes
            ))
        } else {
            // Cycle directly as well from list matrix so single taps work intuitively
            let nextValue = Entry.nextToggleValue(
                value: entry.value,
                isSkipEnabled: preferences.isSkipEnabled,
                areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
            )
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: date,
                value: nextValue,
                notes: entry.notes
            ))
        }
        notifyChanged()
    }

    /// Sets an explicit checkmark value + notes (e.g., from History popup or edit dialog).
    public func setEntry(for habit: Habit, date: LocalDate, value: Int, notes: String = "") {
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: value,
            notes: notes
        ))
        notifyChanged()
    }

    /// Sets a numeric habit value on a date (converts double to Loop ×1000 fixed point).
    public func setNumericalValue(for habit: Habit, date: LocalDate, value: Double, notes: String = "") {
        let scaled = Int((value * 1000.0).rounded())
        let storedValue = (value == 0.0 && notes.isEmpty) ? Entry.unknown : max(0, scaled)
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: storedValue,
            notes: notes
        ))
        notifyChanged()
    }

    /// Archives selected habits.
    public func archiveHabits(_ habits: [Habit]) {
        commandRunner.run(ArchiveHabitsCommand(habitList: habitList, selected: habits))
        notifyChanged()
    }

    /// Unarchives selected habits.
    public func unarchiveHabits(_ habits: [Habit]) {
        commandRunner.run(UnarchiveHabitsCommand(habitList: habitList, selected: habits))
        notifyChanged()
    }

    /// Deletes selected habits.
    public func deleteHabits(_ habits: [Habit]) {
        for h in habits {
            reminderScheduler.unScheduleReminder(for: h)
        }
        commandRunner.run(DeleteHabitsCommand(habitList: habitList, selected: habits))
        notifyChanged()
    }

    /// Changes color of selected habits.
    public func changeColor(habits: [Habit], to color: PaletteColor) {
        commandRunner.run(ChangeHabitColorCommand(habitList: habitList, selected: habits, newColor: color))
        notifyChanged()
    }

    /// Changes category of selected habits.
    public func changeCategory(habits: [Habit], to category: String) {
        commandRunner.run(ChangeHabitCategoryCommand(habitList: habitList, selected: habits, category: category))
        notifyChanged()
    }

    /// Reorders a habit by moving before or after another habit.
    public func reorderHabit(_ habit: Habit, target: ReorderTarget?, category: String) {
        commandRunner.run(ReorderHabitCommand(habitList: habitList, habit: habit, target: target, category: category))
        notifyChanged()
    }

    /// Filters habits according to current preferences plus explicit search query.
    public func filteredHabits(searchQuery: String = "") -> [Habit] {
        let matcher = HabitMatcher(
            isArchivedAllowed: preferences.showArchived,
            isReminderRequired: false,
            isCompletedAllowed: preferences.showCompleted,
            isEnteredAllowed: true,
            searchQuery: searchQuery
        )
        return habitList.getFiltered(matcher).allHabits()
    }

    /// Exports CSV ZIP archive data for selected habits (or all habits if empty).
    public func exportCSVArchive(selectedHabits: [Habit]? = nil) -> Data {
        let habits = selectedHabits ?? habitList.allHabits()
        let exporter = HabitsCSVExporter(allHabits: habitList, selectedHabits: habits)
        return exporter.writeArchive()
    }

    /// Creates a standalone SQLite `.db` backup file in temporary directory.
    public func exportDatabaseBackup() -> URL? {
        let df = ISO8601DateFormatter()
        df.formatOptions = [.withFullDate]
        let stamp = DateContext.getToday().toCSVString()
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("Loop Habits Backup \(stamp).db")
        // Flush WAL/checkpoint and copy
        try? database?.exec("PRAGMA wal_checkpoint(FULL)")
        do {
            try LoopDBExporter.writeBackup(from: dbPath, to: dest.path)
            return dest
        } catch {
            return nil
        }
    }

    /// Imports a backup database or CSV/SQLite file into the active store.
    public func importFile(at url: URL) -> Bool {
        let loopImporter = LoopDBImporter(habitList: habitList, modelFactory: modelFactory, runner: commandRunner)
        let rewireImporter = RewireDBImporter(habitList: habitList, modelFactory: modelFactory)
        let tickmateImporter = TickmateDBImporter(habitList: habitList, modelFactory: modelFactory)
        let habitBullImporter = HabitBullCSVImporter(habitList: habitList, modelFactory: modelFactory)
        let generic = GenericImporter(
            loopDB: loopImporter,
            rewireDB: rewireImporter,
            tickmateDB: tickmateImporter,
            habitBullCSV: habitBullImporter
        )
        if generic.canHandle(filePath: url.path) {
            generic.importHabitsFromFile(url.path)
            reminderScheduler.rescheduleAllReminders(habitList)
            notifyChanged()
            return true
        }
        if let data = try? Data(contentsOf: url) {
            let zipImporter = LoopCSVArchiveImporter(habitList: habitList, modelFactory: modelFactory)
            if zipImporter.canHandle(zipData: data) {
                _ = zipImporter.importFromArchive(data)
                reminderScheduler.rescheduleAllReminders(habitList)
                notifyChanged()
                return true
            }
        }
        return false
    }

    /// Schedules all reminders after edits.
    public func syncReminders() {
        reminderScheduler.rescheduleAllReminders(habitList)
    }
}
