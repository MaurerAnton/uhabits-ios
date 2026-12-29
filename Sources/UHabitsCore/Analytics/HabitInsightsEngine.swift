// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Advanced habit insights, consistency indices, break-risk estimation,
/// natural-language coaching summaries, and schedule recommendations.
public struct HabitInsightsEngine: Sendable {
    public struct ConsistencyMetrics: Equatable, Sendable {
        public let habitUUID: String
        public let windowDays: Int
        public let completionRate: Double
        public let expectedDays: Int
        public let completedDays: Int
        public let skippedDays: Int
        public let missedDays: Int
        public let currentStreak: Int
        public let longestStreak: Int
        public let score30DayAvg: Double
        public let scoreTrendSlope: Double
        public let volatility: Double
        public let recoveryRate: Double
    }

    public struct BreakRiskAssessment: Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let riskScore: Double // 0.0 (safe) .. 1.0 (high risk of breaking)
        public let riskLevel: RiskLevel
        public let reasons: [String]

        public enum RiskLevel: String, CaseIterable, Sendable {
            case low = "Low"
            case moderate = "Moderate"
            case high = "High"
            case critical = "Critical"
        }
    }

    public struct CoachRecommendation: Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let headline: String
        public let detail: String
        public let priority: Int // 1 (highest) .. 5
    }

    public struct WeekdayStrength: Equatable, Sendable {
        public let dayOfWeek: DayOfWeek
        public let completionRate: Double
        public let sampleCount: Int
    }

    public struct NumericalSummary: Equatable, Sendable {
        public let count: Int
        public let mean: Double
        public let median: Double
        public let minValue: Double
        public let maxValue: Double
        public let standardDeviation: Double
        public let p90: Double
        public let totalSum: Double
    }

    /// Computes rolling consistency metrics over the past `windowDays` days.
    public static func consistencyMetrics(
        for habit: Habit,
        windowDays: Int = 30,
        today: LocalDate = DateContext.getToday()
    ) -> ConsistencyMetrics {
        let window = max(1, windowDays)
        let from = today.minus(window - 1)
        let entries = habit.computedEntries.getByInterval(from: from, to: today)

        var completed = 0
        var skipped = 0
        var missed = 0
        var expected = 0
        var scoreSum = 0.0

        for e in entries {
            scoreSum += habit.scores[e.date].value
            if e.value == Entry.skip {
                skipped += 1
            } else if e.completed {
                completed += 1
                expected += 1
            } else if e.date <= today {
                missed += 1
                expected += 1
            }
        }

        let completionRate = expected > 0 ? Double(completed) / Double(expected) : 0.0
        let avgScore = entries.isEmpty ? 0.0 : scoreSum / Double(entries.count)
        let slope = HabitQueryEngine.scoreTrendSlope(habit: habit, days: window, today: today)

        // Score standard deviation over window
        var varSum = 0.0
        for e in entries {
            let diff = habit.scores[e.date].value - avgScore
            varSum += diff * diff
        }
        let volatility = entries.count > 1 ? sqrt(varSum / Double(entries.count - 1)) : 0.0

        // Recovery rate: probability of completing the day after a missed day
        let recoveryRate = computeRecoveryRate(habit: habit, from: from, to: today)
        let currentStreak = currentStreakLength(habit: habit, today: today)
        let longest = habit.streaks.getBest(1).first?.length ?? 0

        return ConsistencyMetrics(
            habitUUID: habit.uuid,
            windowDays: window,
            completionRate: completionRate,
            expectedDays: expected,
            completedDays: completed,
            skippedDays: skipped,
            missedDays: missed,
            currentStreak: currentStreak,
            longestStreak: longest,
            score30DayAvg: avgScore,
            scoreTrendSlope: slope,
            volatility: volatility,
            recoveryRate: recoveryRate
        )
    }

    /// Computes probability that a habit bounces back on the day immediately following a miss.
    public static func computeRecoveryRate(
        habit: Habit,
        from: LocalDate,
        to: LocalDate
    ) -> Double {
        guard from.isOlderThan(to) else { return 0.0 }
        var missCount = 0
        var recoveredCount = 0
        var cursor = from
        while cursor < to {
            let todayEntry = habit.computedEntries.get(cursor)
            let nextEntry = habit.computedEntries.get(cursor.plus(1))
            if todayEntry.value == Entry.no && todayEntry.value != Entry.yesAuto {
                if todayEntry.value == Entry.no {
                    missCount += 1
                    if nextEntry.completed || nextEntry.value == Entry.yesManual {
                        recoveredCount += 1
                    }
                }
            }
            cursor = cursor.plus(1)
        }
        return missCount > 0 ? Double(recoveredCount) / Double(missCount) : 0.0
    }

    public static func currentStreakLength(habit: Habit, today: LocalDate = DateContext.getToday()) -> Int {
        var count = 0
        var cursor = today
        while habit.computedEntries.get(cursor).completed {
            count += 1
            cursor = cursor.minus(1)
            if count > 36_500 { break }
        }
        return count
    }

    /// Estimates risk (0..1) that the habit will lapse in the coming week.
    public static func assessBreakRisk(
        for habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> BreakRiskAssessment {
        let m = consistencyMetrics(for: habit, windowDays: 21, today: today)
        var risk = 0.0
        var reasons: [String] = []

        if m.score30DayAvg < 0.30 {
            risk += 0.40
            reasons.append("Habit score is below 30%")
        } else if m.score30DayAvg < 0.55 {
            risk += 0.22
            reasons.append("Habit score is still building")
        }

        if m.scoreTrendSlope < -0.004 {
            risk += 0.25
            reasons.append("Score has declined noticeably over recent weeks")
        }

        if m.currentStreak == 0 {
            risk += 0.20
            reasons.append("Not yet completed today")
        } else if m.currentStreak >= 7 {
            risk -= 0.15
            reasons.append("Active streak of \(m.currentStreak) days")
        }

        if m.volatility > 0.22 {
            risk += 0.15
            reasons.append("High day-to-day score volatility")
        }

        if m.recoveryRate > 0.5 && m.missedDays >= 2 {
            risk -= 0.10
            reasons.append("Strong recovery rate after misses")
        }

        let clamped = min(1.0, max(0.0, risk))
        let level: BreakRiskAssessment.RiskLevel
        switch clamped {
        case 0.0..<0.25: level = .low
        case 0.25..<0.50: level = .moderate
        case 0.50..<0.75: level = .high
        default: level = .critical
        }

        return BreakRiskAssessment(
            habitUUID: habit.uuid,
            habitName: habit.name,
            riskScore: clamped,
            riskLevel: level,
            reasons: reasons
        )
    }

    /// Generates prioritized coaching recommendations across all habits.
    public static func recommendations(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> [CoachRecommendation] {
        let habits = habitList.allHabits().filter { !$0.isArchived }
        var recs: [CoachRecommendation] = []

        for h in habits {
            let risk = assessBreakRisk(for: h, today: today)
            let metrics = consistencyMetrics(for: h, windowDays: 30, today: today)

            if !h.isCompletedOn(today) && risk.riskScore >= 0.45 {
                recs.append(CoachRecommendation(
                    habitUUID: h.uuid,
                    habitName: h.name,
                    headline: "Complete \"\(h.name)\" today",
                    detail: "Risk level is \(risk.riskLevel.rawValue). Logging today stabilizes your score at \(Int((metrics.score30DayAvg * 100).rounded()))%.",
                    priority: 1
                ))
            } else if metrics.scoreTrendSlope > 0.003 && metrics.currentStreak >= 3 {
                recs.append(CoachRecommendation(
                    habitUUID: h.uuid,
                    habitName: h.name,
                    headline: "\"\(h.name)\" is gaining momentum",
                    detail: "You are on a \(metrics.currentStreak)-day streak and your trend is improving.",
                    priority: 2
                ))
            } else if metrics.skippedDays >= 3 {
                recs.append(CoachRecommendation(
                    habitUUID: h.uuid,
                    habitName: h.name,
                    headline: "Review schedule for \"\(h.name)\"",
                    detail: "You skipped \(metrics.skippedDays) days in the last 30 days. Consider adjusting frequency.",
                    priority: 3
                ))
            }
        }

        return recs.sorted { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.habitName < b.habitName
        }
    }

    /// Computes completion rate per weekday over the last `windowDays`.
    public static func weekdayStrengthProfile(
        for habit: Habit,
        windowDays: Int = 90,
        today: LocalDate = DateContext.getToday()
    ) -> [WeekdayStrength] {
        let from = today.minus(max(7, windowDays) - 1)
        let entries = habit.computedEntries.getByInterval(from: from, to: today)
        var expectedByDay: [DayOfWeek: Int] = [:]
        var completedByDay: [DayOfWeek: Int] = [:]

        for e in entries {
            if e.value == Entry.skip { continue }
            let dow = e.date.dayOfWeek
            expectedByDay[dow, default: 0] += 1
            if e.completed { completedByDay[dow, default: 0] += 1 }
        }

        return DayOfWeek.allCases.map { dow in
            let exp = expectedByDay[dow] ?? 0
            let comp = completedByDay[dow] ?? 0
            return WeekdayStrength(
                dayOfWeek: dow,
                completionRate: exp > 0 ? Double(comp) / Double(exp) : 0.0,
                sampleCount: exp
            )
        }
    }

    /// Computes statistical summary of logged numerical values (excluding SKIP and UNKNOWN).
    public static func numericalSummary(for habit: Habit) -> NumericalSummary {
        let vals: [Double] = habit.originalEntries.getKnown()
            .filter { $0.value > 0 && $0.value != Entry.skip && $0.value != Entry.yesManual && $0.value != Entry.yesAuto && $0.value != Entry.no }
            .map { Double($0.value) / 1000.0 }
        guard !vals.isEmpty else {
            return NumericalSummary(count: 0, mean: 0, median: 0, minValue: 0, maxValue: 0, standardDeviation: 0, p90: 0, totalSum: 0)
        }
        let sorted = vals.sorted()
        let n = sorted.count
        let sum = sorted.reduce(0.0, +)
        let mean = sum / Double(n)
        let median: Double
        if n % 2 == 0 {
            median = (sorted[n / 2 - 1] + sorted[n / 2]) / 2.0
        } else {
            median = sorted[n / 2]
        }
        let varSum = sorted.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) }
        let stdDev = n > 1 ? sqrt(varSum / Double(n - 1)) : 0.0
        let p90Idx = min(n - 1, Int(floor(Double(n - 1) * 0.9)))
        return NumericalSummary(
            count: n,
            mean: mean,
            median: median,
            minValue: sorted.first ?? 0,
            maxValue: sorted.last ?? 0,
            standardDeviation: stdDev,
            p90: sorted[p90Idx],
            totalSum: sum
        )
    }

    /// Suggests an adjusted frequency when a habit is repeatedly skipped or missed.
    public static func suggestedFrequency(
        for habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> Frequency {
        let m = consistencyMetrics(for: habit, windowDays: 30, today: today)
        if m.completionRate < 0.4 && habit.frequency.numerator > 1 {
            let reduced = max(1, habit.frequency.numerator - 1)
            return Frequency(reduced, habit.frequency.denominator)
        }
        if m.completionRate > 0.9 && habit.frequency.numerator == 1 && habit.frequency.denominator > 1 {
            return Frequency(max(1, habit.frequency.denominator / 2), habit.frequency.denominator)
        }
        return habit.frequency
    }
}
