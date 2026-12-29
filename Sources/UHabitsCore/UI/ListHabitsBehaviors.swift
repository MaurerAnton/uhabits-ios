// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.ui.screens.habits.list.HintList`.
public final class HintList {
    public static let defaultHints: [String] = [
        "Long-press a habit to edit its details.",
        "Tap a habit's name or ring to view charts and history.",
        "Use the menu to sort habits by score or color.",
        "Enable Skip in Settings for days when a habit doesn't apply.",
        "Export your backup in Settings to keep your data safe."
    ]

    private let prefs: Preferences
    private let hints: [String]

    public init(prefs: Preferences, hints: [String] = HintList.defaultHints) {
        self.prefs = prefs
        self.hints = hints
    }

    public func pop() -> String? {
        let next = prefs.lastHintNumber + 1
        if next < 0 || next >= hints.count { return nil }
        prefs.updateLastHint(number: next, date: DateContext.getToday())
        return hints[next]
    }

    public func shouldShow() -> Bool {
        let today = DateContext.getToday()
        guard let lastHintDate = prefs.lastHintDate else { return false }
        return lastHintDate < today
    }
}

/// Port of `HintViewState` and `HintPresenter`.
public struct HintViewState: Equatable, Sendable {
    public let visible: Bool
    public let text: String?

    public init(visible: Bool, text: String?) {
        self.visible = visible
        self.text = text
    }

    public static let hidden = HintViewState(visible: false, text: nil)
}

public final class HintPresenter {
    private let hintList: HintList

    public init(hintList: HintList) {
        self.hintList = hintList
    }

    public func initial() -> HintViewState {
        if !hintList.shouldShow() { return .hidden }
        guard let text = hintList.pop() else { return .hidden }
        return HintViewState(visible: true, text: text)
    }

    public func dismissed() -> HintViewState {
        .hidden
    }
}

/// Screen abstraction used by list and detail behaviors for testability.
public protocol ListHabitsScreen: AnyObject {
    func refresh()
    func showEditHabitsScreen(selected: [Habit], isNew: Bool)
    func showHabitDetailScreen(habit: Habit)
    func showDeleteConfirmationScreen(quantity: Int, onConfirm: @escaping () -> Void)
    func showColorPicker(selected: [Habit], onPicked: @escaping (PaletteColor) -> Void)
    func showCategoryInput(selected: [Habit], current: String, onConfirmed: @escaping (String) -> Void)
    func showSendFileScreen(filePath: String)
    func showMessage(_ message: String)
    func showNumberPopup(habit: Habit, date: LocalDate, onSave: @escaping (Double, String) -> Void)
    func showCheckmarkPopup(habit: Habit, date: LocalDate, onSave: @escaping (Int, String) -> Void)
    func showHistoryEditorDialog(habit: Habit, onConfirm: @escaping (LocalDate, LocalDate, Int) -> Void)
    func showReorderPopup(onConfirm: @escaping (Habit, ReorderTarget?, String) -> Void)
    func close()
}

/// Default no-op screen implementation useful in headless unit tests.
public final class RecordingListHabitsScreen: ListHabitsScreen {
    public var refreshCount = 0
    public var messages: [String] = []
    public var lastEditedSelection: [Habit] = []
    public var lastEditWasNew: Bool = false
    public var lastOpenedHabit: Habit?
    public var deleteConfirmCount = 0
    public var sentFiles: [String] = []
    public var closeCount = 0

    public init() {}

    public func refresh() { refreshCount += 1 }
    public func showEditHabitsScreen(selected: [Habit], isNew: Bool) {
        lastEditedSelection = selected
        lastEditWasNew = isNew
    }
    public func showHabitDetailScreen(habit: Habit) { lastOpenedHabit = habit }
    public func showDeleteConfirmationScreen(quantity: Int, onConfirm: @escaping () -> Void) {
        deleteConfirmCount += 1
        onConfirm()
    }
    public func showColorPicker(selected: [Habit], onPicked: @escaping (PaletteColor) -> Void) {}
    public func showCategoryInput(selected: [Habit], current: String, onConfirmed: @escaping (String) -> Void) {}
    public func showSendFileScreen(filePath: String) { sentFiles.append(filePath) }
    public func showMessage(_ message: String) { messages.append(message) }
    public func showNumberPopup(habit: Habit, date: LocalDate, onSave: @escaping (Double, String) -> Void) {
        let entry = habit.computedEntries.get(date)
        onSave(entry.numericValue, entry.notes)
    }
    public func showCheckmarkPopup(habit: Habit, date: LocalDate, onSave: @escaping (Int, String) -> Void) {
        let entry = habit.computedEntries.get(date)
        onSave(entry.value, entry.notes)
    }
    public func showHistoryEditorDialog(habit: Habit, onConfirm: @escaping (LocalDate, LocalDate, Int) -> Void) {}
    public func showReorderPopup(onConfirm: @escaping (Habit, ReorderTarget?, String) -> Void) {}
    public func close() { closeCount += 1 }
}

/// Port of `ListHabitsBehavior`:
/// Handles night mode toggle, adding new habits, tapping date checkmarks, viewing details,
/// opening history editor, and showing reminders.
public final class ListHabitsBehavior {
    private let habitList: HabitList
    private let preferences: Preferences
    private let screen: ListHabitsScreen
    private let commandRunner: CommandRunner
    private let modelFactory: ModelFactory
    private let reminderScheduler: ReminderScheduler?

    public init(
        habitList: HabitList,
        preferences: Preferences,
        screen: ListHabitsScreen,
        commandRunner: CommandRunner,
        modelFactory: ModelFactory,
        reminderScheduler: ReminderScheduler? = nil
    ) {
        self.habitList = habitList
        self.preferences = preferences
        self.screen = screen
        self.commandRunner = commandRunner
        self.modelFactory = modelFactory
        self.reminderScheduler = reminderScheduler
    }

    public func onHabitTapped(_ habit: Habit) {
        screen.showHabitDetailScreen(habit: habit)
    }

    public func onHabitLongPressed(_ habit: Habit) {
        screen.showEditHabitsScreen(selected: [habit], isNew: false)
    }

    public func onAddHabitButton() {
        screen.showEditHabitsScreen(selected: [], isNew: true)
    }

    public func onDateTapped(_ habit: Habit, date: LocalDate, isCheckmarkPopup: Bool) {
        if habit.isNumerical {
            screen.showNumberPopup(habit: habit, date: date) { [weak self] newValue, notes in
                let scaled = Int((newValue * 1000.0).rounded())
                let stored = (newValue == 0.0 && notes.isEmpty) ? Entry.unknown : max(0, scaled)
                self?.commandRunner.run(CreateRepetitionCommand(
                    habitList: self!.habitList,
                    habit: habit,
                    timestamp: date,
                    value: stored,
                    notes: notes
                ))
                self?.screen.refresh()
            }
        } else if isCheckmarkPopup {
            screen.showCheckmarkPopup(habit: habit, date: date) { [weak self] newValue, newNotes in
                guard let self = self else { return }
                self.commandRunner.run(CreateRepetitionCommand(
                    habitList: self.habitList,
                    habit: habit,
                    timestamp: date,
                    value: newValue,
                    notes: newNotes
                ))
                self.screen.refresh()
            }
        } else {
            let entry = habit.computedEntries.get(date)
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
            screen.refresh()
        }
    }

    public func onDateLongPressed(_ habit: Habit, date: LocalDate, isCheckmarkPopup: Bool) {
        if habit.isNumerical || isCheckmarkPopup {
            onDateTapped(habit, date: date, isCheckmarkPopup: true)
        } else {
            onDateTapped(habit, date: date, isCheckmarkPopup: false)
        }
    }

    public func onCheckmarkToggled(_ habit: Habit, date: LocalDate) {
        let entry = habit.computedEntries.get(date)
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
        screen.refresh()
    }

    public func onEditFinished(createdHabit: Habit?) {
        if let habit = createdHabit, let rem = habit.reminder {
            reminderScheduler?.scheduleReminder(for: habit)
        }
        screen.refresh()
    }

    public func onHistoryEditorConfirmed(habit: Habit, from: LocalDate, to: LocalDate, value: Int) {
        guard !from.isNewerThan(to) else { return }
        var current = from
        while current <= to {
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: current,
                value: value,
                notes: ""
            ))
            current = current.plus(1)
        }
        screen.refresh()
    }

    public func rebuildHabitList() {
        let customOrder = habitList.primaryOrder == .byPosition
        if customOrder {
            habitList.resort()
        } else {
            habitList.primaryOrder = preferences.defaultPrimaryOrder
            habitList.secondaryOrder = preferences.defaultSecondaryOrder
        }
        screen.refresh()
    }
}

/// Port of `ListHabitsMenuBehavior`:
/// Manages show/hide archived & completed toggles, sort order changes, and list item visibility.
public final class ListHabitsMenuBehavior {
    private let habitList: HabitList
    private let preferences: Preferences
    private let screen: ListHabitsScreen
    private var filter: HabitMatcher

    public init(
        habitList: HabitList,
        preferences: Preferences,
        screen: ListHabitsScreen
    ) {
        self.habitList = habitList
        self.preferences = preferences
        self.screen = screen
        self.filter = HabitMatcher(
            isArchivedAllowed: preferences.showArchived,
            isCompletedAllowed: preferences.showCompleted
        )
    }

    public func onToggleShowArchived() {
        preferences.showArchived = !preferences.showArchived
        filter.isArchivedAllowed = preferences.showArchived
        screen.refresh()
    }

    public func onToggleShowCompleted() {
        preferences.showCompleted = !preferences.showCompleted
        filter.isCompletedAllowed = preferences.showCompleted
        screen.refresh()
    }

    public func onSortByPrimaryOrder(_ order: HabitOrder) {
        habitList.primaryOrder = order
        screen.refresh()
    }

    public func onSortBySecondaryOrder(_ order: HabitOrder) {
        habitList.secondaryOrder = order
        screen.refresh()
    }

    public func visibleHabits(searchQuery: String = "") -> [Habit] {
        var active = filter
        active.searchQuery = searchQuery
        return habitList.getFiltered(active).allHabits()
    }
}

/// Port of `ListHabitsSelectionMenuBehavior`:
/// Manages multi-select mode, batch archive, batch unarchive, batch delete,
/// batch recolor, and batch category assignment.
public final class ListHabitsSelectionMenuBehavior {
    private let habitList: HabitList
    private let screen: ListHabitsScreen
    private let commandRunner: CommandRunner

    public private(set) var selection: [Habit] = []

    public init(
        habitList: HabitList,
        screen: ListHabitsScreen,
        commandRunner: CommandRunner
    ) {
        self.habitList = habitList
        self.screen = screen
        self.commandRunner = commandRunner
    }

    public func select(_ habit: Habit) {
        if let idx = selection.firstIndex(where: { $0 === habit }) {
            selection.remove(at: idx)
        } else {
            selection.append(habit)
        }
    }

    public func toggle(_ habit: Habit) {
        select(habit)
    }

    public func clearSelection() {
        selection.removeAll()
    }

    public func isSelected(_ habit: Habit) -> Bool {
        selection.contains { $0 === habit }
    }

    public func canArchive() -> Bool {
        !selection.isEmpty && selection.contains { !$0.isArchived }
    }

    public func canUnarchive() -> Bool {
        !selection.isEmpty && selection.contains { $0.isArchived }
    }

    public func canChangeColor() -> Bool {
        !selection.isEmpty
    }

    public func canChangeCategory() -> Bool {
        !selection.isEmpty
    }

    public func canDelete() -> Bool {
        !selection.isEmpty
    }

    public func onArchiveHabits() {
        guard canArchive() else { return }
        let toArchive = selection.filter { !$0.isArchived }
        commandRunner.run(ArchiveHabitsCommand(habitList: habitList, selected: toArchive))
        clearSelection()
        screen.refresh()
    }

    public func onUnarchiveHabits() {
        guard canUnarchive() else { return }
        let toUnarchive = selection.filter { $0.isArchived }
        commandRunner.run(UnarchiveHabitsCommand(habitList: habitList, selected: toUnarchive))
        clearSelection()
        screen.refresh()
    }

    public func onDeleteHabits() {
        guard canDelete() else { return }
        let count = selection.count
        screen.showDeleteConfirmationScreen(quantity: count) { [weak self] in
            guard let self = self else { return }
            self.commandRunner.run(DeleteHabitsCommand(habitList: self.habitList, selected: self.selection))
            self.clearSelection()
            self.screen.refresh()
        }
    }

    public func onChangeColor() {
        guard canChangeColor() else { return }
        screen.showColorPicker(selected: selection) { [weak self] color in
            guard let self = self else { return }
            self.commandRunner.run(ChangeHabitColorCommand(
                habitList: self.habitList,
                selected: self.selection,
                newColor: color
            ))
            self.clearSelection()
            self.screen.refresh()
        }
    }

    public func onChangeCategory() {
        guard canChangeCategory() else { return }
        let current = selection.first?.category ?? ""
        screen.showCategoryInput(selected: selection, current: current) { [weak self] newCategory in
            guard let self = self else { return }
            self.commandRunner.run(ChangeHabitCategoryCommand(
                habitList: self.habitList,
                selected: self.selection,
                category: newCategory
            ))
            self.clearSelection()
            self.screen.refresh()
        }
    }

    public func onEditHabits() {
        guard !selection.isEmpty else { return }
        screen.showEditHabitsScreen(selected: selection, isNew: false)
    }
}
