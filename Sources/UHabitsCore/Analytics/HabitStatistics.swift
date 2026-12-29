// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Aggregated statistics for a habit over time ranges, supporting the overview cards,
/// yearly heatmaps, weekday breakdowns, and trend analysis.
public struct HabitStatistics: Equatable, Sendable {
    public struct PeriodStat: Equatable, Sendable {
        public let label: String
        public let startDate: LocalDate
        public let completedDays: Int
        public let totalDays: Int
        public let totalValue: Double
        public let averageScore: Double

        public var completionRate: Double {
            totalDays > 0 ? Double(completedDays) / Double(totalDays) : 0.0
        }
    }

    public struct DayOfWeekStat: Equatable, Sendable {
        public let dayOfWeek: DayOfWeek
        public let completedCount: Int
        public let totalValue: Double
        public let averageScore: Double
    }

    public let habitUUID: String
    public let totalManualEntries: Int
    public let totalExpectedDays: Int
    public let totalCompletedDays: Int
    public let totalSkippedDays: Int
    public let bestStreakLength: Int
    public let currentStreakLength: Int
    public let scoreToday: Double
    public let scoreLastMonth: Double
    public let scoreLastYear: Double
    public let monthlyStats: [PeriodStat]
    public let quarterlyStats: [PeriodStat]
    public let yearlyStats: [PeriodStat]
    public let weekdayStats: [DayOfWeekStat]
    public let hasNotesCount: Int

    public var completionRate: Double {
        totalExpectedDays > 0 ? Double(totalCompletedDays) / Double(totalExpectedDays) : 0.0
    }

    /// Computes comprehensive statistics for a habit.
    public static func compute(
        for habit: Habit,
        firstWeekday: DayOfWeek = .monday,
        today: LocalDate = DateContext.getToday()
    ) -> HabitStatistics {
        let known = habit.computedEntries.getKnown()
        let oldest = known.last?.date ?? today
        let interval = habit.computedEntries.getByInterval(from: oldest, to: today)

        var expectedDays = 0
        var completedDays = 0
        var skippedDays = 0
        var notesCount = 0

        for e in interval {
            if e.value == Entry.skip {
                skippedDays += 1
                continue
            }
            if !e.date.isNewerThan(today) {
                expectedDays += 1
                if e.completed { completedDays += 1 }
                if !e.notes.isEmpty { notesCount += 1 }
            }
        }

        // Current streak (consecutive completed days ending at today or yesterday? Loop's streak uses completed days)
        var currentStreak = 0
        var cursor = today
        while habit.computedEntries.get(cursor).completed {
            currentStreak += 1
            cursor = cursor.minus(1)
            if currentStreak > 36_500 { break }
        }
        let bestStreak = habit.streaks.getBest(1).first?.length ?? 0

        // Monthly aggregation
        var monthlyBuckets: [LocalDate: [Entry]] = [:]
        var quarterlyBuckets: [LocalDate: [Entry]] = [:]
        var yearlyBuckets: [LocalDate: [Entry]] = [:]
        var weekdayCompleted = [Int](repeating: 0, count: 7)
        var weekdayValues = [Double](repeating: 0.0, count: 7)

        for e in interval {
            monthlyBuckets[e.date.startOfMonth(), default: []].append(e)
            quarterlyBuckets[e.date.startOfQuarter(), default: []].append(e)
            yearlyBuckets[e.date.startOfYear(), default: []].append(e)

            if habit.isNumerical && e.value != Entry.skip && e.value > 0 {
                weekdayValues[e.date.dayOfWeek.daysSinceSunday] += Double(e.value) / 1000.0
            }
            if e.value == Entry.yesManual {
                weekdayCompleted[e.date.dayOfWeek.daysSinceSunday] += 1
                if habit.isNumerical {
                    weekdayValues[e.date.dayOfWeek.daysSinceSunday] += Double(e.value) / 1000.0
                }
            }
        }

        let fmt = LocalDateFormatter()
        let monthlyStats = monthlyBuckets.keys.sorted(by: >).map { monthStart -> PeriodStat in
            buildPeriodStat(label: "\(fmt.shortMonthName(monthStart)) \(monthStart.year)", start: monthStart, entries: monthlyBuckets[monthStart] ?? [], habit: habit)
        }
        let quarterlyStats = quarterlyBuckets.keys.sorted(by: >).map { qStart -> PeriodStat in
            buildPeriodStat(label: fmt.quarterLabel(qStart), start: qStart, entries: quarterlyBuckets[qStart] ?? [], habit: habit)
        }
        let yearlyStats = yearlyBuckets.keys.sorted(by: >).map { yStart -> PeriodStat in
            buildPeriodStat(label: "\(yStart.year)", start: yStart, entries: yearlyBuckets[yStart] ?? [], habit: habit)
        }

        let weekdayOrder = DateContext.weekdaySequence(firstWeekday: firstWeekday)
        let weekdayStats = weekdayOrder.map { dow -> DayOfWeekStat in
            let idx = dow.daysSinceSunday
            let count = weekdayCompleted[idx]
            let val = weekdayValues[idx]
            let scores = interval.filter { $0.date.dayOfWeek == dow }.map { habit.scores[$0.date].value }
            let avg = scores.isEmpty ? 0.0 : scores.reduce(0.0, +) / Double(scores.count)
            return DayOfWeekStat(
                dayOfWeek: dow,
                completedCount: count,
                totalValue: val,
                averageScore: avg
            )
        }

        return HabitStatistics(
            habitUUID: habit.uuid,
            totalManualEntries: habit.totalManualCompletions(),
            totalExpectedDays: expectedDays,
            totalCompletedDays: completedDays,
            totalSkippedDays: skippedDays,
            bestStreakLength: bestStreak,
            currentStreakLength: currentStreak,
            scoreToday: habit.scores[today].value,
            scoreLastMonth: habit.scores[today.minus(30)].value,
            scoreLastYear: habit.scores[today.minus(365)].value,
            monthlyStats: monthlyStats,
            quarterlyStats: quarterlyStats,
            yearlyStats: yearlyStats,
            weekdayStats: weekdayStats,
            hasNotesCount: notesCount
        )
    }

    private static func buildPeriodStat(
        label: String,
        start: LocalDate,
        entries: [Entry],
        habit: Habit
    ) -> PeriodStat {
        var completed = 0
        var value = 0.0
        var scoreSum = 0.0
        var scoreCount = 0
        for e in entries {
            if e.completed { completed += 1 }
            if habit.isNumerical {
                if e.value != Entry.skip && e.value > 0 {
                    value += Double(e.value) / 1000.0
                }
            } else if e.value == Entry.yesManual {
                value += 1.0
            }
            scoreSum += habit.scores[e.date].value
            scoreCount += 1
        }
        return PeriodStat(
            label: label,
            startDate: start,
            completedDays: completed,
            totalDays: entries.count,
            totalValue: value,
            averageScore: scoreCount > 0 ? scoreSum / Double(scoreCount) : 0.0
        )
    }
}

/// Computes cross-habit summary metrics across all active habits.
public struct GlobalDashboardSummary: Equatable, Sendable {
    public let activeHabitCount: Int
    public let archivedHabitCount: Int
    public let completedTodayCount: Int
    public let enteredTodayCount: Int
    public let averageScore: Double
    public let highestScoringHabitName: String?
    public let longestActiveStreak: Int

    public static func compute(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> GlobalDashboardSummary {
        let all = habitList.allHabits()
        let active = all.filter { !$0.isArchived }
        let archived = all.filter { $0.isArchived }

        var completedToday = 0
        var enteredToday = 0
        var scoreSum = 0.0
        var bestScore = -1.0
        var bestHabitName: String?
        var longestStreak = 0

        for h in active {
            if h.isCompletedOn(today) { completedToday += 1 }
            if h.isEnteredToday() { enteredToday += 1 }
            let sc = h.scores[today].value
            scoreSum += sc
            if sc > bestScore {
                bestScore = sc
                bestHabitName = h.name
            }
            let best = h.streaks.getBest(1).first?.length ?? 0
            if best > longestStreak { longestStreak = best }
        }

        return GlobalDashboardSummary(
            activeHabitCount: active.count,
            archivedHabitCount: archived.count,
            completedTodayCount: completedToday,
            enteredTodayCount: enteredToday,
            averageScore: active.isEmpty ? 0.0 : scoreSum / Double(active.count),
            highestScoringHabitName: bestHabitName,
            longestActiveStreak: longestStreak
        )
    }
}
