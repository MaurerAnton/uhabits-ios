// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.platform.time.LocalDateFormatter` / `JavaLocalDateFormatter`.
public struct LocalDateFormatter: Sendable {
    public let locale: Locale

    public init(locale: Locale = Locale(identifier: "en_US_POSIX")) {
        self.locale = locale
    }

    public func shortenedMonthName(_ month: Int) -> String {
        let idx = min(12, max(1, month)) - 1
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return names[idx]
    }

    public func shortMonthName(_ date: LocalDate) -> String {
        shortenedMonthName(date.month)
    }

    public func longMonthName(_ date: LocalDate) -> String {
        let idx = min(12, max(1, date.month)) - 1
        let names = [
            "January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December"
        ]
        return names[idx]
    }

    public func shortWeekdayName(_ weekday: DayOfWeek) -> String {
        weekday.shortName
    }

    public func shortWeekdayName(_ date: LocalDate) -> String {
        date.dayOfWeek.shortName
    }

    public func narrowWeekdayName(_ weekday: DayOfWeek) -> String {
        weekday.narrowName
    }

    public func narrowWeekdayName(_ date: LocalDate) -> String {
        date.dayOfWeek.narrowName
    }

    public func longWeekdayName(_ weekday: DayOfWeek) -> String {
        weekday.fullName
    }

    public func longWeekdayName(_ date: LocalDate) -> String {
        date.dayOfWeek.fullName
    }

    public func shortWeekdayNames(firstWeekday: DayOfWeek) -> [String] {
        DateContext.weekdaySequence(firstWeekday: firstWeekday).map { shortWeekdayName($0) }
    }

    public func longWeekdayNames(firstWeekday: DayOfWeek) -> [String] {
        DateContext.weekdaySequence(firstWeekday: firstWeekday).map { longWeekdayName($0) }
    }

    /// Medium-formatted date string ("Jan 25, 2015").
    public func mediumFormat(_ date: LocalDate) -> String {
        "\(shortMonthName(date)) \(date.day), \(date.year)"
    }

    /// Relative label ("Today", "Yesterday", or medium date).
    public func relativeLabel(_ date: LocalDate, today: LocalDate = DateContext.getToday()) -> String {
        let diff = date.daysUntil(today)
        if diff == 0 { return "Today" }
        if diff == 1 { return "Yesterday" }
        if diff == -1 { return "Tomorrow" }
        return mediumFormat(date)
    }

    /// Quarter label ("Q1 2025").
    public func quarterLabel(_ date: LocalDate) -> String {
        let q = ((date.month - 1) / 3) + 1
        return "Q\(q) \(date.year)"
    }
}

/// Formats fixed-point numerical values (`value = storedInt / 1000`) matching Loop's `NumberFormatter`.
public enum QuantityFormatter {
    /// Formats a stored ×1000 fixed-point integer into a human-readable string.
    public static func format(rawValue: Int, unit: String = "") -> String {
        if rawValue == Entry.skip { return "SKIP" }
        if rawValue == Entry.unknown { return "—" }
        if rawValue == Entry.no { return "0" }
        if rawValue == Entry.yesManual || rawValue == Entry.yesAuto { return "YES" }

        let value = Double(rawValue) / 1000.0
        let num = formatDecimal(value)
        if unit.isEmpty { return num }
        return "\(num) \(unit)"
    }

    public static func formatDecimal(_ value: Double) -> String {
        let rounded = (value * 1000.0).rounded() / 1000.0
        if abs(rounded.rounded() - rounded) < 0.0005 {
            return String(format: "%.0f", rounded)
        }
        if abs((rounded * 10.0).rounded() - rounded * 10.0) < 0.0005 {
            return String(format: "%.1f", rounded)
        }
        if abs((rounded * 100.0).rounded() - rounded * 100.0) < 0.0005 {
            return String(format: "%.2f", rounded)
        }
        return String(format: "%.3f", rounded)
    }

    /// Compact Unicode-superscript number formatting matching `Double.toShortString()` in charts.
    public static func toShortString(_ value: Double) -> String {
        if value >= 1_000_000_000 {
            return compact(value / 1_000_000_000.0) + "B"
        }
        if value >= 1_000_000 {
            return compact(value / 1_000_000.0) + "M"
        }
        if value >= 10_000 {
            return compact(value / 1_000.0) + "k"
        }
        if value >= 1000 {
            return String(format: "%.1fk", value / 1000.0)
        }
        if abs(value.rounded() - value) < 0.05 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    private static func compact(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.05 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }

    /// Parses user text (comma or dot decimal) to fixed-point ×1000 int.
    public static func parseToRawInt(_ text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let d = Double(cleaned), d.isFinite else { return nil }
        return Int((d * 1000.0).rounded())
    }
}
