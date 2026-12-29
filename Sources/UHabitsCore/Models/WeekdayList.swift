// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// 7-bit packed weekday list matching `org.isoron.uhabits.core.models.WeekdayList`.
/// Bit 0 = Sunday, Bit 1 = Monday, ..., Bit 6 = Saturday.
public struct WeekdayList: Hashable, Codable, Sendable, CustomStringConvertible {
    private var weekdays: [Bool]

    public init(packedList: Int) {
        var arr = Array(repeating: false, count: 7)
        var current = 1
        for i in 0..<7 {
            if (packedList & current) != 0 {
                arr[i] = true
            }
            current = current << 1
        }
        self.weekdays = arr
    }

    public init(_ weekdays: [Bool]) {
        var arr = Array(repeating: false, count: 7)
        for i in 0..<min(7, weekdays.count) {
            arr[i] = weekdays[i]
        }
        self.weekdays = arr
    }

    public init(days: Set<DayOfWeek>) {
        var arr = Array(repeating: false, count: 7)
        for day in days {
            arr[day.daysSinceSunday] = true
        }
        self.weekdays = arr
    }

    public var isEmpty: Bool {
        !weekdays.contains(true)
    }

    public func toArray() -> [Bool] {
        weekdays
    }

    public func toInteger() -> Int {
        var packed = 0
        var current = 1
        for i in 0..<7 {
            if weekdays[i] { packed |= current }
            current = current << 1
        }
        return packed
    }

    public func contains(_ weekday: DayOfWeek) -> Bool {
        weekdays[weekday.daysSinceSunday]
    }

    public subscript(index: Int) -> Bool {
        get { weekdays[index] }
        set { weekdays[index] = newValue }
    }

    public var description: String {
        "{weekdays: [\(weekdays.map { $0 ? "true" : "false" }.joined(separator: ","))]}"
    }

    public static let everyDay = WeekdayList(packedList: 127)
}
