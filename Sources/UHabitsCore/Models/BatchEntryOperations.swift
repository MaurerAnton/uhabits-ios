// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Batch date-range and list operations mirroring Loop's `HistoryEditorDialog` and bulk edit tools.
public struct BatchEntryOperations: Sendable {
    public struct RangeSummary: Equatable, Sendable {
        public let totalDays: Int
        public let alreadyManualCount: Int
        public let noCount: Int
        public let skipCount: Int
        public let unknownCount: Int

        public var estimatedChangeCount: Int {
            max(0, totalDays - alreadyManualCount)
        }
    }

    public struct DateRange: Equatable, Sendable {
        public let from: LocalDate
        public let to: LocalDate

        public init(from: LocalDate, to: LocalDate) {
            if from.isNewerThan(to) {
                self.from = to
                self.to = from
            } else {
                self.from = from
                self.to = to
            }
        }

        public var dayCount: Int {
            from.daysUntil(to) + 1
        }

        public func contains(_ date: LocalDate) -> Bool {
            !date.isOlderThan(from) && !date.isNewerThan(to)
        }
    }

    /// Fills every day in `range` with the specified checkmark value and optional notes.
    @discardableResult
    public static func fill(
        habit: Habit,
        range: DateRange,
        value: Int,
        notes: String = "",
        commandRunner: CommandRunner,
        habitList: HabitList
    ) -> Int {
        var count = 0
        var cursor = range.from
        while cursor <= range.to {
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: cursor,
                value: value,
                notes: notes
            ))
            count += 1
            cursor = cursor.plus(1)
        }
        return count
    }

    /// Clears all entries in `range` back to `UNKNOWN`.
    @discardableResult
    public static func clear(
        habit: Habit,
        range: DateRange,
        commandRunner: CommandRunner,
        habitList: HabitList
    ) -> Int {
        var count = 0
        var cursor = range.from
        while cursor <= range.to {
            let existing = habit.computedEntries.get(cursor)
            if existing.value == Entry.unknown && existing.notes.isEmpty {
                cursor = cursor.plus(1)
                continue
            }
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: cursor,
                value: Entry.unknown,
                notes: ""
            ))
            count += 1
            cursor = cursor.plus(1)
        }
        return count
    }

    /// Previews how many days in `range` currently have each entry state.
    public static func summarizeRange(habit: Habit, range: DateRange) -> RangeSummary {
        var manual = 0
        var no = 0
        var skip = 0
        var unknown = 0
        var cursor = range.from
        while cursor <= range.to {
            let e = habit.computedEntries.get(cursor)
            switch e.value {
            case Entry.yesManual: manual += 1
            case Entry.no: no += 1
            case Entry.skip: skip += 1
            case Entry.unknown: unknown += 1
            default: break
            }
            cursor = cursor.plus(1)
        }
        return RangeSummary(
            totalDays: range.dayCount,
            alreadyManualCount: manual,
            noCount: no,
            skipCount: skip,
            unknownCount: unknown
        )
    }

    /// Finds the contiguous date range spanning all recorded entries in a habit.
    public static func recordedSpan(for habit: Habit, fallback: LocalDate = DateContext.getToday()) -> DateRange {
        let known = habit.originalEntries.getKnown()
        guard let newest = known.first?.date, let oldest = known.last?.date else {
            return DateRange(from: fallback.minus(30), to: fallback)
        }
        return DateRange(from: oldest, to: newest)
    }

    /// Computes optimal suggested range to quickly fill the last `n` days.
    public static func lastNDays(_ n: Int, today: LocalDate = DateContext.getToday()) -> DateRange {
        let count = max(1, n)
        return DateRange(from: today.minus(count - 1), to: today)
    }

    /// Merges two checkmark timelines by taking the newest non-UNKNOWN entry for each date.
    @discardableResult
    public static func mergeEntries(from source: EntryList, into destination: EntryList) -> Int {
        var merged = 0
        for entry in source.getKnown() where entry.value != Entry.unknown || !entry.notes.isEmpty {
            destination.add(entry)
            merged += 1
        }
        return merged
    }

    /// Deduplicates entries keeping the newest value per date and counts removed duplicates.
    public static func deduplicate(_ entries: [Entry]) -> (unique: [Entry], duplicatesRemoved: Int) {
        var map: [LocalDate: Entry] = [:]
        var removed = 0
        for e in entries {
            if map[e.date] != nil {
                removed += 1
            }
            map[e.date] = e
        }
        let sorted = map.values.sorted { $0.date > $1.date }
        return (sorted, removed)
    }
}

/// Computes consecutive-day goal forecasts, calendar month progress, and date arithmetic helpers.
public enum HabitCalendarMath {
    /// Returns the number of days elapsed in the current month up to and including `date`.
    public static func dayOfMonth(_ date: LocalDate) -> Int {
        date.day
    }

    /// Progress ratio of the current month elapsed (day / monthLength).
    public static func monthProgress(date: LocalDate) -> Double {
        min(1.0, Double(date.day) / Double(date.monthLength))
    }

    /// Progress ratio of the current year elapsed.
    public static func yearProgress(date: LocalDate) -> Double {
        let start = date.startOfYear()
        let elapsed = start.daysUntil(date) + 1
        return min(1.0, Double(elapsed) / Double(date.yearLength))
    }

    /// Days remaining in current month after `date`.
    public static func daysRemainingInMonth(date: LocalDate) -> Int {
        date.monthLength - date.day
    }

    /// Returns the list of all months in a given year.
    public static func months(inYear year: Int) -> [LocalDate] {
        (1...12).map { LocalDate(year: year, month: $0, day: 1) }
    }

    /// Returns all dates in a given ISO-like week starting on `firstWeekday`.
    public static func weekDates(containing date: LocalDate, firstWeekday: DayOfWeek) -> [LocalDate] {
        let start = date.startOfWeek(firstWeekday: firstWeekday)
        return (0..<7).map { start.plus($0) }
    }

    /// Returns the total weekday occurrences in a month for each `DayOfWeek` keyed by weekday.
    public static func weekdayOccurrenceCounts(forMonthStart startOfMonth: LocalDate) -> [DayOfWeek: Int] {
        let arr = DateContext.countWeekdayOccurrencesInMonth(startOfMonth: startOfMonth)
        var result: [DayOfWeek: Int] = [:]
        for day in DayOfWeek.allCases {
            let idx = (day.daysSinceSunday + 1) % 7
            result[day] = arr[idx]
        }
        return result
    }

    /// Returns true if `date` is a weekend day (Saturday or Sunday).
    public static func isWeekend(_ date: LocalDate) -> Bool {
        date.dayOfWeek == .saturday || date.dayOfWeek == .sunday
    }

    /// Calculates age of a habit in days since its oldest recorded entry.
    public static func habitAgeDays(for habit: Habit, today: LocalDate = DateContext.getToday()) -> Int {
        guard let oldest = habit.originalEntries.getKnown().last?.date else { return 0 }
        return max(0, oldest.daysUntil(today))
    }
}
