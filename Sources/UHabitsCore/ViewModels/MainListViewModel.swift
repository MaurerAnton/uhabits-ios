// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Complete ViewModel for the Main Habits List (`ListHabitsActivity` + `ListHabitsBehavior` + menus),
/// porting column span cycling, filtering, sorting, category grouping, selection mode, and batch actions.
public final class MainListViewModel {
    public let habitList: HabitList
    public let preferences: Preferences
    public let commandRunner: CommandRunner
    public let modelFactory: ModelFactory
    public let reminderScheduler: ReminderScheduler

    public var searchQuery: String = ""
    public var isSearchActive: Bool = false
    public var columnSpanDays: Int = 7
    public private(set) var selectedUUIDs: Set<String> = []
    public private(set) var isSelectionMode: Bool = false

    public static let availableColumnSpans: [Int] = [7, 14, 30, 60]

    public init(
        habitList: HabitList,
        preferences: Preferences,
        commandRunner: CommandRunner,
        modelFactory: ModelFactory,
        reminderScheduler: ReminderScheduler
    ) {
        self.habitList = habitList
        self.preferences = preferences
        self.commandRunner = commandRunner
        self.modelFactory = modelFactory
        self.reminderScheduler = reminderScheduler
    }

    public func cycleColumnSpan() {
        if let idx = Self.availableColumnSpans.firstIndex(of: columnSpanDays),
           idx + 1 < Self.availableColumnSpans.count {
            columnSpanDays = Self.availableColumnSpans[idx + 1]
        } else {
            columnSpanDays = Self.availableColumnSpans[0]
        }
    }

    public func setColumnSpan(_ days: Int) {
        if Self.availableColumnSpans.contains(days) {
            columnSpanDays = days
        }
    }

    public func visibleHabits(today: LocalDate = DateContext.getToday()) -> [Habit] {
        let criteria = HabitQueryEngine.FilterCriteria(
            searchText: isSearchActive ? searchQuery : "",
            showArchived: preferences.showArchived,
            showCompleted: preferences.showCompleted
        )
        let all = habitList.allHabits()
        let filtered = HabitQueryEngine.filter(habits: all, criteria: criteria, today: today)
        if isSearchActive && !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return HabitQueryEngine.rankedSearch(filtered, query: searchQuery)
        }
        return filtered
    }

    public func groupedHabits(today: LocalDate = DateContext.getToday()) -> [(category: String, habits: [Habit])] {
        let list = visibleHabits(today: today)
        var map: [String: [Habit]] = [:]
        for h in list {
            map[h.category, default: []].append(h)
        }
        var categories: [String] = []
        for h in list {
            if !categories.contains(h.category) {
                categories.append(h.category)
            }
        }
        return categories.map { ($0, map[$0] ?? []) }
    }

    public func search(_ query: String, today: LocalDate = DateContext.getToday()) -> [Habit] {
        searchQuery = query
        isSearchActive = !query.isEmpty
        return visibleHabits(today: today)
    }

    public func enterSelectionMode() {
        isSelectionMode = true
    }

    public func toggleSelection(_ habit: Habit) {
        isSelectionMode = true
        if selectedUUIDs.contains(habit.uuid) {
            selectedUUIDs.remove(habit.uuid)
        } else {
            selectedUUIDs.insert(habit.uuid)
        }
        if selectedUUIDs.isEmpty {
            isSelectionMode = false
        }
    }

    public func exitSelectionMode() {
        isSelectionMode = false
        selectedUUIDs.removeAll()
    }

    public func selectedHabits() -> [Habit] {
        habitList.allHabits().filter { selectedUUIDs.contains($0.uuid) }
    }

    public func archiveSelected() {
        let items = selectedHabits().filter { !$0.isArchived }
        guard !items.isEmpty else { return }
        commandRunner.run(ArchiveHabitsCommand(habitList: habitList, selected: items))
        exitSelectionMode()
    }

    public func unarchiveSelected() {
        let items = selectedHabits().filter { $0.isArchived }
        guard !items.isEmpty else { return }
        commandRunner.run(UnarchiveHabitsCommand(habitList: habitList, selected: items))
        exitSelectionMode()
    }

    public func deleteSelected() {
        let items = selectedHabits()
        guard !items.isEmpty else { return }
        for h in items {
            reminderScheduler.unScheduleReminder(for: h)
        }
        commandRunner.run(DeleteHabitsCommand(habitList: habitList, selected: items))
        exitSelectionMode()
    }

    public func recolorSelected(_ paletteIndex: Int) {
        let items = selectedHabits()
        guard !items.isEmpty else { return }
        commandRunner.run(ChangeHabitColorCommand(
            habitList: habitList,
            selected: items,
            newColor: PaletteColor(paletteIndex)
        ))
        exitSelectionMode()
    }

    public func recategorizeSelected(_ category: String) {
        let items = selectedHabits()
        guard !items.isEmpty else { return }
        commandRunner.run(ChangeHabitCategoryCommand(
            habitList: habitList,
            selected: items,
            category: category
        ))
        exitSelectionMode()
    }

    public func toggleCheckmark(for habit: Habit, date: LocalDate) {
        let entry = habit.computedEntries.get(date)
        let next = Entry.nextToggleValue(
            value: entry.value,
            isSkipEnabled: preferences.isSkipEnabled,
            areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
        )
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: next,
            notes: entry.notes
        ))
    }

    public func setNumericalValue(for habit: Habit, date: LocalDate, value: Double, notes: String = "") {
        let scaled = Int((value * 1000.0).rounded())
        let stored = (value == 0.0 && notes.isEmpty) ? Entry.unknown : max(0, scaled)
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: stored,
            notes: notes
        ))
    }

    public func setEntry(for habit: Habit, date: LocalDate, value: Int, notes: String = "") {
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: value,
            notes: notes
        ))
    }

    public func moveHabit(_ habit: Habit, before ref: Habit) {
        commandRunner.run(ReorderHabitCommand(
            habitList: habitList,
            habit: habit,
            target: .before(ref),
            category: ref.category
        ))
    }

    public func moveHabit(_ habit: Habit, after ref: Habit) {
        commandRunner.run(ReorderHabitCommand(
            habitList: habitList,
            habit: habit,
            target: .after(ref),
            category: ref.category
        ))
    }

    public func createHabit(
        name: String,
        question: String = "",
        description: String = "",
        category: String = "",
        colorIndex: Int? = nil,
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
        let colorVal = colorIndex ?? preferences.getDefaultHabitColor(fallback: 8)
        h.color = PaletteColor(colorVal)
        h.frequency = frequency
        h.type = type
        h.unit = type == .numerical ? unit : ""
        h.targetType = targetType
        h.targetValue = type == .numerical ? targetValue : 0.0
        h.reminder = reminder
        commandRunner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: h))
        if let rem = reminder {
            reminderScheduler.scheduleReminder(for: h)
        }
        return h
    }

    public func updateHabit(
        _ habit: Habit,
        name: String,
        question: String,
        description: String,
        category: String,
        colorIndex: Int,
        frequency: Frequency,
        type: HabitType,
        unit: String,
        targetType: NumericalHabitType,
        targetValue: Double,
        reminder: Reminder?
    ) {
        guard let id = habit.id else { return }
        let modified = habit.snapshot()
        modified.name = name
        modified.question = question
        modified.description = description
        modified.category = category
        modified.color = PaletteColor(colorIndex)
        modified.frequency = frequency
        modified.type = type
        modified.unit = type == .numerical ? unit : ""
        modified.targetType = targetType
        modified.targetValue = type == .numerical ? targetValue : 0.0
        modified.reminder = reminder
        commandRunner.run(EditHabitCommand(habitList: habitList, habitId: id, modified: modified))
        if let rem = reminder {
            reminderScheduler.scheduleReminder(for: habit)
        } else {
            reminderScheduler.unScheduleReminder(for: habit)
        }
    }

    public func dashboardSummary(today: LocalDate = DateContext.getToday()) -> GlobalDashboardSummary {
        GlobalDashboardSummary.compute(habitList: habitList, today: today)
    }

    /// Returns today's checkmark matrix rows for the visible list.
    public func matrixRows(today: LocalDate = DateContext.getToday()) -> [(habit: Habit, cells: [(offset: Int, date: LocalDate, entry: Entry)])] {
        let habits = visibleHabits(today: today)
        return habits.map { h in
            var cells: [(Int, LocalDate, Entry)] = []
            for offset in 0..<columnSpanDays {
                let d = today.minus(offset)
                cells.append((offset, d, h.computedEntries.get(d)))
            }
            return (h, cells)
        }
    }
}
