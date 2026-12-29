// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `HistoryCardPresenter` click/long-press handling.
public final class HistoryCardBehavior {
    public enum TapKind {
        case shortPress
        case longPress
    }

    public enum Action: Equatable, Sendable {
        case showNumberPopup(LocalDate)
        case showCheckmarkPopup(LocalDate)
        case toggleDirectly(LocalDate)
        case openHistoryEditor
        case noOp
    }

    private let habit: Habit
    private let preferences: Preferences

    public init(habit: Habit, preferences: Preferences) {
        self.habit = habit
        self.preferences = preferences
    }

    public func resolveTap(date: LocalDate, kind: TapKind) -> Action {
        switch kind {
        case .longPress:
            if habit.isNumerical {
                return .showNumberPopup(date)
            } else if preferences.isShortToggleEnabled {
                return .showCheckmarkPopup(date)
            } else {
                return .toggleDirectly(date)
            }
        case .shortPress:
            if habit.isNumerical {
                return .showNumberPopup(date)
            } else if preferences.isShortToggleEnabled {
                return .toggleDirectly(date)
            } else {
                return .showCheckmarkPopup(date)
            }
        }
    }

    public func applyDirectToggle(date: LocalDate, commandRunner: CommandRunner, habitList: HabitList) {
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

    public func applyNumberInput(
        date: LocalDate,
        value: Double,
        notes: String,
        commandRunner: CommandRunner,
        habitList: HabitList
    ) {
        let thousands = Int((value * 1000.0).rounded())
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: max(0, thousands),
            notes: notes
        ))
    }

    public func applyCheckmarkInput(
        date: LocalDate,
        value: Int,
        notes: String,
        commandRunner: CommandRunner,
        habitList: HabitList
    ) {
        commandRunner.run(CreateRepetitionCommand(
            habitList: habitList,
            habit: habit,
            timestamp: date,
            value: value,
            notes: notes
        ))
    }
}

/// Port of `ShowHabitMenuPresenter` including deterministic Gaussian random data generator.
public final class ShowHabitMenuPresenter {
    public enum Message: Equatable, Sendable {
        case couldNotExport
        case habitArchived
        case habitUnarchived
    }

    private let commandRunner: CommandRunner
    private let habit: Habit
    private let habitList: HabitList
    private let screen: ListHabitsScreen
    private let preferences: Preferences

    public init(
        commandRunner: CommandRunner,
        habit: Habit,
        habitList: HabitList,
        screen: ListHabitsScreen,
        preferences: Preferences
    ) {
        self.commandRunner = commandRunner
        self.habit = habit
        self.habitList = habitList
        self.screen = screen
        self.preferences = preferences
    }

    public func canArchive() -> Bool {
        !habit.isArchived
    }

    public func canUnarchive() -> Bool {
        habit.isArchived
    }

    public func onEditHabit() {
        screen.showEditHabitsScreen(selected: [habit], isNew: false)
    }

    public func onArchiveHabits() {
        commandRunner.run(ArchiveHabitsCommand(habitList: habitList, selected: [habit]))
        screen.showMessage("Habit archived")
    }

    public func onUnarchiveHabits() {
        commandRunner.run(UnarchiveHabitsCommand(habitList: habitList, selected: [habit]))
        screen.showMessage("Habit unarchived")
    }

    public func onDeleteHabit() {
        screen.showDeleteConfirmationScreen(quantity: 1) { [weak self] in
            guard let self = self else { return }
            self.commandRunner.run(DeleteHabitsCommand(habitList: self.habitList, selected: [self.habit]))
            self.screen.close()
        }
    }

    public func onExportCSV(outputDirectory: String) {
        let exporter = HabitsCSVExporter(allHabits: habitList, selectedHabits: [habit])
        let bytes = exporter.writeArchive()
        let dateStr = DateContext.getToday().toCSVString()
        let filename = "Loop Habits CSV \(dateStr).zip"
        let dest = (outputDirectory as NSString).appendingPathComponent(filename)
        do {
            try bytes.write(to: URL(fileURLWithPath: dest), options: .atomic)
            screen.showSendFileScreen(filePath: dest)
        } catch {
            screen.showMessage("Could not export CSV")
        }
    }

    /// Exact port of `onRandomize`: populates 5 years of synthetic data using Box-Muller Gaussians.
    public func onRandomize(seed: UInt64? = nil) {
        let rng: GaussianRNG = seed.map { SeededGaussianRNG(seed: $0) } ?? SystemGaussianRNG()
        habit.originalEntries.clear()
        let today = DateContext.getToday()
        var strength = 50.0
        let totalDays = 365 * 5
        for i in 0..<totalDays {
            if i % 7 == 0 {
                strength = max(0.0, min(100.0, strength + 10.0 * rng.nextGaussian()))
            }
            let roll = Double(Int(rng.nextUniform() * 100.0))
            if roll > strength { continue }
            var value = Entry.yesManual
            if habit.isNumerical {
                let raw = (1000.0 + 250.0 * rng.nextGaussian() * (strength / 100.0)).rounded()
                value = max(0, Int(raw)) * 1000
            }
            habit.originalEntries.add(Entry(date: today.minus(i), value: value))
        }
        habit.recompute()
        screen.refresh()
    }
}

public protocol GaussianRNG {
    func nextUniform() -> Double
    func nextGaussian() -> Double
}

public extension GaussianRNG {
    func nextGaussian() -> Double {
        let u1 = max(1e-12, nextUniform())
        let u2 = nextUniform()
        return sqrt(-2.0 * log(u1)) * cos(2.0 * Double.pi * u2)
    }
}

public final class SystemGaussianRNG: GaussianRNG {
    public init() {}
    public func nextUniform() -> Double {
        Double.random(in: 1e-9..<1.0)
    }
}

/// Deterministic LCG + Box-Muller PRNG for reproducible unit tests of random data generation.
public final class SeededGaussianRNG: GaussianRNG {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public func nextUniform() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        let upper = Double((state >> 11) & 0x1FFFFFFFFFFFFF)
        return (upper / Double(0x1FFFFFFFFFFFFF)) * (1.0 - 1e-12) + 1e-12
    }
}

/// Port of `ShowHabitPresenter` helper methods for score card & bar card interval switching.
public final class ShowHabitPresenter {
    private let habit: Habit
    private let preferences: Preferences

    public init(habit: Habit, preferences: Preferences) {
        self.habit = habit
        self.preferences = preferences
    }

    public func onScoreSpinnerPosition(_ position: Int) {
        preferences.scoreCardSpinnerPosition = position
    }

    public func onBarNumericalSpinnerPosition(_ position: Int) {
        preferences.barCardNumericalSpinnerPosition = position
    }

    public func onBarBoolSpinnerPosition(_ position: Int) {
        preferences.barCardBoolSpinnerPosition = position
    }

    public func currentState(today: LocalDate = DateContext.getToday()) -> ShowHabitState {
        ShowHabitState.build(habit: habit, preferences: preferences, today: today)
    }

    public func currentScorePercentage(today: LocalDate = DateContext.getToday()) -> Int {
        let val = habit.scores[today].value
        return Int((min(1.0, max(0.0, val)) * 100.0).rounded())
    }

    public func currentStreakLength(today: LocalDate = DateContext.getToday()) -> Int {
        let entry = habit.computedEntries.get(today)
        guard entry.completed else { return 0 }
        var count = 1
        var cursor = today.minus(1)
        while habit.computedEntries.get(cursor).completed {
            count += 1
            cursor = cursor.minus(1)
            if count > 36_500 { break }
        }
        return count
    }
}
