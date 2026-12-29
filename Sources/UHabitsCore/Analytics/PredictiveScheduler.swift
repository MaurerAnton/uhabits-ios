// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Suggests optimal days of week for a habit based on historical completion patterns,
/// co-occurrence pairing with other habits, and reminder scheduling windows.
public struct PredictiveScheduler: Sendable {
    public struct DaySuggestion: Equatable, Sendable {
        public let dayOfWeek: DayOfWeek
        public let historicalCompletionRate: Double
        public let coOccurrenceLift: Double
        public let compositeScore: Double

        public var recommended: Bool {
            compositeScore >= 0.45
        }
    }

    public struct ScheduleOptimization: Equatable, Sendable {
        public let habitUUID: String
        public let currentFrequency: Frequency
        public let suggestions: [DaySuggestion]
        public let bestDays: [DayOfWeek]
        public let worstDays: [DayOfWeek]
        public let sevenDayForecast: [Double]
    }

    /// Computes per-day-of-week recommendations using historical completion rates and optional anchor habit.
    public static func optimizeSchedule(
        for habit: Habit,
        anchorHabit: Habit? = nil,
        windowDays: Int = 90,
        today: LocalDate = DateContext.getToday()
    ) -> ScheduleOptimization {
        let from = today.minus(max(14, windowDays) - 1)
        let entries = habit.computedEntries.getByInterval(from: from, to: today)

        var expCounts = [Int](repeating: 0, count: 7)
        var doneCounts = [Int](repeating: 0, count: 7)
        for e in entries {
            if e.value == Entry.skip { continue }
            let idx = e.date.dayOfWeek.daysSinceSunday
            expCounts[idx] += 1
            if e.completed || e.value == Entry.yesManual {
                doneCounts[idx] += 1
            }
        }

        var anchorRates = [Double](repeating: 0.0, count: 7)
        if let anchor = anchorHabit {
            let anchorEntries = anchor.computedEntries.getByInterval(from: from, to: today)
            var aExp = [Int](repeating: 0, count: 7)
            var aDone = [Int](repeating: 0, count: 7)
            for e in anchorEntries where e.value != Entry.skip {
                let idx = e.date.dayOfWeek.daysSinceSunday
                aExp[idx] += 1
                if e.completed || e.value == Entry.yesManual { aDone[idx] += 1 }
            }
            for i in 0..<7 {
                anchorRates[i] = aExp[i] > 0 ? Double(aDone[i]) / Double(aExp[i]) : 0.5
            }
        }

        var suggestions: [DaySuggestion] = []
        var bestScore = -1.0
        var worstScore = 2.0

        for dow in DayOfWeek.allCases {
            let idx = dow.daysSinceSunday
            let rate = expCounts[idx] > 0 ? Double(doneCounts[idx]) / Double(expCounts[idx]) : 0.5
            let lift = anchorHabit != nil ? max(0.0, anchorRates[idx] - 0.5) : 0.0
            let composite = min(1.0, max(0.0, rate * 0.85 + lift * 0.15))
            if composite > bestScore { bestScore = composite }
            if composite < worstScore { worstScore = composite }
            suggestions.append(DaySuggestion(
                dayOfWeek: dow,
                historicalCompletionRate: rate,
                coOccurrenceLift: lift,
                compositeScore: composite
            ))
        }

        let bestDays = suggestions.filter { $0.compositeScore >= max(0.5, bestScore - 0.08) }
            .sorted { $0.compositeScore > $1.compositeScore }
            .prefix(3)
            .map { $0.dayOfWeek }
        let worstDays = suggestions.filter { $0.compositeScore <= min(0.5, worstScore + 0.08) }
            .sorted { $0.compositeScore < $1.compositeScore }
            .prefix(2)
            .map { $0.dayOfWeek }

        let forecast = forecastWeek(habit: habit, today: today)
        return ScheduleOptimization(
            habitUUID: habit.uuid,
            currentFrequency: habit.frequency,
            suggestions: suggestions,
            bestDays: Array(bestDays),
            worstDays: Array(worstDays),
            sevenDayForecast: forecast
        )
    }

    /// Projects completion probability for the next 7 days using Loop's EMA score and empirical weekday rates.
    public static func forecastWeek(
        habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> [Double] {
        let baseRate = min(1.0, max(0.0, habit.scores[today].value))
        let windowStart = today.minus(59)
        let recent = habit.computedEntries.getByInterval(from: windowStart, to: today)
        var dowDone = [Int](repeating: 0, count: 7)
        var dowExp = [Int](repeating: 0, count: 7)
        for e in recent where e.value != Entry.skip {
            let idx = e.date.dayOfWeek.daysSinceSunday
            dowExp[idx] += 1
            if e.completed || e.value == Entry.yesManual { dowDone[idx] += 1 }
        }

        var forecasts: [Double] = []
        var rollingScore = baseRate
        let freqDouble = habit.frequency.toDouble
        for offset in 1...7 {
            let future = today.plus(offset)
            let idx = future.dayOfWeek.daysSinceSunday
            let empirical = dowExp[idx] >= 4 ? Double(dowDone[idx]) / Double(dowExp[idx]) : baseRate
            let predictedProb = min(1.0, max(0.0, empirical * 0.4 + baseRate * 0.6))
            forecasts.append(predictedProb)
            rollingScore = Score.compute(
                frequency: freqDouble,
                previousScore: rollingScore,
                checkmarkValue: predictedProb
            )
        }
        return forecasts
    }

    /// Computes a co-occurrence matrix between two habits: how often they are both completed on the same day.
    public static func coOccurrenceMatrix(
        habitA: Habit,
        habitB: Habit,
        windowDays: Int = 90,
        today: LocalDate = DateContext.getToday()
    ) -> (bothDone: Int, onlyA: Int, onlyB: Int, neither: Int, jaccard: Double) {
        let from = today.minus(max(1, windowDays) - 1)
        var both = 0, onlyA = 0, onlyB = 0, neither = 0
        var cursor = from
        while cursor <= today {
            let a = habitA.computedEntries.get(cursor)
            let b = habitB.computedEntries.get(cursor)
            let aDone = a.completed || a.value == Entry.yesManual
            let bDone = b.completed || b.value == Entry.yesManual
            switch (aDone, bDone) {
            case (true, true): both += 1
            case (true, false): onlyA += 1
            case (false, true): onlyB += 1
            case (false, false): neither += 1
            }
            cursor = cursor.plus(1)
        }
        let union = both + onlyA + onlyB
        let jaccard = union > 0 ? Double(both) / Double(union) : 0.0
        return (both, onlyA, onlyB, neither, jaccard)
    }
}

/// Generates companion habit pairing suggestions (e.g., pairing "Exercise" with "Drink Water")
/// and weekly consistency pacing benchmarks.
public struct HabitPairingAdvisor: Sendable {
    public struct PairSuggestion: Equatable, Sendable {
        public let habitUUID: String
        public let pairedHabitName: String
        public let category: String
        public let jaccardOverlap: Double
        public let message: String
    }

    public static func suggestPairings(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> [PairSuggestion] {
        let active = habitList.allHabits().filter { !$0.isArchived }
        guard active.count >= 2 else { return [] }

        var suggestions: [PairSuggestion] = []
        for i in 0..<active.count {
            let h = active[i]
            let hScore = h.scores[today].value
            if hScore >= 0.75 { continue }
            // Find strongest companion habit in the same category or already strong
            var bestCompanion: Habit?
            var bestJaccard = -1.0
            for j in 0..<active.count where i != j {
                let other = active[j]
                if other.scores[today].value < 0.55 && other.category != h.category { continue }
                let co = PredictiveScheduler.coOccurrenceMatrix(habitA: h, habitB: other, windowDays: 60, today: today)
                if co.jaccard > bestJaccard {
                    bestJaccard = co.jaccard
                    bestCompanion = other
                }
            }
            if let comp = bestCompanion {
                suggestions.append(PairSuggestion(
                    habitUUID: h.uuid,
                    pairedHabitName: comp.name,
                    category: h.category.isEmpty ? comp.category : h.category,
                    jaccardOverlap: max(0, bestJaccard),
                    message: "Pair \"\(h.name)\" with \"\(comp.name)\" to boost consistency."
                ))
            }
        }
        return suggestions.sorted { $0.jaccardOverlap > $1.jaccardOverlap }.prefix(3).map { $0 }
    }
}

/// Deterministic pacing calculator: tracks whether a habit is ahead of, on pace for, or behind
/// its weekly/monthly target as of today.
public struct PacingCalculator: Sendable {
    public enum PaceStatus: String, Equatable, Sendable {
        case ahead = "Ahead of pace"
        case onPace = "On pace"
        case behind = "Behind pace"
        case exceeded = "Target exceeded"
    }

    public struct PacingReport: Equatable, Sendable {
        public let habitUUID: String
        public let completedThisWeek: Int
        public let expectedByToday: Double
        public let weeklyTarget: Double
        public let completedThisMonth: Int
        public let monthlyTarget: Double
        public let weeklyStatus: PaceStatus
        public let monthlyStatus: PaceStatus
    }

    /// Computes pacing against weekly and monthly frequency targets based on `today`.
    public static func evaluate(
        habit: Habit,
        firstWeekday: DayOfWeek = .monday,
        today: LocalDate = DateContext.getToday()
    ) -> PacingReport {
        let weekStart = today.startOfWeek(firstWeekday: firstWeekday)
        let monthStart = today.startOfMonth()

        var weekCompleted = 0
        var cursor = weekStart
        while cursor <= today {
            let e = habit.computedEntries.get(cursor)
            if e.value == Entry.yesManual || (habit.isNumerical && e.completed) {
                weekCompleted += 1
            }
            cursor = cursor.plus(1)
        }

        var monthCompleted = 0
        cursor = monthStart
        while cursor <= today {
            let e = habit.computedEntries.get(cursor)
            if e.value == Entry.yesManual || (habit.isNumerical && e.completed) {
                monthCompleted += 1
            }
            cursor = cursor.plus(1)
        }

        let weeklyTarget = StrengthMetricsEngine.weeklyTargetRepetitions(frequency: habit.frequency)
        let monthlyTarget = StrengthMetricsEngine.monthlyTargetRepetitions(frequency: habit.frequency)
        let elapsedWeekFraction = Double(((today.dayOfWeek.daysSinceSunday - firstWeekday.daysSinceSunday + 7) % 7) + 1) / 7.0
        let elapsedMonthFraction = Double(today.day) / Double(today.monthLength)

        let weekExpected = weeklyTarget * elapsedWeekFraction
        let monthExpected = monthlyTarget * elapsedMonthFraction

        let weeklyStatus = classifyPace(actual: Double(weekCompleted), target: weeklyTarget, expected: weekExpected)
        let monthlyStatus = classifyPace(actual: Double(monthCompleted), target: monthlyTarget, expected: monthExpected)

        return PacingReport(
            habitUUID: habit.uuid,
            completedThisWeek: weekCompleted,
            expectedByToday: weekExpected,
            weeklyTarget: weeklyTarget,
            completedThisMonth: monthCompleted,
            monthlyTarget: monthlyTarget,
            weeklyStatus: weeklyStatus,
            monthlyStatus: monthlyStatus
        )
    }

    private static func classifyPace(actual: Double, target: Double, expected: Double) -> PaceStatus {
        if actual >= target && target > 0 { return .exceeded }
        if target <= 0 { return .onPace }
        let diff = actual - expected
        if diff > 0.35 { return .ahead }
        if diff < -0.35 { return .behind }
        return .onPace
    }
}

/// Manages streak-freeze / grace-day record keeping as pure metadata (stored in UserDefaults)
/// and computes archived habit snapshot info.
public struct HabitLifecycleMetadata: Codable, Equatable, Sendable {
    public let habitUUID: String
    public let createdAtDay: Int
    public var archivedAtDay: Int?
    public var lastReviewedDay: Int?

    public init(habitUUID: String, createdAtDay: Int, archivedAtDay: Int? = nil, lastReviewedDay: Int? = nil) {
        self.habitUUID = habitUUID
        self.createdAtDay = createdAtDay
        self.archivedAtDay = archivedAtDay
        self.lastReviewedDay = lastReviewedDay
    }

    public var isArchived: Bool {
        archivedAtDay != nil
    }
}

/// Generates lightweight synthetic stress datasets (e.g. 365 days x 20 habits) for testing
/// database throughput, chart clamping, and CSV round-trips deterministically.
public enum SyntheticDatasetGenerator {
    public static func populate(
        habitList: HabitList,
        modelFactory: ModelFactory,
        habitCount: Int = 10,
        days: Int = 180,
        seed: UInt64 = 2025,
        today: LocalDate = DateContext.getToday()
    ) -> [Habit] {
        var rng = SeededGaussianRNG(seed: seed)
        var created: [Habit] = []
        let colors = PaletteColor.count

        for i in 0..<habitCount {
            let h = modelFactory.buildHabit()
            let isNum = (i % 3 == 1)
            h.name = isNum ? "Numeric Habit \(i + 1)" : "Boolean Habit \(i + 1)"
            h.question = "Did you complete habit \(i + 1)?"
            h.color = PaletteColor((i * 3) % colors)
            h.category = i % 2 == 0 ? "Daily" : "Weekly"
            h.type = isNum ? .numerical : .yesNo
            h.frequency = (i % 2 == 0) ? .daily : Frequency(3, 7)
            if isNum {
                h.unit = "pts"
                h.targetType = (i % 2 == 0) ? .atLeast : .atMost
                h.targetValue = 5.0
            }
            habitList.add(h)

            let baseStrength = 0.55 + Double(i % 4) * 0.10
            for offset in 0..<days {
                let roll = rng.nextUniform()
                if roll < baseStrength {
                    if isNum {
                        let raw = Int((2.0 + rng.nextUniform() * 6.0) * 1000.0)
                        h.originalEntries.add(Entry(date: today.minus(offset), value: raw))
                    } else {
                        h.originalEntries.add(Entry(date: today.minus(offset), value: Entry.yesManual))
                    }
                } else if roll > 0.94 && i % 4 == 0 {
                    h.originalEntries.add(Entry(date: today.minus(offset), value: Entry.skip))
                } else if i % 5 == 0 {
                    h.originalEntries.add(Entry(date: today.minus(offset), value: Entry.no))
                }
            }
            h.recompute()
            created.append(h)
        }
        habitList.resort()
        return created
    }
}

/// Formats durations, counts, and relative intervals consistently across the iOS UI.
public enum LoopFormatters {
    public static func formatDurationDays(_ days: Int) -> String {
        if days <= 0 { return "0 days" }
        if days == 1 { return "1 day" }
        if days < 30 { return "\(days) days" }
        if days < 365 {
            let months = days / 30
            let rem = days % 30
            if rem == 0 { return months == 1 ? "1 month" : "\(months) months" }
            return "\(months)mo \(rem)d"
        }
        let years = days / 365
        let remDays = days % 365
        if remDays == 0 { return years == 1 ? "1 year" : "\(years) years" }
        return "\(years)y \(remDays / 30)mo"
    }

    public static func formatPercent(_ fraction: Double) -> String {
        let clamped = min(1.0, max(0.0, fraction))
        return "\(Int((clamped * 100.0).rounded()))%"
    }

    public static func formatSignedPercent(_ delta: Double) -> String {
        let pct = Int((delta * 100.0).rounded())
        if pct > 0 { return "+\(pct)%" }
        return "\(pct)%"
    }

    public static func formatFileSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1_048_576 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.2f MB", Double(bytes) / 1_048_576.0)
    }

    public static func formatTime12h(hour: Int, minute: Int) -> String {
        let h24 = ((hour % 24) + 24) % 24
        let m = min(59, max(0, minute))
        let suffix = h24 >= 12 ? "PM" : "AM"
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d %@", h12, m, suffix)
    }
}
