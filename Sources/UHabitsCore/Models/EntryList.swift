// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.models.EntryList`.
/// Manages entries keyed by `LocalDate`, supporting auto-fill intervals (`YES_AUTO`),
/// `SKIP` handling, numeric completion per period, and weekday frequency histograms.
public class EntryList {
    private var entriesByDate: [LocalDate: Entry] = [:]
    private let lock = NSRecursiveLock()

    public init() {}

    public func get(_ date: LocalDate) -> Entry {
        lock.lock()
        defer { lock.unlock() }
        return entriesByDate[date] ?? Entry(date: date, value: Entry.unknown)
    }

    /// Returns one entry for each day in `[from, to]`, newest first.
    public func getByInterval(from: LocalDate, to: LocalDate) -> [Entry] {
        lock.lock()
        defer { lock.unlock() }
        var result: [Entry] = []
        if from.isNewerThan(to) { return result }
        var current = to
        while current >= from {
            result.append(get(current))
            current = current.minus(1)
        }
        return result
    }

    public func add(_ entry: Entry) {
        lock.lock()
        entriesByDate[entry.date] = entry
        lock.unlock()
    }

    /// All stored entries, newest first.
    public func getKnown() -> [Entry] {
        lock.lock()
        defer { lock.unlock() }
        return entriesByDate.values.sorted { $0.date > $1.date }
    }

    public func clear() {
        lock.lock()
        entriesByDate.removeAll()
        lock.unlock()
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entriesByDate.count
    }

    public func recomputeFrom(
        originalEntries: EntryList,
        frequency: Frequency,
        isNumerical: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        clear()
        let original = originalEntries.getKnown()
        if isNumerical {
            for e in original { add(e) }
            densifyWithUnknownPlaceholders(original)
        } else {
            var intervals = EntryList.buildIntervals(frequency: frequency, entries: original)
            EntryList.snapIntervalsTogether(&intervals)
            let computed = EntryList.buildEntriesFromInterval(original: original, intervals: intervals)
            for e in computed where e.value != Entry.unknown || !e.notes.isEmpty {
                add(e)
            }
        }
    }

    private func densifyWithUnknownPlaceholders(_ original: [Entry]) {
        guard let oldest = original.last?.date else { return }
        let existingDates = Set(original.map { $0.date })
        var current = DateContext.getToday()
        while current >= oldest {
            if !existingDates.contains(current) {
                add(Entry(date: current, value: Entry.unknown))
            }
            current = current.minus(1)
        }
    }

    public func recomputeCompletion(
        frequency: Frequency,
        isNumerical: Bool,
        targetType: NumericalHabitType,
        targetValue: Double
    ) {
        lock.lock()
        defer { lock.unlock() }
        if isNumerical {
            let firstWeekday = DateContext.getFirstWeekday()
            let denominator = frequency.denominator
            let periodLength: Int
            if denominator <= 1 {
                periodLength = 1
            } else if denominator <= 7 {
                periodLength = 7
            } else {
                periodLength = 30
            }
            let dailyTarget = targetValue / Double(denominator)
            let baseTarget = (denominator == periodLength) ? targetValue : dailyTarget * Double(periodLength)

            var periods: [LocalDate: [Entry]] = [:]
            for entry in getKnown() {
                let pStart = EntryList.periodStart(date: entry.date, firstWeekday: firstWeekday, frequency: frequency)
                periods[pStart, default: []].append(entry)
            }
            let today = DateContext.getToday()
            let todayPeriodStart = EntryList.periodStart(date: today, firstWeekday: firstWeekday, frequency: frequency)
            if periods[todayPeriodStart] == nil {
                periods[todayPeriodStart] = []
            }

            for (_, entries) in periods {
                let periodSum = entries.reduce(0) { $0 + EntryList.clampedValue($1) }
                let skippedDays = entries.filter { $0.value == Entry.skip }.count
                let target = max(0.0, baseTarget - dailyTarget * Double(skippedDays))
                let met: Bool
                switch targetType {
                case .atLeast:
                    met = Double(periodSum) / 1000.0 >= target
                case .atMost:
                    met = Double(periodSum) / 1000.0 <= target
                }
                if entries.isEmpty && met {
                    add(Entry(date: today, value: Entry.unknown, completed: true))
                } else {
                    for entry in entries {
                        if entry.completed != met {
                            add(entry.withCompleted(met))
                        }
                    }
                }
            }
        } else {
            for entry in getKnown() {
                let completed = entry.value != Entry.no && entry.value != Entry.unknown
                if entry.completed != completed {
                    add(entry.withCompleted(completed))
                }
            }
        }
    }

    private static func periodStart(date: LocalDate, firstWeekday: DayOfWeek, frequency: Frequency) -> LocalDate {
        if frequency.denominator <= 1 {
            return date
        } else if frequency.denominator <= 7 {
            return date.startOfWeek(firstWeekday: firstWeekday)
        } else {
            return date.startOfMonth()
        }
    }

    private static func clampedValue(_ entry: Entry) -> Int {
        entry.value == Entry.skip ? 0 : max(0, entry.value)
    }

    /// Total checkmarks grouped by month and weekday index `(dayOfWeek.daysSinceSunday + 1) % 7`.
    public func computeWeekdayFrequency(isNumerical: Bool) -> [LocalDate: [Int]] {
        lock.lock()
        defer { lock.unlock() }
        var map: [LocalDate: [Int]] = [:]
        for entry in getKnown() {
            let weekday = (entry.date.dayOfWeek.daysSinceSunday + 1) % 7
            let monthStart = entry.date.startOfMonth()
            var counts = map[monthStart] ?? Array(repeating: 0, count: 7)
            if isNumerical {
                counts[weekday] += entry.value
            } else if entry.value == Entry.yesManual {
                counts[weekday] += 1
            }
            map[monthStart] = counts
        }
        return map
    }

    public struct Interval: Hashable, Sendable {
        public let begin: LocalDate
        public let center: LocalDate
        public let end: LocalDate

        public init(begin: LocalDate, center: LocalDate, end: LocalDate) {
            self.begin = begin
            self.center = center
            self.end = end
        }

        public var length: Int {
            begin.daysUntil(end) + 1
        }
    }

    public static func buildEntriesFromInterval(
        original: [Entry],
        intervals: [Interval]
    ) -> [Entry] {
        var result: [Entry] = []
        guard let first = original.first else { return result }

        var from = first.date
        var to = first.date
        for e in original {
            if e.date < from { from = e.date }
            if e.date > to { to = e.date }
        }
        for interval in intervals {
            if interval.begin < from { from = interval.begin }
            if interval.end > to { to = interval.end }
        }

        var current = to
        while current >= from {
            result.append(Entry(date: current, value: Entry.unknown))
            current = current.minus(1)
        }

        for interval in intervals {
            var d = interval.end
            while d >= interval.begin {
                let offset = d.daysUntil(to)
                if offset >= 0 && offset < result.count {
                    result[offset] = Entry(date: d, value: Entry.yesAuto)
                }
                d = d.minus(1)
            }
        }

        for entry in original {
            let offset = entry.date.daysUntil(to)
            if offset >= 0 && offset < result.count {
                let value: Int
                if result[offset].value == Entry.unknown || entry.value == Entry.skip || entry.value == Entry.yesManual {
                    value = entry.value
                } else {
                    value = Entry.yesAuto
                }
                result[offset] = Entry(date: entry.date, value: value, notes: entry.notes)
            }
        }

        return result
    }

    public static func snapIntervalsTogether(_ intervals: inout [Interval]) {
        guard intervals.count > 1 else { return }
        for i in 1..<intervals.count {
            let curr = intervals[i]
            let next = intervals[i - 1]
            let gapNextToCurrent = next.begin.daysUntil(curr.end)
            let gapCenterToEnd = curr.center.daysUntil(curr.end)
            if gapNextToCurrent >= 0 {
                let shift = min(gapCenterToEnd, gapNextToCurrent + 1)
                intervals[i] = Interval(
                    begin: curr.begin.minus(shift),
                    center: curr.center,
                    end: curr.end.minus(shift)
                )
            }
        }
    }

    public static func buildIntervals(frequency freq: Frequency, entries: [Entry]) -> [Interval] {
        let filtered = entries.filter { $0.value == Entry.yesManual }
        let num = freq.numerator
        let den = freq.denominator
        var intervals: [Interval] = []
        if filtered.count < num { return intervals }
        for i in (num - 1)..<filtered.count {
            let begin = filtered[i].date
            let center = filtered[i - num + 1].date
            var size = den
            if den == 30 || den == 31 {
                if begin.day == begin.monthLength {
                    size = begin.plus(1).monthLength
                } else {
                    size = begin.monthLength
                }
            }
            if begin.daysUntil(center) < size {
                let end = begin.plus(size - 1)
                intervals.append(Interval(begin: begin, center: center, end: end))
            }
        }
        return intervals
    }
}

public extension Array where Element == Entry {
    /// Port of `List<Entry>.groupedSum(truncateField, firstWeekday, isNumerical)`.
    func groupedSum(
        truncateField: TruncateField,
        firstWeekday: Int = 7,
        isNumerical: Bool
    ) -> [Entry] {
        let firstWeekdayEnum = DayOfWeek(oneBased: firstWeekday)
        let normalized: [Entry] = self.map { entry in
            if isNumerical {
                if entry.value == Entry.skip {
                    return Entry(date: entry.date, value: 0)
                } else {
                    return Entry(date: entry.date, value: Swift.max(0, entry.value))
                }
            } else {
                return Entry(date: entry.date, value: entry.value == Entry.yesManual ? 1000 : 0)
            }
        }
        var groups: [LocalDate: Int] = [:]
        for entry in normalized {
            let truncated = entry.date.truncated(to: truncateField, firstWeekday: firstWeekdayEnum)
            groups[truncated, default: 0] += entry.value
        }
        return groups
            .map { Entry(date: $0.key, value: $0.value) }
            .sorted { $0.date.daysSince2000 > $1.date.daysSince2000 }
    }

    /// Port of `countSkippedDays(truncateField, firstWeekday)`.
    func countSkippedDays(
        truncateField: TruncateField,
        firstWeekday: Int = 7
    ) -> [Entry] {
        let firstWeekdayEnum = DayOfWeek(oneBased: firstWeekday)
        var groups: [LocalDate: Int] = [:]
        for entry in self {
            let truncated = entry.date.truncated(to: truncateField, firstWeekday: firstWeekdayEnum)
            groups[truncated, default: 0] += (entry.value == Entry.skip ? 1 : 0)
        }
        return groups
            .map { Entry(date: $0.key, value: $0.value) }
            .sorted { $0.date.daysSince2000 > $1.date.daysSince2000 }
    }
}
