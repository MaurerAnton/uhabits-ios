// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Rich query engine supporting Loop-style habit filtering, sorting, grouping,
/// date range analytics, score trend forecasting, and heatmap matrices.
public struct HabitQueryEngine: Sendable {
    public struct FilterCriteria: Equatable, Sendable {
        public var searchText: String
        public var showArchived: Bool
        public var showCompleted: Bool
        public var showWithReminderOnly: Bool
        public var filterCategory: String?
        public var filterColorIndex: Int?
        public var filterType: HabitType?
        public var minScore: Double?
        public var maxScore: Double?

        public init(
            searchText: String = "",
            showArchived: Bool = false,
            showCompleted: Bool = true,
            showWithReminderOnly: Bool = false,
            filterCategory: String? = nil,
            filterColorIndex: Int? = nil,
            filterType: HabitType? = nil,
            minScore: Double? = nil,
            maxScore: Double? = nil
        ) {
            self.searchText = searchText
            self.showArchived = showArchived
            self.showCompleted = showCompleted
            self.showWithReminderOnly = showWithReminderOnly
            self.filterCategory = filterCategory
            self.filterColorIndex = filterColorIndex
            self.filterType = filterType
            self.minScore = minScore
            self.maxScore = maxScore
        }
    }

    public static func filter(
        habits: [Habit],
        criteria: FilterCriteria,
        today: LocalDate = DateContext.getToday()
    ) -> [Habit] {
        let query = criteria.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return habits.filter { habit in
            if !criteria.showArchived && habit.isArchived { return false }
            if !criteria.showCompleted && habit.isCompletedOn(today) { return false }
            if criteria.showWithReminderOnly && !habit.hasReminder() { return false }
            if let cat = criteria.filterCategory {
                let trimmed = cat.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed != habit.category.trimmingCharacters(in: .whitespacesAndNewlines) {
                    return false
                }
            }
            if let color = criteria.filterColorIndex, habit.color.paletteIndex != color {
                return false
            }
            if let type = criteria.filterType, habit.type != type {
                return false
            }
            let score = habit.scores[today].value
            if let minS = criteria.minScore, score < minS { return false }
            if let maxS = criteria.maxScore, score > maxS { return false }
            if !query.isEmpty {
                let match = habit.name.localizedCaseInsensitiveContains(query)
                    || habit.question.localizedCaseInsensitiveContains(query)
                    || habit.description.localizedCaseInsensitiveContains(query)
                    || habit.category.localizedCaseInsensitiveContains(query)
                    || habit.unit.localizedCaseInsensitiveContains(query)
                if !match { return false }
            }
            return true
        }
    }

    /// Ranks habits by relevance to a search query (exact name match highest, prefix next, substring next).
    public static func rankedSearch(_ habits: [Habit], query: String) -> [Habit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return habits }
        struct Scored {
            let habit: Habit
            let score: Int
        }
        var scored: [Scored] = []
        for h in habits {
            let name = h.name.lowercased()
            let question = h.question.lowercased()
            let desc = h.description.lowercased()
            let cat = h.category.lowercased()
            var s = 0
            if name == q { s += 100 }
            else if name.hasPrefix(q) { s += 60 }
            else if name.contains(q) { s += 40 }
            if question.contains(q) { s += 20 }
            if desc.contains(q) { s += 10 }
            if cat.contains(q) { s += 15 }
            if s > 0 {
                scored.append(Scored(habit: h, score: s))
            }
        }
        return scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.habit.name.localizedCaseInsensitiveCompare(b.habit.name) == .orderedAscending
        }.map { $0.habit }
    }

    /// Computes linear trend slope of a habit's scores over the last `days` days.
    /// Positive slope indicates improving consistency; negative indicates decline.
    public static func scoreTrendSlope(
        habit: Habit,
        days: Int = 30,
        today: LocalDate = DateContext.getToday()
    ) -> Double {
        let from = today.minus(max(1, days) - 1)
        let scores = habit.scores.getByInterval(from: from, to: today).reversed().map { $0.value }
        let n = scores.count
        guard n >= 2 else { return 0.0 }
        let xMean = Double(n - 1) / 2.0
        let yMean = scores.reduce(0.0, +) / Double(n)
        var num = 0.0
        var den = 0.0
        for (i, y) in scores.enumerated() {
            let dx = Double(i) - xMean
            num += dx * (y - yMean)
            den += dx * dx
        }
        return den > 0 ? num / den : 0.0
    }

    /// Projects a habit's score `daysAhead` days into the future assuming the recent average checkmark rate continues.
    public static func projectedScore(
        habit: Habit,
        daysAhead: Int = 14,
        referenceRate: Double? = nil,
        today: LocalDate = DateContext.getToday()
    ) -> Double {
        let freq = habit.frequency.toDouble
        var score = habit.scores[today].value
        let rate = referenceRate ?? min(1.0, max(0.0, score))
        for _ in 0..<max(0, daysAhead) {
            score = Score.compute(frequency: freq, previousScore: score, checkmarkValue: rate)
        }
        return score
    }

    /// Builds a month-by-day completion matrix for a habit's calendar grid.
    public static func monthMatrix(
        habit: Habit,
        year: Int,
        month: Int,
        firstWeekday: DayOfWeek = .monday
    ) -> [[Entry?]] {
        let firstDay = LocalDate(year: year, month: month, day: 1)
        let monthLen = firstDay.monthLength
        let leadingBlank = (firstDay.dayOfWeek.daysSinceSunday - firstWeekday.daysSinceSunday + 7) % 7
        let totalCells = leadingBlank + monthLen
        let rowCount = (totalCells + 6) / 7
        var grid: [[Entry?]] = []
        var cellIdx = 0
        for _ in 0..<rowCount {
            var row: [Entry?] = []
            for _ in 0..<7 {
                if cellIdx < leadingBlank || cellIdx >= totalCells {
                    row.append(nil)
                } else {
                    let day = cellIdx - leadingBlank + 1
                    let date = LocalDate(year: year, month: month, day: day)
                    row.append(habit.computedEntries.get(date))
                }
                cellIdx += 1
            }
            grid.append(row)
        }
        return grid
    }

    /// Computes monthly completion summary for all 12 months of `year`.
    public static func yearMonthlySummaries(habit: Habit, year: Int) -> [HabitStatistics.PeriodStat] {
        let fmt = LocalDateFormatter()
        return (1...12).map { month in
            let start = LocalDate(year: year, month: month, day: 1)
            let len = start.monthLength
            let end = LocalDate(year: year, month: month, day: len)
            let entries = habit.computedEntries.getByInterval(from: start, to: end)
            let completed = entries.filter { $0.completed }.count
            var totalVal = 0.0
            var scoreSum = 0.0
            for e in entries {
                if habit.isNumerical {
                    if e.value != Entry.skip && e.value > 0 {
                        totalVal += Double(e.value) / 1000.0
                    }
                } else if e.value == Entry.yesManual {
                    totalVal += 1.0
                }
                scoreSum += habit.scores[e.date].value
            }
            return HabitStatistics.PeriodStat(
                label: fmt.shortMonthName(start),
                startDate: start,
                completedDays: completed,
                totalDays: len,
                totalValue: totalVal,
                averageScore: len > 0 ? scoreSum / Double(len) : 0.0
            )
        }
    }
}

/// Computes calendar heatmap intensity levels (0..4) for yearly activity grids.
public enum CalendarHeatmapCalculator {
    public struct DayCell: Equatable, Sendable {
        public let date: LocalDate
        public let value: Int
        public let intensityLevel: Int // 0..4
        public let isCompleted: Bool
        public let isSkipped: Bool
        public let hasNotes: Bool
    }

    public static func buildYearGrid(
        habit: Habit,
        year: Int,
        firstWeekday: DayOfWeek = .monday
    ) -> [DayCell] {
        var cells: [DayCell] = []
        var cursor = LocalDate(year: year, month: 1, day: 1)
        let end = LocalDate(year: year, month: 12, day: 31)
        let rawSamples = habit.originalEntries.getKnown()
            .filter { $0.date.year == year && $0.date >= cursor && $0.date <= end }
            .map { max(0, $0.value) }
        let maxRaw = max(1, rawSamples.max() ?? 1)

        while cursor <= end {
            let entry = habit.computedEntries.get(cursor)
            let level: Int
            if entry.value == Entry.skip {
                level = 0
            } else if habit.isNumerical {
                if entry.value <= 0 {
                    level = 0
                } else {
                    let ratio = Double(max(0, entry.value)) / Double(maxRaw)
                    if ratio <= 0.25 { level = 1 }
                    else if ratio <= 0.50 { level = 2 }
                    else if ratio <= 0.75 { level = 3 }
                    else { level = 4 }
                }
            } else {
                switch entry.value {
                case Entry.yesManual: level = 4
                case Entry.yesAuto: level = 2
                default: level = 0
                }
            }
            cells.append(DayCell(
                date: cursor,
                value: entry.value,
                intensityLevel: level,
                isCompleted: entry.completed,
                isSkipped: entry.value == Entry.skip,
                hasNotes: !entry.notes.isEmpty
            ))
            cursor = cursor.plus(1)
        }
        _ = firstWeekday
        return cells
    }
}

/// Consistent accessibility labels and VoiceOver descriptions for habit controls.
public enum HabitAccessibility {
    public static func scoreDescription(habit: Habit, today: LocalDate = DateContext.getToday()) -> String {
        let pct = Int((min(1.0, max(0.0, habit.scores[today].value)) * 100.0).rounded())
        return "\(habit.name), score \(pct) percent"
    }

    public static func checkmarkDescription(date: LocalDate, value: Int, isNumerical: Bool, unit: String = "") -> String {
        let dateStr = date.toCSVString()
        let status: String
        if isNumerical {
            if value == Entry.skip {
                status = "skipped"
            } else if value > 0 {
                status = QuantityFormatter.format(rawValue: value, unit: unit)
            } else if value == Entry.unknown {
                status = "no value recorded"
            } else {
                status = "zero"
            }
        } else {
            switch value {
            case Entry.yesManual: status = "completed"
            case Entry.yesAuto: status = "automatic completion"
            case Entry.skip: status = "skipped"
            case Entry.unknown: status = "unknown"
            default: status = "not completed"
            }
        }
        return "\(dateStr), \(status)"
    }

    public static func frequencyDescription(_ frequency: Frequency) -> String {
        frequency.formattedDescription()
    }

    public static func reminderDescription(_ reminder: Reminder?) -> String {
        guard let rem = reminder else { return "No reminder" }
        let days = WeekdayPickerLogic.formattedSummary(rem.days.toInteger())
        return "Reminder at \(rem.formattedTime) on \(days)"
    }
}
