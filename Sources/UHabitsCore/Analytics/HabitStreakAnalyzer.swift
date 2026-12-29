// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Deep streak analysis engine: active vs best streaks, completion gap statistics,
/// dry spells, momentum velocity, and month-over-month streak comparisons.
public struct HabitStreakAnalyzer: Sendable {
    public struct StreakProfile: Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let currentStreak: Int
        public let bestStreakLength: Int
        public let totalStreakCount: Int
        public let averageStreakLength: Double
        public let medianStreakLength: Double
        public let longestDrySpell: Int
        public let averageGapBetweenStreaks: Double
        public let isOnRecordPace: Bool
        public let streakTopRanges: [Streak]
    }

    public struct MonthlyStreakComparison: Equatable, Sendable {
        public let currentMonthCompletedDays: Int
        public let previousMonthCompletedDays: Int
        public let deltaDays: Int
        public let bestStreakInCurrentMonth: Int
    }

    /// Computes a comprehensive streak profile for a habit.
    public static func analyze(
        habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> StreakProfile {
        let best = habit.streaks.getBest(50)
        let current = HabitInsightsEngine.currentStreakLength(habit: habit, today: today)
        let lengths = best.map { $0.length }
        let bestLen = lengths.max() ?? 0
        let avgLen = lengths.isEmpty ? 0.0 : Double(lengths.reduce(0, +)) / Double(lengths.count)
        let medianLen: Double
        if lengths.isEmpty {
            medianLen = 0.0
        } else {
            let sorted = lengths.sorted()
            let mid = sorted.count / 2
            medianLen = sorted.count % 2 == 0
                ? Double(sorted[mid - 1] + sorted[mid]) / 2.0
                : Double(sorted[mid])
        }

        // Compute dry spell lengths between consecutive streaks (chronological)
        let chrono = best.sorted { $0.start < $1.start }
        var longestDry = 0
        var totalGapDays = 0
        var gapSamples = 0
        if chrono.count >= 2 {
            for i in 1..<chrono.count {
                let prevEnd = chrono[i - 1].end
                let nextStart = chrono[i].start
                let gap = nextStart.daysUntil(prevEnd) - 1
                if gap > 0 {
                    totalGapDays += gap
                    gapSamples += 1
                    if gap > longestDry { longestDry = gap }
                }
            }
        }

        // Also check dry spell from last streak end to today (if not currently completed)
        if let latest = chrono.last, latest.end < today {
            let trailingGap = latest.end.daysUntil(today) - 1
            if trailingGap > longestDry && trailingGap < 3650 {
                longestDry = trailingGap
            }
        }

        let avgGap = gapSamples > 0 ? Double(totalGapDays) / Double(gapSamples) : 0.0
        let onRecordPace = current > 0 && current >= bestLen && bestLen > 0

        return StreakProfile(
            habitUUID: habit.uuid,
            habitName: habit.name,
            currentStreak: current,
            bestStreakLength: bestLen,
            totalStreakCount: best.count,
            averageStreakLength: avgLen,
            medianStreakLength: medianLen,
            longestDrySpell: longestDry,
            averageGapBetweenStreaks: avgGap,
            isOnRecordPace: onRecordPace,
            streakTopRanges: Array(best.prefix(10))
        )
    }

    /// Compares completed days and best single streak between the current month and previous month.
    public static func compareMonthOverMonth(
        habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> MonthlyStreakComparison {
        let currStart = today.startOfMonth()
        let currLen = today.day
        let prevEnd = currStart.minus(1)
        let prevStart = prevEnd.startOfMonth()
        let prevLen = prevEnd.day

        let currEntries = habit.computedEntries.getByInterval(from: currStart, to: today)
        let currDone = currEntries.filter { $0.completed }.count
        let currBest = maxRunLength(in: Array(currEntries.reversed()))

        let prevEntries = habit.computedEntries.getByInterval(
            from: prevStart,
            to: LocalDate(year: prevEnd.year, month: prevEnd.month, day: prevLen)
        )
        let prevDone = prevEntries.filter { $0.completed }.count

        return MonthlyStreakComparison(
            currentMonthCompletedDays: currDone,
            previousMonthCompletedDays: prevDone,
            deltaDays: currDone - prevDone,
            bestStreakInCurrentMonth: currBest
        )
    }

    /// Computes the longest contiguous run of completed entries in chronological order.
    public static func maxRunLength(in chronological: [Entry]) -> Int {
        var best = 0
        var current = 0
        for entry in chronological {
            if entry.completed {
                current += 1
                if current > best { best = current }
            } else if entry.value != Entry.skip {
                current = 0
            }
        }
        return best
    }

    /// Returns true if a habit is eligible for a streak milestone celebration today.
    public static func newlyReachedMilestone(
        currentStreak: Int,
        previousStreak: Int
    ) -> Int? {
        let milestones = [3, 7, 14, 21, 30, 50, 100, 180, 365]
        for m in milestones where currentStreak >= m && previousStreak < m {
            return m
        }
        return nil
    }

    /// Computes consecutive days completed ending at today (or yesterday if today is not yet completed).
    public static func liveStreak(
        habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> (length: Int, includesToday: Bool) {
        let todayCompleted = habit.computedEntries.get(today).completed
        var cursor = todayCompleted ? today : today.minus(1)
        var length = 0
        while habit.computedEntries.get(cursor).completed {
            length += 1
            cursor = cursor.minus(1)
            if length > 36_500 { break }
        }
        return (length, todayCompleted)
    }
}
