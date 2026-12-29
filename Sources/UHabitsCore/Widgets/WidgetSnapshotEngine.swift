// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.uhabits.core.preferences.WidgetPreferences`.
public final class WidgetPreferences {
    private let storage: PreferencesStorage

    public init(storage: PreferencesStorage) {
        self.storage = storage
    }

    public var theme: Int {
        get { storage.getInt("pref_widget_theme", defValue: 0) }
        set { storage.putInt("pref_widget_theme", value: newValue) }
    }

    public var opacity: Int {
        get { min(255, max(0, storage.getInt("pref_widget_opacity", defValue: 255))) }
        set { storage.putInt("pref_widget_opacity", value: min(255, max(0, newValue))) }
    }

    public var habitsSelected: [String] {
        get {
            let joined = storage.getString("pref_widget_habits_selected", defValue: "")
            if joined.isEmpty { return [] }
            return joined.split(separator: ",").map(String.init)
        }
        set {
            storage.putString("pref_widget_habits_selected", value: newValue.joined(separator: ","))
        }
    }

    public var scoreHabitId: Int64? {
        get {
            let v = storage.getLong("pref_widget_score_habit", defValue: -1)
            return v < 0 ? nil : v
        }
        set {
            storage.putLong("pref_widget_score_habit", value: newValue ?? -1)
        }
    }

    public var historyHabitId: Int64? {
        get {
            let v = storage.getLong("pref_widget_history_habit", defValue: -1)
            return v < 0 ? nil : v
        }
        set {
            storage.putLong("pref_widget_history_habit", value: newValue ?? -1)
        }
    }

    public var targetHabitId: Int64? {
        get {
            let v = storage.getLong("pref_widget_target_habit", defValue: -1)
            return v < 0 ? nil : v
        }
        set {
            storage.putLong("pref_widget_target_habit", value: newValue ?? -1)
        }
    }

    public var historyColumnCount: Int {
        get { min(50, max(7, storage.getInt("pref_widget_history_columns", defValue: 14))) }
        set { storage.putInt("pref_widget_history_columns", value: min(50, max(7, newValue))) }
    }

    public var historyShowLabels: Bool {
        get { storage.getBoolean("pref_widget_history_labels", defValue: true) }
        set { storage.putBoolean("pref_widget_history_labels", value: newValue) }
    }

    public var historyShowNotes: Bool {
        get { storage.getBoolean("pref_widget_history_notes", defValue: true) }
        set { storage.putBoolean("pref_widget_history_notes", value: newValue) }
    }

    public var targetTimeframe: Int {
        get { min(4, max(0, storage.getInt("pref_widget_target_timeframe", defValue: 0))) }
        set { storage.putInt("pref_widget_target_timeframe", value: min(4, max(0, newValue))) }
    }
}

/// Serializable widget snapshot model for iOS WidgetKit / lock screen representations.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct HabitWidgetItem: Codable, Equatable, Sendable {
        public let uuid: String
        public let name: String
        public let colorIndex: Int
        public let scorePercent: Int
        public let isCompletedToday: Bool
        public let todayValue: Int
        public let isNumerical: Bool
        public let unit: String
        public let recentCheckmarks: [Int]
    }

    public struct ScoreWidgetData: Codable, Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let colorIndex: Int
        public let scorePercent: Int
        public let bestStreak: Int
        public let monthDiffPercent: Int
    }

    public struct HistoryWidgetData: Codable, Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let colorIndex: Int
        public let columnCount: Int
        public let series: [Int]
        public let hasNotes: [Bool]
    }

    public struct TargetWidgetData: Codable, Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let colorIndex: Int
        public let unit: String
        public let actualValue: Double
        public let targetValue: Double
        public let timeframeTitle: String
    }

    public let generatedOnDay: Int
    public let themeToken: String
    public let opacity: Int
    public let habitsWidget: [HabitWidgetItem]
    public let scoreWidget: ScoreWidgetData?
    public let historyWidget: HistoryWidgetData?
    public let targetWidget: TargetWidgetData?

    public func toJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func fromJSONData(_ data: Data) throws -> WidgetSnapshot {
        try JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

/// Builds deterministic `WidgetSnapshot` payloads for all Loop widget families:
/// Habits list widget, Score ring widget, History strip widget, and Target progress widget.
public struct WidgetSnapshotEngine: Sendable {
    public static func buildSnapshots(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        today: LocalDate = DateContext.getToday()
    ) -> WidgetSnapshot {
        let allHabits = habitList.allHabits()
        let selectedUUIDs = Set(widgetPrefs.habitsSelected)

        let habitsForWidget: [Habit]
        if selectedUUIDs.isEmpty {
            habitsForWidget = allHabits.filter { !$0.isArchived }
        } else {
            habitsForWidget = allHabits.filter { selectedUUIDs.contains($0.uuid) }
        }

        let habitItems = habitsForWidget.map { h -> WidgetSnapshot.HabitWidgetItem in
            let entry = h.computedEntries.get(today)
            let recent = WidgetBehavior.recentCheckmarks(habit: h, count: 7, today: today)
            let pct = Int((min(1.0, max(0.0, h.scores[today].value)) * 100.0).rounded())
            return WidgetSnapshot.HabitWidgetItem(
                uuid: h.uuid,
                name: h.name,
                colorIndex: h.color.paletteIndex,
                scorePercent: pct,
                isCompletedToday: entry.completed,
                todayValue: entry.value,
                isNumerical: h.isNumerical,
                unit: h.unit,
                recentCheckmarks: recent
            )
        }

        // Score widget data
        let scoreHabit: Habit? = widgetPrefs.scoreHabitId.flatMap { habitList.getById($0) }
            ?? habitItems.first.flatMap { item in allHabits.first { $0.uuid == item.uuid } }
        let scoreData: WidgetSnapshot.ScoreWidgetData? = scoreHabit.map { h in
            let todayScore = h.scores[today].value
            let prevScore = h.scores[today.minus(30)].value
            return WidgetSnapshot.ScoreWidgetData(
                habitUUID: h.uuid,
                habitName: h.name,
                colorIndex: h.color.paletteIndex,
                scorePercent: Int((min(1.0, max(0.0, todayScore)) * 100.0).rounded()),
                bestStreak: h.streaks.getBest(1).first?.length ?? 0,
                monthDiffPercent: Int(((todayScore - prevScore) * 100.0).rounded())
            )
        }

        // History widget data
        let histHabit: Habit? = widgetPrefs.historyHabitId.flatMap { habitList.getById($0) } ?? scoreHabit
        let cols = widgetPrefs.historyColumnCount
        let historyData: WidgetSnapshot.HistoryWidgetData? = histHabit.map { h in
            let entries = h.computedEntries.getByInterval(from: today.minus(cols - 1), to: today)
            return WidgetSnapshot.HistoryWidgetData(
                habitUUID: h.uuid,
                habitName: h.name,
                colorIndex: h.color.paletteIndex,
                columnCount: entries.count,
                series: entries.map { $0.value },
                hasNotes: entries.map { !$0.notes.isEmpty }
            )
        }

        // Target widget data
        let tfIdx = min(4, max(0, widgetPrefs.targetTimeframe))
        let targetHabit: Habit? = (widgetPrefs.targetHabitId.flatMap { habitList.getById($0) }
            ?? allHabits.first(where: { $0.isNumerical }))
            ?? scoreHabit
        let targetData: WidgetSnapshot.TargetWidgetData? = targetHabit.map { h in
            let tState = TargetCardState.buildState(habit: h, firstWeekday: 7, today: today)
            let actual = tfIdx < tState.values.count ? tState.values[tfIdx] : 0.0
            let target = tfIdx < tState.targets.count ? tState.targets[tfIdx] : 0.0
            let title = TargetChartLayout.Timeframe(rawValue: tfIdx)?.title ?? "Day"
            return WidgetSnapshot.TargetWidgetData(
                habitUUID: h.uuid,
                habitName: h.name,
                colorIndex: h.color.paletteIndex,
                unit: h.unit,
                actualValue: actual,
                targetValue: target,
                timeframeTitle: title
            )
        }

        let themeName: String
        switch widgetPrefs.theme {
        case 1: themeName = "light"
        case 2: themeName = "dark"
        case 3: themeName = "pureBlack"
        default: themeName = "system"
        }

        return WidgetSnapshot(
            generatedOnDay: today.daysSince2000,
            themeToken: themeName,
            opacity: widgetPrefs.opacity,
            habitsWidget: habitItems,
            scoreWidget: scoreData,
            historyWidget: historyData,
            targetWidget: targetData
        )
    }
}
