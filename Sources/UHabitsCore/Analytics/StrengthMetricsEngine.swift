// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Evaluates habit strength tiers, score decay half-lives, and required consistency targets
/// based on Loop's exact EMA formula `multiplier = 0.5^(sqrt(freq)/13)`.
public struct StrengthMetricsEngine: Sendable {
    public enum StrengthTier: Int, CaseIterable, Sendable {
        case starting = 0
        case developing = 1
        case building = 2
        case strong = 3
        case automatic = 4
        case mastered = 5

        public var title: String {
            switch self {
            case .starting: return "Starting"
            case .developing: return "Developing"
            case .building: return "Building"
            case .strong: return "Strong"
            case .automatic: return "Automatic"
            case .mastered: return "Mastered"
            }
        }

        public var minimumScore: Double {
            switch self {
            case .starting: return 0.0
            case .developing: return 0.25
            case .building: return 0.50
            case .strong: return 0.70
            case .automatic: return 0.85
            case .mastered: return 0.95
            }
        }

        public static func classify(score: Double) -> StrengthTier {
            let clamped = min(1.0, max(0.0, score))
            if clamped >= 0.95 { return .mastered }
            if clamped >= 0.85 { return .automatic }
            if clamped >= 0.70 { return .strong }
            if clamped >= 0.50 { return .building }
            if clamped >= 0.25 { return .developing }
            return .starting
        }
    }

    /// Returns Loop's exact daily retention multiplier for a given frequency.
    public static func dailyMultiplier(frequency: Frequency) -> Double {
        pow(0.5, sqrt(frequency.toDouble) / 13.0)
    }

    /// Number of consecutive missed days required to decay a 100% score down to `targetScore`.
    public static func daysToDecay(from startScore: Double = 1.0, to targetScore: Double, frequency: Frequency) -> Int {
        guard targetScore > 0 && targetScore < startScore else { return 0 }
        let m = dailyMultiplier(frequency: frequency,)
        guard m > 0 && m < 1 else { return 0 }
        // startScore * m^days = targetScore => days = ln(targetScore/startScore)/ln(m)
        let ratio = targetScore / startScore
        let days = log(ratio) / log(m)
        if !days.isFinite || days <= 0 { return 0 }
        return Int(ceil(days))
    }

    /// Number of consecutive perfect completions needed to climb from `startScore` to `targetScore`.
    public static func daysToAchieve(from startScore: Double = 0.0, to targetScore: Double = 0.99, frequency: Frequency) -> Int {
        let m = dailyMultiplier(frequency: frequency)
        let oneMinusM = 1.0 - m
        let remaining = max(0.0, 1.0 - startScore)
        guard remaining > 1e-9, oneMinusM > 0 else { return 0 }
        // 1 - score_n = (1 - startScore) * m^n = remaining => n = ln(remaining) / ln(m)
        let days = log(remaining) / log(m)
        if !days.isFinite || days <= 0 { return 0 }
        return Int(ceil(days))
    }

    /// Required repetition count in a standard calendar week to maintain the habit's frequency.
    public static func weeklyTargetRepetitions(frequency: Frequency) -> Double {
        let dailyRate = frequency.toDouble
        if frequency.denominator == 7 {
            return Double(frequency.numerator)
        }
        if frequency.denominator == 30 || frequency.denominator == 31 {
            return Double(frequency.numerator) * 7.0 / 30.0
        }
        return dailyRate * 7.0
    }

    /// Required repetition count in a 30-day month.
    public static func monthlyTargetRepetitions(frequency: Frequency) -> Double {
        if frequency.denominator == 30 || frequency.denominator == 31 {
            return Double(frequency.numerator)
        }
        if frequency.denominator == 7 {
            return Double(frequency.numerator) * 30.0 / 7.0
        }
        return frequency.toDouble * 30.0
    }

    /// Computes a full strength profile for a habit on `today`.
    public static func profile(for habit: Habit, today: LocalDate = DateContext.getToday()) -> StrengthProfile {
        let score = habit.scores[today].value
        let tier = StrengthTier.classify(score: score)
        let multiplier = dailyMultiplier(frequency: habit.frequency)
        let halfLifeDays: Double
        if multiplier > 0 && multiplier < 1 {
            halfLifeDays = log(0.5) / log(multiplier)
        } else {
            halfLifeDays = 1000.0
        }
        let daysTo95 = daysToAchieve(from: score, to: 0.95, frequency: habit.frequency)
        let daysTo99 = daysToAchieve(from: score, to: 0.99, frequency: habit.frequency)
        let daysToDrop50 = daysToDecay(from: score, to: score * 0.5, frequency: habit.frequency)

        return StrengthProfile(
            habitUUID: habit.uuid,
            scoreToday: score,
            tier: tier,
            dailyRetentionMultiplier: multiplier,
            scoreHalfLifeDays: halfLifeDays,
            daysTo95PercentIfPerfect: daysTo95,
            daysTo99PercentIfPerfect: daysTo99,
            daysToHalfScoreIfAbandoned: daysToDrop50,
            weeklyTargetRepetitions: weeklyTargetRepetitions(frequency: habit.frequency),
            monthlyTargetRepetitions: monthlyTargetRepetitions(frequency: habit.frequency)
        )
    }
}

public struct StrengthProfile: Equatable, Sendable {
    public let habitUUID: String
    public let scoreToday: Double
    public let tier: StrengthMetricsEngine.StrengthTier
    public let dailyRetentionMultiplier: Double
    public let scoreHalfLifeDays: Double
    public let daysTo95PercentIfPerfect: Int
    public let daysTo99PercentIfPerfect: Int
    public let daysToHalfScoreIfAbandoned: Int
    public let weeklyTargetRepetitions: Double
    public let monthlyTargetRepetitions: Double

    public var scorePercent: Int {
        Int((min(1.0, max(0.0, scoreToday)) * 100.0).rounded())
    }

    public var summaryDescription: String {
        String(
            format: "%@ (%d%%) — half-life %.1f days, ~%d perfect days to 99%%",
            tier.title,
            scorePercent,
            scoreHalfLifeDays,
            daysTo99PercentIfPerfect
        )
    }
}

/// Computes cross-habit correlations, distribution histograms, and rolling performance indices.
public struct CrossHabitAnalytics: Sendable {
    public struct CorrelationPair: Equatable, Sendable {
        public let habitAName: String
        public let habitBName: String
        public let pearsonR: Double
        public let sampleDays: Int
    }

    public struct StreakHistogram: Equatable, Sendable {
        public let bucketLabel: String
        public let count: Int
    }

    /// Computes Pearson correlation coefficient between two habits' daily scores over the last `windowDays`.
    public static func pearsonCorrelation(
        habitA: Habit,
        habitB: Habit,
        windowDays: Int = 90,
        today: LocalDate = DateContext.getToday()
    ) -> CorrelationPair {
        let window = max(3, windowDays)
        let from = today.minus(window - 1)
        let rangeA = habitA.scores.getByInterval(from: from, to: today).reversed().map { $0.value }
        let rangeB = habitB.scores.getByInterval(from: from, to: today).reversed().map { $0.value }
        let n = min(rangeA.count, rangeB.count)
        guard n >= 2 else {
            return CorrelationPair(habitAName: habitA.name, habitBName: habitB.name, pearsonR: 0.0, sampleDays: n)
        }
        let meanA = rangeA.prefix(n).reduce(0.0, +) / Double(n)
        let meanB = rangeB.prefix(n).reduce(0.0, +) / Double(n)
        var num = 0.0
        var denA = 0.0
        var denB = 0.0
        for i in 0..<n {
            let da = rangeA[i] - meanA
            let db = rangeB[i] - meanB
            num += da * db
            denA += da * da
            denB += db * db
        }
        let denom = sqrt(denA * denB)
        let r = denom > 1e-12 ? min(1.0, max(-1.0, num / denom)) : 0.0
        return CorrelationPair(
            habitAName: habitA.name,
            habitBName: habitB.name,
            pearsonR: r,
            sampleDays: n
        )
    }

    /// Computes all pairwise correlations among the given habits, sorted by strongest absolute correlation.
    public static func allCorrelations(
        habits: [Habit],
        windowDays: Int = 60,
        today: LocalDate = DateContext.getToday()
    ) -> [CorrelationPair] {
        guard habits.count >= 2 else { return [] }
        var pairs: [CorrelationPair] = []
        for i in 0..<habits.count {
            for j in (i + 1)..<habits.count {
                pairs.append(pearsonCorrelation(
                    habitA: habits[i],
                    habitB: habits[j],
                    windowDays: windowDays,
                    today: today
                ))
            }
        }
        return pairs.sorted { abs($0.pearsonR) > abs($1.pearsonR) }
    }

    /// Builds a histogram of all streak lengths in a habit.
    public static func streakLengthHistogram(for habit: Habit) -> [StreakHistogram] {
        let streaks = habit.streaks.allStreaks
        let buckets: [(String, Range<Int>)] = [
            ("1 day", 1..<2),
            ("2-3 days", 2..<4),
            ("4-6 days", 4..<7),
            ("7-13 days", 7..<14),
            ("14-29 days", 14..<30),
            ("30-59 days", 30..<60),
            ("60+ days", 60..<100_000)
        ]
        return buckets.map { label, range in
            let count = streaks.filter { range.contains($0.length) }.count
            return StreakHistogram(bucketLabel: label, count: count)
        }
    }

    /// Computes the average score across weekdays (Monday..Sunday) for a habit.
    public static func weekdayScoreProfile(
        for habit: Habit,
        windowDays: Int = 120,
        today: LocalDate = DateContext.getToday()
    ) -> [(day: DayOfWeek, averageScore: Double, count: Int)] {
        let from = today.minus(max(7, windowDays) - 1)
        let scores = habit.scores.getByInterval(from: from, to: today)
        var sums: [DayOfWeek: Double] = [:]
        var counts: [DayOfWeek: Int] = [:]
        for s in scores {
            let dow = s.date.dayOfWeek
            sums[dow, default: 0.0] += s.value
            counts[dow, default: 0] += 1
        }
        return DayOfWeek.allCases.map { dow in
            let c = counts[dow] ?? 0
            let avg = c > 0 ? (sums[dow] ?? 0.0) / Double(c) : 0.0
            return (dow, avg, c)
        }
    }

    /// Estimates probability that a habit will be completed on the next expected day based on recent 30-day checkmark ratio.
    public static func estimatedCompletionProbability(
        for habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> Double {
        let from = today.minus(29)
        let expected = habit.computedEntries.getByInterval(from: from, to: today).filter {
            $0.value != Entry.skip && $0.value != Entry.yesAuto && $0.value != Entry.unknown
        }
        if expected.isEmpty {
            return min(1.0, max(0.0, habit.scores[today].value))
        }
        let done = expected.filter { $0.value == Entry.yesManual || $0.completed }.count
        return Double(done) / Double(expected.count)
    }
}
