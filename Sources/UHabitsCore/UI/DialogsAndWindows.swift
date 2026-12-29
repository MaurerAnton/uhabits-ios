// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.uhabits.android.activities.common.dialogs.HistoryEditorDialog` logic:
/// bulk-edit checkmarks across an inclusive date range `[from, to]`.
public struct HistoryEditorRange: Equatable, Sendable {
    public let from: LocalDate
    public let to: LocalDate
    public let value: Int

    public init(from: LocalDate, to: LocalDate, value: Int) {
        self.from = from
        self.to = to
        self.value = value
    }

    public var dayCount: Int {
        max(0, from.daysUntil(to) + 1)
    }

    /// Applies this range edit to a habit through `CreateRepetitionCommand` or direct entry updates.
    public func apply(to habit: Habit) {
        guard !from.isNewerThan(to) else { return }
        var current = from
        while current <= to {
            habit.originalEntries.add(Entry(date: current, value: value, notes: ""))
            current = current.plus(1)
        }
        habit.recompute()
    }

    /// Returns the dates in chronological order included in this range.
    public func dates() -> [LocalDate] {
        guard !from.isNewerThan(to) else { return [] }
        var out: [LocalDate] = []
        out.reserveCapacity(dayCount)
        var current = from
        while current <= to {
            out.append(current)
            current = current.plus(1)
        }
        return out
    }
}

/// Port of `FrequencyPickerDialog` validation and preset generation.
public enum FrequencyPresets {
    public struct Preset: Equatable, Sendable {
        public let title: String
        public let frequency: Frequency
    }

    public static let defaults: [Preset] = [
        Preset(title: "Every day", frequency: .daily),
        Preset(title: "Every 2 days", frequency: Frequency(1, 2)),
        Preset(title: "Every 3 days", frequency: Frequency(1, 3)),
        Preset(title: "Every 5 days", frequency: Frequency(1, 5)),
        Preset(title: "Every week", frequency: .weekly),
        Preset(title: "2 times per week", frequency: .twoTimesPerWeek),
        Preset(title: "3 times per week", frequency: .threeTimesPerWeek),
        Preset(title: "4 times per week", frequency: Frequency(4, 7)),
        Preset(title: "5 times per week", frequency: Frequency(5, 7)),
        Preset(title: "6 times per week", frequency: Frequency(6, 7)),
        Preset(title: "2 times per month", frequency: Frequency(2, 30)),
        Preset(title: "3 times per month", frequency: Frequency(3, 30)),
        Preset(title: "4 times per month", frequency: Frequency(4, 30))
    ]

    public static func validate(numerator: Int, denominator: Int) -> Frequency {
        let n = max(1, numerator)
        let d = max(n, denominator)
        return Frequency(n, d)
    }
}

/// Port of `WeekdayPickerDialog` helpers.
public enum WeekdayPickerLogic {
    public static func toggleDay(_ packed: Int, weekday: DayOfWeek) -> Int {
        let mask = 1 << weekday.daysSinceSunday
        return packed ^ mask
    }

    public static func selectAllWeekdays() -> Int {
        WeekdayList.everyDay.toInteger()
    }

    public static func selectWeekdaysOnly() -> Int {
        // Monday through Friday: bits 1..5
        var mask = 0
        for day in [DayOfWeek.monday, .tuesday, .wednesday, .thursday, .friday] {
            mask |= (1 << day.daysSinceSunday)
        }
        return mask
    }

    public static func selectWeekendOnly() -> Int {
        (1 << DayOfWeek.sunday.daysSinceSunday) | (1 << DayOfWeek.saturday.daysSinceSunday)
    }

    public static func formattedSummary(_ packed: Int) -> String {
        let list = WeekdayList(packedList: packed)
        if list.isEmpty { return "Never" }
        if list.toInteger() == WeekdayList.everyDay.toInteger() { return "Every day" }
        let names = DayOfWeek.allCases.filter { list.contains($0) }.map { $0.shortName }
        return names.joined(separator: ", ")
    }
}

/// Port of `CheckmarkDialog` state transitions for boolean habits.
public struct CheckmarkDialogState: Equatable, Sendable {
    public let selectedValue: Int
    public let notes: String
    public let isSkipEnabled: Bool
    public let areQuestionMarksEnabled: Bool

    public init(
        selectedValue: Int,
        notes: String,
        isSkipEnabled: Bool,
        areQuestionMarksEnabled: Bool
    ) {
        self.selectedValue = selectedValue
        self.notes = notes
        self.isSkipEnabled = isSkipEnabled
        self.areQuestionMarksEnabled = areQuestionMarksEnabled
    }

    public static func build(from entry: Entry, preferences: Preferences) -> CheckmarkDialogState {
        let normalized: Int
        if entry.value == Entry.yesAuto {
            normalized = Entry.yesManual
        } else {
            normalized = entry.value
        }
        return CheckmarkDialogState(
            selectedValue: normalized,
            notes: entry.notes,
            isSkipEnabled: preferences.isSkipEnabled,
            areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
        )
    }

    public var availableOptions: [(value: Int, label: String)] {
        var opts: [(Int, String)] = [
            (Entry.yesManual, "Yes"),
            (Entry.no, "No")
        ]
        if isSkipEnabled {
            opts.append((Entry.skip, "Skip"))
        }
        if areQuestionMarksEnabled {
            opts.append((Entry.unknown, "Unknown"))
        }
        return opts
    }
}

/// Port of `NumberDialog` state for numerical habits.
public struct NumberDialogState: Equatable, Sendable {
    public let rawValue: Int
    public let unit: String
    public let notes: String

    public init(rawValue: Int, unit: String, notes: String) {
        self.rawValue = rawValue
        self.unit = unit
        self.notes = notes
    }

    public static func build(from entry: Entry, habit: Habit) -> NumberDialogState {
        NumberDialogState(
            rawValue: entry.value,
            unit: habit.unit,
            notes: entry.notes
        )
    }

    public var displayValue: String {
        if rawValue == Entry.skip { return "" }
        if rawValue <= 0 { return "" }
        return QuantityFormatter.formatDecimal(Double(rawValue) / 1000.0)
    }
}

/// Port of `CategoryDialog` validation and normalization.
public enum CategoryValidator {
    public static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func existingCategories(in habitList: HabitList) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for h in habitList.allHabits() {
            let c = normalize(h.category)
            if !c.isEmpty && !seen.contains(c) {
                seen.insert(c)
                result.append(c)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public static func groupHabitsByCategory(_ habits: [Habit]) -> [(category: String, habits: [Habit])] {
        var map: [String: [Habit]] = [:]
        for h in habits {
            let c = normalize(h.category)
            map[c, default: []].append(h)
        }
        let keys = map.keys.sorted { a, b in
            if a.isEmpty && b.isEmpty { return false }
            if a.isEmpty { return true }
            if b.isEmpty { return false }
            return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }
        return keys.map { ($0, map[$0] ?? []) }
    }
}

/// Port of `org.isoron.uhabits.android.notifications.SnoozeDelayPickerActivity` presets.
public enum SnoozeDelay {
    public static let presetsMinutes: [Int] = [5, 10, 15, 30, 60, 120]

    public static func formattedLabel(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) minutes" }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 {
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }
        return "\(hours)h \(rem)m"
    }

    public static func triggerInterval(minutes: Int) -> TimeInterval {
        TimeInterval(max(60, minutes * 60))
    }
}

/// Port of `ScrollableChart` data offset clamping and visible slice extraction.
public struct ScrollableChartWindow: Equatable, Sendable {
    public let dataCount: Int
    public let visibleColumns: Int
    public private(set) var dataOffset: Int

    public init(dataCount: Int, visibleColumns: Int, initialOffset: Int = 0) {
        self.dataCount = dataCount
        self.visibleColumns = max(1, visibleColumns)
        let maxOffset = max(0, dataCount - self.visibleColumns)
        self.dataOffset = min(maxOffset, max(0, initialOffset))
    }

    public var maxOffset: Int {
        max(0, dataCount - visibleColumns)
    }

    public var canScrollLeft: Bool {
        dataOffset < maxOffset
    }

    public var canScrollRight: Bool {
        dataOffset > 0
    }

    public mutating func scrollLeft(by delta: Int = 1) {
        dataOffset = min(maxOffset, dataOffset + max(0, delta))
    }

    public mutating func scrollRight(by delta: Int = 1) {
        dataOffset = max(0, dataOffset - max(0, delta))
    }

    public mutating func scrollTo(offset: Int) {
        dataOffset = min(maxOffset, max(0, offset))
    }

    /// Returns visible index range `[start, end)` in oldest-first array coordinates.
    public var visibleRange: Range<Int> {
        if dataCount == 0 { return 0..<0 }
        let end = min(dataCount, dataOffset + visibleColumns)
        let start = max(0, end - visibleColumns)
        return start..<end
    }
}
