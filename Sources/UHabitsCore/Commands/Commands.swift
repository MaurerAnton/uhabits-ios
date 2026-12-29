// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `CreateHabitCommand`.
public final class CreateHabitCommand: Command {
    private let modelFactory: ModelFactory
    private let habitList: HabitList
    private let habit: Habit

    public init(modelFactory: ModelFactory, habitList: HabitList, habit: Habit) {
        self.modelFactory = modelFactory
        self.habitList = habitList
        self.habit = habit
    }

    public func run() {
        if habitList.getByUUID(habit.uuid) != nil {
            return
        }
        let isSQLite = habit.originalEntries is SQLiteEntryList
        let origEntries = isSQLite ? [] : habit.originalEntries.getKnown()
        habitList.add(habit)
        if !isSQLite {
            for entry in origEntries {
                habit.originalEntries.add(entry)
            }
        }
        habit.recompute()
        habitList.resort()
    }
}

/// Port of `EditHabitCommand`.
public final class EditHabitCommand: Command {
    private let habitList: HabitList
    private let habitId: Int64
    private let modified: Habit

    public init(habitList: HabitList, habitId: Int64, modified: Habit) {
        self.habitList = habitList
        self.habitId = habitId
        self.modified = modified
    }

    public func run() {
        guard let habit = habitList.getById(habitId) else { return }
        habit.copyFrom(modified)
        habitList.update(habit)
        habit.observable.notifyListeners()
        habit.recompute()
        habitList.resort()
    }
}

/// Port of `DeleteHabitsCommand`.
public final class DeleteHabitsCommand: Command {
    private let habitList: HabitList
    private let selected: [Habit]

    public init(habitList: HabitList, selected: [Habit]) {
        self.habitList = habitList
        self.selected = selected
    }

    public func run() {
        for h in selected {
            habitList.remove(h)
        }
    }
}

/// Port of `ArchiveHabitsCommand`.
public final class ArchiveHabitsCommand: Command {
    private let habitList: HabitList
    private let selected: [Habit]

    public init(habitList: HabitList, selected: [Habit]) {
        self.habitList = habitList
        self.selected = selected
    }

    public func run() {
        for h in selected {
            h.isArchived = true
        }
        habitList.update(selected)
    }
}

/// Port of `UnarchiveHabitsCommand`.
public final class UnarchiveHabitsCommand: Command {
    private let habitList: HabitList
    private let selected: [Habit]

    public init(habitList: HabitList, selected: [Habit]) {
        self.habitList = habitList
        self.selected = selected
    }

    public func run() {
        for h in selected {
            h.isArchived = false
        }
        habitList.update(selected)
    }
}

/// Port of `ChangeHabitColorCommand`.
public final class ChangeHabitColorCommand: Command {
    private let habitList: HabitList
    private let selected: [Habit]
    private let newColor: PaletteColor

    public init(habitList: HabitList, selected: [Habit], newColor: PaletteColor) {
        self.habitList = habitList
        self.selected = selected
        self.newColor = newColor
    }

    public func run() {
        for h in selected {
            h.color = newColor
        }
        habitList.update(selected)
    }
}

/// Port of `ChangeHabitCategoryCommand`.
public final class ChangeHabitCategoryCommand: Command {
    private let habitList: HabitList
    private let selected: [Habit]
    private let category: String

    public init(habitList: HabitList, selected: [Habit], category: String) {
        self.habitList = habitList
        self.selected = selected
        self.category = category
    }

    public func run() {
        for h in selected {
            h.category = category
        }
        habitList.update(selected)
        habitList.resort()
    }
}

/// Port of `RenameCategoryCommand`.
public final class RenameCategoryCommand: Command {
    private let habitList: HabitList
    private let oldCategory: String
    private let newCategory: String

    public init(habitList: HabitList, oldCategory: String, newCategory: String) {
        self.habitList = habitList
        self.oldCategory = oldCategory
        self.newCategory = newCategory
    }

    public func run() {
        let updated = habitList.allHabits().filter { $0.category == oldCategory }
        if updated.isEmpty { return }
        for h in updated {
            h.category = newCategory
        }
        habitList.update(updated)
        habitList.resort()
    }
}

/// Port of `ReorderHabitCommand` and `ReorderTarget`.
public enum ReorderTarget {
    case before(Habit)
    case after(Habit)
}

public final class ReorderHabitCommand: Command {
    private let habitList: HabitList
    private let habit: Habit
    private let target: ReorderTarget?
    private let category: String

    public init(habitList: HabitList, habit: Habit, target: ReorderTarget?, category: String) {
        self.habitList = habitList
        self.habit = habit
        self.target = target
        self.category = category
    }

    public func run() {
        habit.category = category
        switch target {
        case .before(let ref):
            habitList.moveBefore(habit, ref: ref)
        case .after(let ref):
            habitList.moveAfter(habit, ref: ref)
        case .none:
            break
        }
        habitList.update([habit])
        habitList.resort()
    }
}

/// Port of `CreateRepetitionCommand`:
/// Updates or creates a repetition entry on a specific date, then persists and recomputes scores/streaks.
public final class CreateRepetitionCommand: Command {
    private let habitList: HabitList
    private let habit: Habit
    private let timestamp: LocalDate
    private let value: Int
    private let notes: String

    public init(
        habitList: HabitList,
        habit: Habit,
        timestamp: LocalDate,
        value: Int,
        notes: String = ""
    ) {
        self.habitList = habitList
        self.habit = habit
        self.timestamp = timestamp
        self.value = value
        self.notes = notes
    }

    public func run() {
        let original = habit.originalEntries
        if habit.isNumerical {
            if value == Entry.unknown && notes.isEmpty {
                // Remove entry by resetting to UNKNOWN
                original.add(Entry(date: timestamp, value: Entry.unknown, notes: ""))
            } else {
                original.add(Entry(date: timestamp, value: value, notes: notes))
            }
        } else {
            if value == Entry.unknown && notes.isEmpty {
                original.add(Entry(date: timestamp, value: Entry.unknown, notes: ""))
            } else if value == Entry.yesAuto {
                // If user sets back to auto/no, store NO unless notes present
                original.add(Entry(date: timestamp, value: Entry.no, notes: notes))
            } else {
                original.add(Entry(date: timestamp, value: value, notes: notes))
            }
        }
        habit.recompute()
        habit.observable.notifyListeners()
        habitList.resort()
    }
}
