// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.models.Streak`.
public struct Streak: Hashable, Codable, Sendable {
    public let start: LocalDate
    public let end: LocalDate

    public init(start: LocalDate, end: LocalDate) {
        self.start = start
        self.end = end
    }

    public var length: Int {
        start.daysUntil(end) + 1
    }

    public func compareLonger(_ other: Streak) -> Int {
        if length < other.length {
            return -1
        } else if length > other.length {
            return 1
        } else {
            return compareNewer(other)
        }
    }

    public func compareNewer(_ other: Streak) -> Int {
        if end.daysSince2000 < other.end.daysSince2000 { return -1 }
        if end.daysSince2000 > other.end.daysSince2000 { return 1 }
        return 0
    }
}

/// Exact port of `org.isoron.uhabits.core.models.StreakList`.
public class StreakList {
    private var list: [Streak] = []
    private let lock = NSRecursiveLock()

    public init() {}

    public var allStreaks: [Streak] {
        lock.lock()
        defer { lock.unlock() }
        return list
    }

    /// Returns up to `limit` longest streaks, sorted newest-first among ties / top N matching upstream:
    /// sorts by longest first (length desc, newer first), takes prefix `limit`, then sorts newest first.
    public func getBest(_ limit: Int) -> [Streak] {
        lock.lock()
        defer { lock.unlock() }
        // Upstream: list.sortWith { s1, s2 -> s2.compareLonger(s1) } => s2 vs s1 descending longer
        let sortedLongest = list.sorted { s1, s2 in
            s2.compareLonger(s1) < 0
        }
        let top = Array(sortedLongest.prefix(min(list.count, limit)))
        // Upstream then sorts top by { s1, s2 -> s2.compareNewer(s1) } => newest first
        return top.sorted { s1, s2 in
            s2.compareNewer(s1) < 0
        }
    }

    public func recompute(
        computedEntries: EntryList,
        from: LocalDate,
        to: LocalDate,
        isNumerical: Bool,
        targetValue: Double,
        targetType: NumericalHabitType
    ) {
        lock.lock()
        defer { lock.unlock() }
        list.removeAll()
        let today = DateContext.getToday()
        let dates = computedEntries
            .getByInterval(from: from, to: to)
            .filter { !$0.date.isNewerThan(today) && $0.completed }
            .map { $0.date }

        guard let first = dates.first else { return }

        var begin = first
        var end = first
        if dates.count > 1 {
            for i in 1..<dates.count {
                let current = dates[i]
                if current == begin.minus(1) {
                    begin = current
                } else {
                    list.append(Streak(start: begin, end: end))
                    begin = current
                    end = current
                }
            }
        }
        list.append(Streak(start: begin, end: end))
    }

    public func bestStreak() -> Streak? {
        getBest(1).first
    }
}
