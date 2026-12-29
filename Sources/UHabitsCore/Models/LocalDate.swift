// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Day of week matching Loop Habit Tracker's `org.isoron.platform.time.DayOfWeek`.
/// `daysSinceSunday`: Sunday = 0, Monday = 1, Tuesday = 2, Wednesday = 3,
/// Thursday = 4, Friday = 5, Saturday = 6.
public enum DayOfWeek: Int, CaseIterable, Codable, Sendable, Comparable {
    case sunday = 0
    case monday = 1
    case tuesday = 2
    case wednesday = 3
    case thursday = 4
    case friday = 5
    case saturday = 6

    public var daysSinceSunday: Int { rawValue }

    public static func < (lhs: DayOfWeek, rhs: DayOfWeek) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// 1-based human/legacy indexing used by Preferences.firstWeekday (Sunday=1..Saturday=7).
    public var oneBasedIndex: Int { rawValue + 1 }

    public init(oneBased: Int) {
        let clamped = min(7, max(1, oneBased))
        self = DayOfWeek.allCases[clamped - 1]
    }

    public init(daysSinceSunday: Int) {
        let mod = ((daysSinceSunday % 7) + 7) % 7
        self = DayOfWeek.allCases[mod]
    }

    public var shortName: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }

    public var narrowName: String {
        switch self {
        case .sunday: return "S"
        case .monday: return "M"
        case .tuesday: return "T"
        case .wednesday: return "W"
        case .thursday: return "T"
        case .friday: return "F"
        case .saturday: return "S"
        }
    }

    public var fullName: String {
        switch self {
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        case .tuesday: return "Tuesday"
        case .wednesday: return "Wednesday"
        case .thursday: return "Thursday"
        case .friday: return "Friday"
        case .saturday: return "Saturday"
        }
    }
}

/// Date truncation granularity matching `org.isoron.platform.time.TruncateField`.
public enum TruncateField: String, CaseIterable, Codable, Sendable {
    case day = "DAY"
    case weekNumber = "WEEK_NUMBER"
    case month = "MONTH"
    case quarter = "QUARTER"
    case year = "YEAR"
}

/// Exact port of Loop Habit Tracker's `org.isoron.platform.time.LocalDate`.
/// Stores `daysSince2000`, where 2000-01-01 has value 0.
public struct LocalDate: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let daysSince2000: Int

    public init(daysSince2000: Int) {
        self.daysSince2000 = daysSince2000
    }

    public init(year: Int, month: Int, day: Int) {
        self.daysSince2000 = LocalDate.daysSince2000(year: year, month: month, day: day)
    }

    public static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        lhs.daysSince2000 < rhs.daysSince2000
    }

    public var dayOfWeek: DayOfWeek {
        let rem = daysSince2000 % 7
        let mod = rem < 0 ? rem + 7 : rem
        switch mod {
        case 0: return .saturday
        case 1: return .sunday
        case 2: return .monday
        case 3: return .tuesday
        case 4: return .wednesday
        case 5: return .thursday
        default: return .friday
        }
    }

    private struct YMD {
        let year: Int
        let month: Int
        let day: Int
    }

    private var cachedYMD: YMD {
        let d = daysSince2000
        // Fast path for common modern dates 2000..2100
        if d >= 0 && d < 36525 {
            var currYear = 2000
            var currDay = 0
            while true {
                let currYearLength = LocalDate.isLeapYear(currYear) ? 366 : 365
                if d < currDay + currYearLength {
                    break
                }
                currYear += 1
                currDay += currYearLength
            }
            var currMonth = 1
            let monthOffset = LocalDate.isLeapYear(currYear) ? LocalDate.leapOffset : LocalDate.nonLeapOffset
            while true {
                if d < currDay + monthOffset[currMonth] {
                    break
                }
                currMonth += 1
            }
            currDay += monthOffset[currMonth - 1]
            let day = d - currDay + 1
            return YMD(year: currYear, month: currMonth, day: day)
        }
        return LocalDate.computeYMD(daysSince2000: d)
    }

    private static func computeYMD(daysSince2000 d: Int) -> YMD {
        var currYear = 2000
        var currDay = 0
        if d < 0 {
            currYear -= 400
            currDay -= 146097
        }
        while true {
            let currYearLength = isLeapYear(currYear) ? 366 : 365
            if d < currDay + currYearLength {
                break
            }
            currYear += 1
            currDay += currYearLength
        }
        var currMonth = 1
        let monthOffset = isLeapYear(currYear) ? leapOffset : nonLeapOffset
        while true {
            if d < currDay + monthOffset[currMonth] {
                break
            }
            currMonth += 1
        }
        currDay += monthOffset[currMonth - 1]
        let day = d - currDay + 1
        return YMD(year: currYear, month: currMonth, day: day)
    }

    public var year: Int { cachedYMD.year }
    public var month: Int { cachedYMD.month }
    public var day: Int { cachedYMD.day }

    public var monthLength: Int {
        switch month {
        case 4, 6, 9, 11: return 30
        case 2: return LocalDate.isLeapYear(year) ? 29 : 28
        default: return 31
        }
    }

    public var yearLength: Int {
        LocalDate.isLeapYear(year) ? 366 : 365
    }

    public func isOlderThan(_ other: LocalDate) -> Bool {
        daysSince2000 < other.daysSince2000
    }

    public func isNewerThan(_ other: LocalDate) -> Bool {
        daysSince2000 > other.daysSince2000
    }

    public func plus(_ days: Int) -> LocalDate {
        LocalDate(daysSince2000: daysSince2000 + days)
    }

    public func minus(_ days: Int) -> LocalDate {
        LocalDate(daysSince2000: daysSince2000 - days)
    }

    public func daysUntil(_ other: LocalDate) -> Int {
        other.daysSince2000 - daysSince2000
    }

    public var unixTime: Int64 {
        LocalDate.epoch2000Millis + Int64(daysSince2000) * LocalDate.millisPerDay
    }

    public func startOfWeek(firstWeekday: DayOfWeek) -> LocalDate {
        var delta = dayOfWeek.daysSinceSunday - firstWeekday.daysSinceSunday
        if delta < 0 { delta += 7 }
        return minus(delta)
    }

    public func startOfMonth() -> LocalDate {
        LocalDate(year: year, month: month, day: 1)
    }

    public func startOfQuarter() -> LocalDate {
        let quarterMonth = ((month - 1) / 3) * 3 + 1
        return LocalDate(year: year, month: quarterMonth, day: 1)
    }

    public func startOfYear() -> LocalDate {
        LocalDate(year: year, month: 1, day: 1)
    }

    public func truncated(to field: TruncateField, firstWeekday: DayOfWeek) -> LocalDate {
        switch field {
        case .day: return self
        case .weekNumber: return startOfWeek(firstWeekday: firstWeekday)
        case .month: return startOfMonth()
        case .quarter: return startOfQuarter()
        case .year: return startOfYear()
        }
    }

    public func toCSVString() -> String {
        let y = String(format: "%04d", year)
        let m = String(format: "%02d", month)
        let d = String(format: "%02d", day)
        return "\(y)-\(m)-\(d)"
    }

    public var description: String {
        "LocalDate(\(year)-\(month)-\(day))"
    }

    public static let epoch2000Millis: Int64 = 946_684_800_000
    public static let millisPerDay: Int64 = 86_400_000

    public static func fromUnixTime(_ millis: Int64) -> LocalDate {
        let diff = millis - epoch2000Millis
        let days: Int64
        if diff >= 0 {
            days = diff / millisPerDay
        } else {
            days = (diff - millisPerDay + 1) / millisPerDay
        }
        return LocalDate(daysSince2000: Int(days))
    }

    public static func today(hourOffset: Int = 0, minuteOffset: Int = 0) -> LocalDate {
        let secsOffset = TimeInterval(hourOffset * 3600 + minuteOffset * 60)
        let date = Date().addingTimeInterval(secsOffset)
        let secs = Int64(date.timeIntervalSince1970)
        let millis = secs * 1000
        return fromUnixTime(millis)
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    public static let leapOffset: [Int] = [
        0, 31, 60, 91, 121, 152, 182,
        213, 244, 274, 305, 335, 366
    ]

    public static let nonLeapOffset: [Int] = [
        0, 31, 59, 90, 120, 151, 181,
        212, 243, 273, 304, 334, 365
    ]

    public static func daysSince2000(year: Int, month: Int, day: Int) -> Int {
        var result = 365 * (year - 2000)
        result += Int(ceil(Double(year - 2000) / 4.0))
        result -= Int(ceil(Double(year - 2000) / 100.0))
        result += Int(ceil(Double(year - 2000) / 400.0))
        if isLeapYear(year) {
            result += leapOffset[month - 1]
        } else {
            result += nonLeapOffset[month - 1]
        }
        result += (day - 1)
        return result
    }

    public func addingDays(_ days: Int) -> LocalDate {
        plus(days)
    }

    /// Converts to Foundation Date at UTC midnight for formatting.
    public func toUTCDate() -> Date {
        Date(timeIntervalSince1970: Double(unixTime) / 1000.0)
    }

    /// Converts from Foundation Date using UTC calendar day matching Loop's UTC day-index model.
    public static func fromDateUTC(_ date: Date) -> LocalDate {
        let millis = Int64(date.timeIntervalSince1970 * 1000.0)
        return fromUnixTime(millis)
    }
}

/// Global clock and first-weekday context matching `org.isoron.platform.time.getToday()`.
public enum DateContext {
    private static let lock = NSLock()
    private static var overrideToday: LocalDate?
    private static var overrideFirstWeekday: DayOfWeek?

    public static func getToday() -> LocalDate {
        lock.lock()
        defer { lock.unlock() }
        return overrideToday ?? LocalDate.today()
    }

    public static func setToday(_ date: LocalDate) {
        lock.lock()
        overrideToday = date
        lock.unlock()
    }

    public static func resetToday() {
        lock.lock()
        overrideToday = nil
        lock.unlock()
    }

    public static func getFirstWeekday() -> DayOfWeek {
        lock.lock()
        defer { lock.unlock() }
        if let week = overrideFirstWeekday {
            return week
        }
        let calendarFirst = Calendar.current.firstWeekday // 1=Sunday...7=Saturday
        return DayOfWeek(oneBased: calendarFirst)
    }

    public static func getFirstWeekdayNumberAccordingToLocale() -> Int {
        Calendar.current.firstWeekday
    }

    public static func setFirstWeekday(_ weekday: DayOfWeek) {
        lock.lock()
        overrideFirstWeekday = weekday
        lock.unlock()
    }

    public static func resetFirstWeekday() {
        lock.lock()
        overrideFirstWeekday = nil
        lock.unlock()
    }

    public static func weekdaySequence(firstWeekday: DayOfWeek) -> [DayOfWeek] {
        (0..<7).map { offset in
            DayOfWeek(daysSinceSunday: firstWeekday.daysSinceSunday + offset)
        }
    }

    public static func countWeekdayOccurrencesInMonth(startOfMonth: LocalDate) -> [Int] {
        let weekday = (startOfMonth.dayOfWeek.daysSinceSunday + 1) % 7
        var freq = Array(repeating: 0, count: 7)
        for day in weekday..<(weekday + startOfMonth.monthLength) {
            freq[day % 7] += 1
        }
        return freq
    }
}
