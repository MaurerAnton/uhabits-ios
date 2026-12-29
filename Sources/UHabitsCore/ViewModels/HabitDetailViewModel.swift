// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Comprehensive ViewModel for the Habit Detail screen (`ShowHabitView`),
/// coordinating score/bar interval selection, history grid navigation, date popup editing,
/// streak inspection, and computed chart datasets.
public final class HabitDetailViewModel {
    private let habit: Habit
    private let habitList: HabitList
    private let preferences: Preferences
    private let commandRunner: CommandRunner

    public init(
        habit: Habit,
        habitList: HabitList,
        preferences: Preferences,
        commandRunner: CommandRunner
    ) {
        self.habit = habit
        self.habitList = habitList
        self.preferences = preferences
        self.commandRunner = commandRunner
    }

    public func buildState(today: LocalDate = DateContext.getToday()) -> ShowHabitState {
        ShowHabitState.build(habit: habit, preferences: preferences, today: today)
    }

    public func selectScoreInterval(_ spinnerPosition: Int) {
        preferences.scoreCardSpinnerPosition = max(0, min(ScoreCardState.bucketSizes.count - 1, spinnerPosition))
    }

    public func selectBarInterval(_ spinnerPosition: Int) {
        if habit.isNumerical {
            preferences.barCardNumericalSpinnerPosition = max(0, min(BarCardState.numericalBucketSizes.count - 1, spinnerPosition))
        } else {
            preferences.barCardBoolSpinnerPosition = max(0, min(BarCardState.boolBucketSizes.count - 1, spinnerPosition))
        }
    }

    public func scoreChartLayout(
        width: Double,
        height: Double,
        today: LocalDate = DateContext.getToday()
    ) -> ScoreChartLayout {
        let state = ScoreCardState.buildState(
            habit: habit,
            firstWeekday: preferences.firstWeekdayInt,
            spinnerPosition: preferences.scoreCardSpinnerPosition,
            today: today
        )
        return ScoreChartLayout.build(scoresNewestFirst: state.scores, width: width, height: height)
    }

    public func barChartLayout(
        width: Double,
        height: Double,
        today: LocalDate = DateContext.getToday()
    ) -> BarChartLayout {
        let state = BarCardState.buildState(
            habit: habit,
            firstWeekday: preferences.firstWeekdayInt,
            numericalSpinnerPosition: preferences.barCardNumericalSpinnerPosition,
            boolSpinnerPosition: preferences.barCardBoolSpinnerPosition,
            today: today
        )
        let values = state.entries.map { Double($0.value) }
        return BarChartLayout.build(
            width: width,
            height: height,
            series: [values],
            axisCount: state.entries.count
        )
    }

    public func historyLayout(width: Double, height: Double) -> HistoryChartLayout {
        HistoryChartLayout(
            width: width,
            height: height,
            firstWeekday: preferences.firstWeekday,
            today: DateContext.getToday()
        )
    }

    public func frequencyMatrix(today: LocalDate = DateContext.getToday()) -> FrequencyMatrixModel {
        let freq = habit.originalEntries.computeWeekdayFrequency(isNumerical: habit.isNumerical)
        return FrequencyMatrixModel(frequency: freq, firstWeekday: preferences.firstWeekday)
    }

    public func targetLayout(today: LocalDate = DateContext.getToday()) -> TargetChartLayout {
        TargetChartLayout.build(habit: habit, firstWeekday: preferences.firstWeekdayInt, today: today)
    }

    public func statistics(today: LocalDate = DateContext.getToday()) -> HabitStatistics {
        HabitStatistics.compute(for: habit, firstWeekday: preferences.firstWeekday, today: today)
    }

    public func milestones() -> HabitReportEngine.HabitMilestones {
        HabitReportEngine.milestones(for: habit)
    }

    public func trendAnalysis(today: LocalDate = DateContext.getToday()) -> HabitReportEngine.TrendAnalysis {
        HabitReportEngine.analyzeTrend(for: habit, today: today)
    }

    /// Handles single tap or long press on a date inside the History heatmap.
    @discardableResult
    public func handleHistoryTap(date: LocalDate, isLongPress: Bool) -> HistoryCardBehavior.Action {
        let behavior = HistoryCardBehavior(habit: habit, preferences: preferences)
        return behavior.resolveTap(date: date, kind: isLongPress ? .longPress : .shortPress)
    }

    /// Applies direct toggle on a date via History behavior.
    public func toggleHistoryDate(_ date: LocalDate) {
        let behavior = HistoryCardBehavior(habit: habit, preferences: preferences)
        behavior.applyDirectToggle(date: date, commandRunner: commandRunner, habitList: habitList)
    }

    /// Sets exact checkmark value & notes on a date.
    public func setHistoryCheckmark(date: LocalDate, value: Int, notes: String) {
        let behavior = HistoryCardBehavior(habit: habit, preferences: preferences)
        behavior.applyCheckmarkInput(
            date: date,
            value: value,
            notes: notes,
            commandRunner: commandRunner,
            habitList: habitList
        )
    }

    /// Sets exact numerical value & notes on a date.
    public func setHistoryNumerical(date: LocalDate, value: Double, notes: String) {
        let behavior = HistoryCardBehavior(habit: habit, preferences: preferences)
        behavior.applyNumberInput(
            date: date,
            value: value,
            notes: notes,
            commandRunner: commandRunner,
            habitList: habitList
        )
    }

    /// Marks a date range with a specified value in bulk.
    public func batchEditRange(from: LocalDate, to: LocalDate, value: Int) {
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
    }

    /// Exports this single habit to CSV ZIP data.
    public func exportSingleHabitCSV() -> Data {
        HabitsCSVExporter(allHabits: habitList, selectedHabits: [habit]).writeArchive()
    }

    public func canArchive() -> Bool { !habit.isArchived }
    public func canUnarchive() -> Bool { habit.isArchived }

    public func archive() {
        commandRunner.run(ArchiveHabitsCommand(habitList: habitList, selected: [habit]))
    }

    public func unarchive() {
        commandRunner.run(UnarchiveHabitsCommand(habitList: habitList, selected: [habit]))
    }

    public func delete() {
        commandRunner.run(DeleteHabitsCommand(habitList: habitList, selected: [habit]))
    }

    public func clearAllEntries() {
        habit.originalEntries.clear()
        habit.recompute()
        habitList.update(habit)
    }

    /// Returns the next N scheduled occurrences for this habit's reminder (first 14 days).
    public func upcomingReminderDates(
        daysAhead: Int = 14,
        today: LocalDate = DateContext.getToday()
    ) -> [LocalDate] {
        guard let rem = habit.reminder, !rem.days.isEmpty else { return [] }
        var result: [LocalDate] = []
        for offset in 0..<daysAhead {
            let d = today.plus(offset)
            if rem.days.contains(d.dayOfWeek) {
                result.append(d)
            }
        }
        return result
    }
}
