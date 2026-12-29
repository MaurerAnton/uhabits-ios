// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Multi-habit analytics & JSON backup/report engine.
public struct HabitReportEngine: Sendable {
    public struct HabitRankingRow: Equatable, Sendable {
        public let rank: Int
        public let habitName: String
        public let scoreToday: Double
        public let streakBest: Int
        public let totalCompletions: Int
        public let colorIndex: Int
    }

    public struct MilestoneBadge: Equatable, Sendable {
        public let days: Int
        public let title: String
        public let isUnlocked: Bool
        public let progress: Double
    }

    public struct HabitMilestones: Equatable, Sendable {
        public let habitName: String
        public let bestStreak: Int
        public let badges: [MilestoneBadge]

        public var unlockedCount: Int {
            badges.filter { $0.isUnlocked }.count
        }
    }

    public struct TrendAnalysis: Equatable, Sendable {
        public let habitName: String
        public let slope30d: Double
        public let slope7d: Double
        public let projected30dScore: Double
        public let directionLabel: String
    }

    public static let badgeThresholds: [(Int, String)] = [
        (7, "Week Warrior"),
        (14, "Two-Week Titan"),
        (30, "Monthly Master"),
        (90, "Quarter Champion"),
        (180, "Half-Year Hero"),
        (365, "Year Legend")
    ]

    /// Ranks all habits by current score descending, with tie-breaking by best streak then name.
    public static func rankHabits(
        _ habits: [Habit],
        today: LocalDate = DateContext.getToday()
    ) -> [HabitRankingRow] {
        let sorted = habits.sorted { a, b in
            let sa = a.scores[today].value
            let sb = b.scores[today].value
            if abs(sa - sb) > 1e-6 { return sa > sb }
            let ba = a.streaks.getBest(1).first?.length ?? 0
            let bb = b.streaks.getBest(1).first?.length ?? 0
            if ba != bb { return ba > bb }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return sorted.enumerated().map { idx, h in
            HabitRankingRow(
                rank: idx + 1,
                habitName: h.name,
                scoreToday: h.scores[today].value,
                streakBest: h.streaks.getBest(1).first?.length ?? 0,
                totalCompletions: h.totalManualCompletions(),
                colorIndex: h.color.paletteIndex
            )
        }
    }

    /// Computes milestone badges for a habit based on its longest streak.
    public static func milestones(for habit: Habit) -> HabitMilestones {
        let best = habit.streaks.getBest(1).first?.length ?? 0
        let badges = badgeThresholds.map { threshold, title in
            MilestoneBadge(
                days: threshold,
                title: title,
                isUnlocked: best >= threshold,
                progress: min(1.0, Double(best) / Double(threshold))
            )
        }
        return HabitMilestones(habitName: habit.name, bestStreak: best, badges: badges)
    }

    /// Computes 7-day and 30-day score trends plus 30-day EMA score projection.
    public static func analyzeTrend(
        for habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> TrendAnalysis {
        let slope30 = HabitQueryEngine.scoreTrendSlope(habit: habit, days: 30, today: today)
        let slope7 = HabitQueryEngine.scoreTrendSlope(habit: habit, days: 7, today: today)
        let projected = HabitQueryEngine.projectedScore(habit: habit, daysAhead: 30, today: today)
        let direction: String
        if slope30 > 0.0015 {
            direction = "Improving"
        } else if slope30 < -0.0015 {
            direction = "Declining"
        } else {
            direction = "Steady"
        }
        return TrendAnalysis(
            habitName: habit.name,
            slope30d: slope30,
            slope7d: slope7,
            projected30dScore: projected,
            directionLabel: direction
        )
    }

    /// Generates a plain-text Markdown digest report across all habits.
    public static func generateTextReport(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> String {
        let habits = habitList.allHabits()
        let summary = GlobalDashboardSummary.compute(habitList: habitList, today: today)
        let rankings = rankHabits(habits, today: today)

        var lines: [String] = []
        lines.append("# Loop Habit Tracker Report — \(today.toCSVString())")
        lines.append("")
        lines.append("## Summary")
        lines.append("- Active habits: \(summary.activeHabitCount)")
        lines.append("- Archived habits: \(summary.archivedHabitCount)")
        lines.append("- Completed today: \(summary.completedTodayCount)/\(summary.activeHabitCount)")
        lines.append(String(format: "- Average score: %.1f%%", summary.averageScore * 100.0))
        lines.append("- Longest streak: \(summary.longestActiveStreak) days")
        lines.append("")
        lines.append("## Habit Details")
        for row in rankings {
            if let h = habits.first(where: { $0.name == row.habitName }) {
                let stats = HabitStatistics.compute(for: h, firstWeekday: DateContext.getFirstWeekday(), today: today)
                let trend = analyzeTrend(for: h, today: today)
                lines.append(String(
                    format: "%d. **%@** — Score %.1f%%, Best streak %dd, Total checked %d, Expected %d, Completed %d, Trend: %@",
                    row.rank,
                    row.habitName,
                    row.scoreToday * 100.0,
                    row.streakBest,
                    row.totalCompletions,
                    stats.totalExpectedDays,
                    stats.totalCompletedDays,
                    trend.directionLabel
                ))
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// Full JSON archive codec for lossless transfer of habits, entries, and preferences.
public struct JSONArchiveCodec: Sendable {
    public struct HabitPayload: Codable, Equatable, Sendable {
        public let uuid: String
        public let name: String
        public let question: String
        public let description: String
        public let category: String
        public let colorIndex: Int
        public let frequencyNumerator: Int
        public let frequencyDenominator: Int
        public let type: Int
        public let unit: String
        public let targetType: Int
        public let targetValue: Double
        public let isArchived: Bool
        public let position: Int
        public let reminderHour: Int?
        public let reminderMin: Int?
        public let reminderDays: Int
        public let entries: [EntryRecord]
    }

    public struct EntryRecord: Codable, Equatable, Sendable {
        public let daysSince2000: Int
        public let value: Int
        public let notes: String

        public init(daysSince2000: Int, value: Int, notes: String) {
            self.daysSince2000 = daysSince2000
            self.value = value
            self.notes = notes
        }
    }

    public struct ArchivePayload: Codable, Equatable, Sendable {
        public let schemaVersion: Int
        public let exportedOnDaysSince2000: Int
        public let habits: [HabitPayload]

        public init(schemaVersion: Int = 1, exportedOnDaysSince2000: Int, habits: [HabitPayload]) {
            self.schemaVersion = schemaVersion
            self.exportedOnDaysSince2000 = exportedOnDaysSince2000
            self.habits = habits
        }
    }

    public static func encode(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) throws -> Data {
        let habits = habitList.allHabits()
        let payloads = habits.map { h -> HabitPayload in
            let entries = h.originalEntries.getKnown().map { e in
                EntryRecord(daysSince2000: e.date.daysSince2000, value: e.value, notes: e.notes)
            }
            return HabitPayload(
                uuid: h.uuid,
                name: h.name,
                question: h.question,
                description: h.description,
                category: h.category,
                colorIndex: h.color.paletteIndex,
                frequencyNumerator: h.frequency.numerator,
                frequencyDenominator: h.frequency.denominator,
                type: h.type.rawValue,
                unit: h.unit,
                targetType: h.targetType.rawValue,
                targetValue: h.targetValue,
                isArchived: h.isArchived,
                position: h.position,
                reminderHour: h.reminder?.hour,
                reminderMin: h.reminder?.minute,
                reminderDays: h.reminder?.days.toInteger() ?? 0,
                entries: entries
            )
        }
        let archive = ArchivePayload(exportedOnDaysSince2000: today.daysSince2000, habits: payloads)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    public static func decode(_ data: Data) throws -> ArchivePayload {
        try JSONDecoder().decode(ArchivePayload.self, from: data)
    }

    @discardableResult
    public static func importArchive(
        _ payload: ArchivePayload,
        into habitList: HabitList,
        modelFactory: ModelFactory
    ) -> Int {
        var count = 0
        for item in payload.habits {
            let habit: Habit
            if let existing = habitList.getByUUID(item.uuid) {
                habit = existing
            } else {
                let h = modelFactory.buildHabit()
                h.uuid = item.uuid
                habitList.add(h)
                habit = h
                count += 1
            }
            habit.name = item.name
            habit.question = item.question
            habit.description = item.description
            habit.category = item.category
            habit.color = PaletteColor(item.colorIndex)
            habit.frequency = Frequency(item.frequencyNumerator, item.frequencyDenominator)
            habit.type = HabitType.fromInt(item.type)
            habit.unit = item.unit
            habit.targetType = NumericalHabitType.fromInt(item.targetType)
            habit.targetValue = item.targetValue
            habit.isArchived = item.isArchived
            habit.position = item.position
            if let hh = item.reminderHour, let mm = item.reminderMin {
                habit.reminder = Reminder(hour: hh, minute: mm, days: WeekdayList(packedList: item.reminderDays))
            }
            for rec in item.entries {
                habit.originalEntries.add(Entry(
                    date: LocalDate(daysSince2000: rec.daysSince2000),
                    value: rec.value,
                    notes: rec.notes
                ))
            }
            habit.recompute()
            habitList.update(habit)
        }
        habitList.resort()
        return count
    }
}

/// Port of `org.isoron.uhabits.core.tasks` batch operations: combined CSV + JSON + DB backup pipeline.
public struct BatchExportBundle: Sendable {
    public struct ExportSummary: Equatable, Sendable {
        public let csvZipBytes: Int
        public let jsonBytes: Int
        public let textReportChars: Int
        public let habitCount: Int
    }

    public static func exportAll(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) throws -> (csvZip: Data, json: Data, report: String, summary: ExportSummary) {
        let habits = habitList.allHabits()
        let csvZip = HabitsCSVExporter(allHabits: habitList, selectedHabits: habits).writeArchive()
        let json = try JSONArchiveCodec.encode(habitList: habitList, today: today)
        let report = HabitReportEngine.generateTextReport(habitList: habitList, today: today)
        let summary = ExportSummary(
            csvZipBytes: csvZip.count,
            jsonBytes: json.count,
            textReportChars: report.count,
            habitCount: habits.count
        )
        return (csvZip, json, report, summary)
    }
}
