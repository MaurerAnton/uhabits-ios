// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Local reminder time and weekday mask matching `org.isoron.uhabits.core.models.Reminder`.
public struct Reminder: Hashable, Codable, Sendable {
    public var hour: Int
    public var minute: Int
    public var days: WeekdayList

    public init(hour: Int, minute: Int, days: WeekdayList) {
        self.hour = hour
        self.minute = minute
        self.days = days
    }

    public var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    /// Maps Loop's Sunday=0..Saturday=6 WeekdayList to Foundation Calendar weekday (1=Sunday..7=Saturday).
    public func activeCalendarWeekdays() -> [Int] {
        var result: [Int] = []
        for i in 0..<7 {
            if days[i] {
                result.append(i + 1)
            }
        }
        return result
    }
}
