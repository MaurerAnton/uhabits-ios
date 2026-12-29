// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Complete widget provider models matching Loop Habit Tracker Android widget families:
/// - `ListWidgetProvider` (configurable multi-habit list + 7-day checkmark strip)
/// - `ScoreWidgetProvider` (circular score ring + habit name + streak)
/// - `HistoryWidgetProvider` (configurable 7..50 day color-coded history grid)
/// - `TargetWidgetProvider` (numerical progress bar + actual/target figures)
public enum LoopWidgetSize: Equatable, Sendable {
    case small
    case medium
    case large

    public var columnCount: Int {
        switch self {
        case .small: return 5
        case .medium: return 7
        case .large: return 10
        }
    }

    public var rowCount: Int {
        switch self {
        case .small: return 2
        case .medium: return 4
        case .large: return 6
        }
    }

    public var checkmarkSize: Double {
        switch self {
        case .small: return 24.0
        case .medium: return 32.0
        case .large: return 40.0
        }
    }
}

/// Model for `ListWidgetProvider`.
public struct ListWidgetModel: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let habitUUID: String
        public let habitId: Int64
        public let name: String
        public let colorIndex: Int
        public let scorePercent: Int
        public let isNumerical: Bool
        public let unit: String
        public let checkmarks: [Int]
        public let todayValue: Int
    }

    public let rows: [Row]
    public let checkmarkCount: Int
    public let reversedOrder: Bool
    public let skipEnabled: Bool
    public let questionMarksEnabled: Bool
    public let size: LoopWidgetSize

    public static func build(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        preferences: Preferences,
        today: LocalDate = DateContext.getToday()
    ) -> ListWidgetModel {
        let all = habitList.allHabits()
        let selectedUUIDs = Set(widgetPrefs.habitsSelected)
        let filtered: [Habit]
        if selectedUUIDs.isEmpty {
            filtered = all.filter { !$0.isArchived }
        } else {
            filtered = all.filter { selectedUUIDs.contains($0.uuid) }
        }

        let cols = widgetPrefs.historyColumnCount
        let rows: [Row] = filtered.map { h in
            let checks = (0..<cols).map { offset -> Int in
                let entry = h.computedEntries.get(today.minus(offset))
                if entry.value == Entry.skip && !preferences.isSkipEnabled {
                    return Entry.no
                }
                if entry.value == Entry.unknown && !preferences.areQuestionMarksEnabled {
                    return Entry.no
                }
                return entry.value
            }
            let todayEntry = h.computedEntries.get(today)
            let pct = Int((min(1.0, max(0.0, h.scores[today].value)) * 100.0).rounded())
            return Row(
                habitUUID: h.uuid,
                habitId: h.id ?? 0,
                name: h.name,
                colorIndex: h.color.paletteIndex,
                scorePercent: pct,
                isNumerical: h.isNumerical,
                unit: h.unit,
                checkmarks: checks,
                todayValue: todayEntry.value
            )
        }

        return ListWidgetModel(
            rows: rows,
            checkmarkCount: cols,
            reversedOrder: preferences.isCheckmarkSequenceReversed,
            skipEnabled: preferences.isSkipEnabled,
            questionMarksEnabled: preferences.areQuestionMarksEnabled,
            size: .medium
        )
    }

    public var totalHabits: Int { rows.count }

    public var completedTodayCount: Int {
        rows.filter { $0.todayValue != Entry.no && $0.todayValue != Entry.unknown }.count
    }
}

/// Model for `ScoreWidgetProvider`.
public struct ScoreWidgetModel: Equatable, Sendable {
    public let habitId: Int64
    public let habitUUID: String
    public let habitName: String
    public let colorIndex: Int
    public let scoreToday: Double
    public let scorePercent: Int
    public let bestStreak: Int
    public let currentStreak: Int
    public let monthDiff: Double
    public let hasHabit: Bool

    public static func empty() -> ScoreWidgetModel {
        ScoreWidgetModel(
            habitId: 0,
            habitUUID: "",
            habitName: "No habit",
            colorIndex: 8,
            scoreToday: 0.0,
            scorePercent: 0,
            bestStreak: 0,
            currentStreak: 0,
            monthDiff: 0.0,
            hasHabit: false
        )
    }

    public static func build(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        today: LocalDate = DateContext.getToday()
    ) -> ScoreWidgetModel {
        if let id = widgetPrefs.scoreHabitId, let habit = habitList.getById(id) {
            return fromHabit(habit, today: today)
        }
        if let first = habitList.allHabits().first(where: { !$0.isArchived }) {
            return fromHabit(first, today: today)
        }
        return .empty()
    }

    public static func fromHabit(_ habit: Habit, today: LocalDate = DateContext.getToday()) -> ScoreWidgetModel {
        let scoreToday = habit.scores[today].value
        let scoreMonth = habit.scores[today.minus(30)].value
        let curr = HabitInsightsEngine.currentStreakLength(habit: habit, today: today)
        let best = habit.streaks.getBest(1).first?.length ?? 0
        return ScoreWidgetModel(
            habitId: habit.id ?? 0,
            habitUUID: habit.uuid,
            habitName: habit.name,
            colorIndex: habit.color.paletteIndex,
            scoreToday: scoreToday,
            scorePercent: Int((min(1.0, max(0.0, scoreToday)) * 100.0).rounded()),
            bestStreak: best,
            currentStreak: curr,
            monthDiff: scoreToday - scoreMonth,
            hasHabit: true
        )
    }
}

/// Model for `HistoryWidgetProvider`.
public struct HistoryWidgetModel: Equatable, Sendable {
    public let habitId: Int64
    public let habitUUID: String
    public let habitName: String
    public let colorIndex: Int
    public let showLabels: Bool
    public let showNotes: Bool
    public let series: [HistorySquare]
    public let notesIndicators: [Bool]
    public let today: LocalDate
    public let firstWeekday: DayOfWeek
    public let hasHabit: Bool

    public static func build(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        preferences: Preferences,
        today: LocalDate = DateContext.getToday()
    ) -> HistoryWidgetModel {
        let habit: Habit?
        if let id = widgetPrefs.historyHabitId {
            habit = habitList.getById(id)
        } else {
            habit = habitList.allHabits().first(where: { !$0.isArchived })
        }
        guard let h = habit else {
            return HistoryWidgetModel(
                habitId: 0,
                habitUUID: "",
                habitName: "No habit",
                colorIndex: 8,
                showLabels: widgetPrefs.historyShowLabels,
                showNotes: widgetPrefs.historyShowNotes,
                series: [],
                notesIndicators: [],
                today: today,
                firstWeekday: preferences.firstWeekday,
                hasHabit: false
            )
        }
        let cols = widgetPrefs.historyColumnCount
        let oldest = today.minus(max(1, cols) - 1)
        let entries = h.computedEntries.getByInterval(from: oldest, to: today)
        let series: [HistorySquare] = entries.map { entry in
            if h.isNumerical {
                if entry.value == Entry.skip { return .hatched }
                if entry.completed && entry.value > 0 { return .on }
                if entry.completed { return .dimmed }
                if entry.value > 0 { return .grey }
                return .off
            } else {
                switch entry.value {
                case Entry.yesManual: return .on
                case Entry.yesAuto: return .dimmed
                case Entry.skip: return .hatched
                default: return .off
                }
            }
        }
        let notes = widgetPrefs.historyShowNotes ? entries.map { !$0.notes.isEmpty } : []
        return HistoryWidgetModel(
            habitId: h.id ?? 0,
            habitUUID: h.uuid,
            habitName: h.name,
            colorIndex: h.color.paletteIndex,
            showLabels: widgetPrefs.historyShowLabels,
            showNotes: widgetPrefs.historyShowNotes,
            series: series,
            notesIndicators: notes,
            today: today,
            firstWeekday: preferences.firstWeekday,
            hasHabit: true
        )
    }
}

/// Model for `TargetWidgetProvider`.
public struct TargetWidgetModel: Equatable, Sendable {
    public let habitId: Int64
    public let habitUUID: String
    public let habitName: String
    public let colorIndex: Int
    public let unit: String
    public let timeframe: TargetChartLayout.Timeframe
    public let actualValue: Double
    public let targetValue: Double
    public let hasHabit: Bool

    public var progressRatio: Double {
        guard targetValue > 0 else { return actualValue > 0 ? 1.0 : 0.0 }
        return min(1.0, max(0.0, actualValue / targetValue))
    }

    public var isTargetMet: Bool {
        if targetValue <= 0 { return actualValue >= 0 }
        return actualValue >= targetValue
    }

    public static func build(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        preferences: Preferences,
        today: LocalDate = DateContext.getToday()
    ) -> TargetWidgetModel {
        let candidates = habitList.allHabits().filter { !$0.isArchived }
        let habit: Habit?
        if let id = widgetPrefs.targetHabitId, let found = habitList.getById(id) {
            habit = found
        } else if let num = candidates.first(where: { $0.isNumerical }) {
            habit = num
        } else {
            habit = candidates.first
        }
        guard let h = habit else {
            return TargetWidgetModel(
                habitId: 0,
                habitUUID: "",
                habitName: "No habit",
                colorIndex: 8,
                unit: "",
                timeframe: .day,
                actualValue: 0.0,
                targetValue: 0.0,
                hasHabit: false
            )
        }
        let tfIdx = min(4, max(0, widgetPrefs.targetTimeframe))
        let tf = TargetChartLayout.Timeframe(rawValue: tfIdx) ?? .day
        let layout = TargetChartLayout.build(habit: h, firstWeekday: preferences.firstWeekdayInt, today: today)
        let seg = layout.segments.first(where: { $0.timeframe == tf }) ?? layout.segments[0]
        return TargetWidgetModel(
            habitId: h.id ?? 0,
            habitUUID: h.uuid,
            habitName: h.name,
            colorIndex: h.color.paletteIndex,
            unit: h.unit,
            timeframe: tf,
            actualValue: seg.actualValue,
            targetValue: seg.targetValue,
            hasHabit: true
        )
    }
}

/// Schedules widget refresh points and tracks last-updated timestamps in storage.
public final class WidgetUpdateScheduler {
    private let storage: PreferencesStorage

    public static let lastUpdateKey = "widget_last_update_ms"
    public static let lastSnapshotKey = "widget_last_snapshot_day"

    public init(storage: PreferencesStorage) {
        self.storage = storage
    }

    public func recordUpdate(timestampMillis: Int64) {
        storage.putLong(WidgetUpdateScheduler.lastUpdateKey, value: timestampMillis)
    }

    public var lastUpdateMillis: Int64? {
        let v = storage.getLong(WidgetUpdateScheduler.lastUpdateKey, defValue: -1)
        return v < 0 ? nil : v
    }

    public func recordSnapshotDay(_ day: LocalDate) {
        storage.putLong(WidgetUpdateScheduler.lastSnapshotKey, value: Int64(day.daysSince2000))
    }

    public var lastSnapshotDay: LocalDate? {
        let v = storage.getLong(WidgetUpdateScheduler.lastSnapshotKey, defValue: -999_999)
        return v == -999_999 ? nil : LocalDate(daysSince2000: Int(v))
    }

    public func shouldRefresh(at nowMillis: Int64, minimumIntervalMillis: Int64 = 15 * 60 * 1000) -> Bool {
        guard let last = lastUpdateMillis else { return true }
        return (nowMillis - last) >= minimumIntervalMillis
    }

    /// Computes next scheduled widget refresh time aligned to the next 30-minute boundary or midnight.
    public static func nextRefreshTimestamp(afterMillis: Int64, midnightDelayHours: Int = 0) -> Int64 {
        let halfHour: Int64 = 30 * 60 * 1000
        let aligned = ((afterMillis / halfHour) + 1) * halfHour
        if midnightDelayHours == 0 { return aligned }
        let nextDayMillis = (afterMillis / (24 * 3600 * 1000) + 1) * 24 * 3600 * 1000
        let delayedMidnight = nextDayMillis + Int64(midnightDelayHours) * 3600 * 1000
        return max(aligned, delayedMidnight)
    }
}

/// Unified widget bundle holding all 4 widget models for one update cycle.
public struct WidgetBundleSnapshot: Equatable, Sendable {
    public let list: ListWidgetModel
    public let score: ScoreWidgetModel
    public let history: HistoryWidgetModel
    public let target: TargetWidgetModel
    public let generatedOn: LocalDate

    public static func build(
        habitList: HabitList,
        widgetPrefs: WidgetPreferences,
        preferences: Preferences,
        today: LocalDate = DateContext.getToday()
    ) -> WidgetBundleSnapshot {
        WidgetBundleSnapshot(
            list: ListWidgetModel.build(habitList: habitList, widgetPrefs: widgetPrefs, preferences: preferences, today: today),
            score: ScoreWidgetModel.build(habitList: habitList, widgetPrefs: widgetPrefs, today: today),
            history: HistoryWidgetModel.build(habitList: habitList, widgetPrefs: widgetPrefs, preferences: preferences, today: today),
            target: TargetWidgetModel.build(habitList: habitList, widgetPrefs: widgetPrefs, preferences: preferences, today: today),
            generatedOn: today
        )
    }
}
