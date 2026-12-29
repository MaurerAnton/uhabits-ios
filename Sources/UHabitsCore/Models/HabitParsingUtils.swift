// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Utilities for parsing, validating, and formatting user-facing text inputs on iOS:
/// frequencies, quantities, durations, dates, colors, weekdays, and emoji icons.
public enum HabitParsingUtils {
    /// Parses a decimal string (accepting `.` or `,` separators) to finite Double, or nil.
    public static func parseDouble(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Double(cleaned), value.isFinite else {
            return nil
        }
        return value
    }

    /// Clamps a numerical target value to non-negative finite bounds.
    public static func sanitizeTargetValue(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return max(0.0, value)
    }

    /// Converts a Double quantity to Loop's ×1000 fixed-point integer representation.
    public static func toRawFixedPoint(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let scaled = (max(0.0, value) * 1000.0).rounded()
        return min(Int(Int32.max), Int(scaled))
    }

    /// Converts a Loop ×1000 fixed-point integer to Double, returning nil for non-positive or sentinel values.
    public static func fromRawFixedPoint(_ raw: Int) -> Double? {
        if raw <= 0 || raw == Entry.skip || raw == Entry.yesManual || raw == Entry.yesAuto || raw == Entry.no {
            return nil
        }
        return Double(raw) / 1000.0
    }

    /// Parses human-readable frequency input:
    /// - "daily", "every day" -> 1/1
    /// - "every 3 days" -> 1/3
    /// - "3 times per week" -> 3/7
    /// - "2 times per month" -> 2/30
    /// - "2/5" -> 2/5
    public static func parseFrequency(_ text: String) -> Frequency? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if lower == "daily" || lower == "every day" || lower == "everyday" {
            return .daily
        }
        if let slashIdx = lower.firstIndex(of: "/") {
            let lhs = lower[..<slashIdx].trimmingCharacters(in: .whitespaces)
            let rhs = lower[lower.index(after: slashIdx)...].trimmingCharacters(in: .whitespaces)
            if let n = Int(lhs), let d = Int(rhs), n > 0, d > 0, n <= d {
                return Frequency(n, d)
            }
        }
        // Match "every X days"
        if lower.hasPrefix("every ") && lower.hasSuffix(" days") {
            let mid = lower.dropFirst("every ".count).dropLast(" days".count)
            if let n = Int(mid), n >= 1 {
                return Frequency(1, n)
            }
        }
        // Match "X times per week"
        if lower.hasSuffix(" per week") || lower.hasSuffix(" times per week") || lower.hasSuffix("x/week") {
            let numPart = lower.replacingOccurrences(of: " times per week", with: "")
                .replacingOccurrences(of: " per week", with: "")
                .replacingOccurrences(of: "x/week", with: "")
                .trimmingCharacters(in: .whitespaces)
            if let n = Int(numPart), n >= 1 && n <= 6 {
                return Frequency(n, 7)
            }
        }
        // Match "X times per month"
        if lower.hasSuffix(" per month") || lower.hasSuffix(" times per month") || lower.hasSuffix("x/month") {
            let numPart = lower.replacingOccurrences(of: " times per month", with: "")
                .replacingOccurrences(of: " per month", with: "")
                .replacingOccurrences(of: "x/month", with: "")
                .trimmingCharacters(in: .whitespaces)
            if let n = Int(numPart), n >= 1 && n <= 31 {
                return Frequency(n, n > 29 ? 31 : 30)
            }
        }
        return nil
    }

    /// Parses comma/space-separated weekday abbreviations ("Mon,Wed,Fri" or "MWF") to a `WeekdayList`.
    public static func parseWeekdays(_ text: String) -> WeekdayList {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "every day", with: "sun,mon,tue,wed,thu,fri,sat")
            .replacingOccurrences(of: "weekdays", with: "mon,tue,wed,thu,fri")
            .replacingOccurrences(of: "weekends", with: "sat,sun")

        let tokens = normalized
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: " ", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var flags = [Bool](repeating: false, count: 7)
        for token in tokens {
            switch token {
            case "sun", "sunday", "su", "s": flags[0] = true
            case "mon", "monday", "mo", "m": flags[1] = true
            case "tue", "tues", "tuesday", "tu", "t": flags[2] = true
            case "wed", "wednesday", "we", "w": flags[3] = true
            case "thu", "thur", "thurs", "thursday", "th", "th": flags[4] = true
            case "fri", "friday", "fr", "f": flags[5] = true
            case "sat", "saturday", "sa": flags[6] = true
            default: break
            }
        }
        return WeekdayList(flags)
    }

    /// Parses HH:MM (24-hour or AM/PM) string into `(hour, minute)`.
    public static func parseTimeOfDay(_ text: String) -> (hour: Int, minute: Int)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isPM = trimmed.hasSuffix("PM")
        let isAM = trimmed.hasSuffix("AM")
        let core = trimmed
            .replacingOccurrences(of: "AM", with: "")
            .replacingOccurrences(of: "PM", with: "")
            .trimmingCharacters(in: .whitespaces)
        let parts = core.split(separator: ":")
        guard parts.count == 2,
              let rawH = Int(parts[0]),
              let rawM = Int(parts[1]),
              rawM >= 0 && rawM <= 59 else {
            return nil
        }
        if isAM || isPM {
            guard rawH >= 1 && rawH <= 12 else { return nil }
            var h24 = rawH % 12
            if isPM { h24 += 12 }
            return (h24, rawM)
        }
        guard rawH >= 0 && rawH <= 23 else { return nil }
        return (rawH, rawM)
    }

    /// Parses a hex color string (`#RRGGBB` or `RRGGBB`) into a valid `PaletteColor`.
    public static func parsePaletteColor(hex: String) -> PaletteColor? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return nil }
        return PaletteColor(ColorPickerEngine.nearestPaletteIndex(to: ColorModel(argb: val), isDark: false))
    }

    /// Maps a Loop CSV hex string directly to its exact `PaletteColor` index if present.
    public static func exactPaletteColor(csvHex: String) -> PaletteColor? {
        let target = csvHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let idx = PaletteColor.csvColors.firstIndex(where: { $0.uppercased() == target }) {
            return PaletteColor(idx)
        }
        return nil
    }

    /// Truncates and normalizes a habit name for display and list consistency.
    public static func sanitizeHabitName(_ raw: String, maxLength: Int = 120) -> String {
        let collapsed = raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(collapsed.prefix(maxLength))
    }

    /// Sanitizes a habit name into a safe cross-platform filename stem (matching upstream exporter).
    public static func sanitizeFilenameStem(_ name: String) -> String {
        let filtered = name.unicodeScalars.filter { scalar in
            let v = scalar.value
            return (v >= 48 && v <= 57) ||
                   (v >= 65 && v <= 90) ||
                   (v >= 97 && v <= 122) ||
                   v == 32 || v == 46 || v == 95 || v == 45
        }
        return String(String.UnicodeScalarView(filtered)).trimmingCharacters(in: .whitespaces).prefix(100).description
    }

    /// Parses flexible date input ("2025-03-15", "03/15/2025", "15/03/2025").
    public static func parseFlexibleDate(_ raw: String) -> LocalDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("-") {
            let parts = trimmed.split(separator: "-")
            guard parts.count == 3,
                  let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
                  m >= 1 && m <= 12, d >= 1 && d <= 31 else { return nil }
            return LocalDate(year: y, month: m, day: d)
        }
        if trimmed.contains("/") {
            let parts = trimmed.split(separator: "/")
            guard parts.count == 3,
                  let a = Int(parts[0]), let b = Int(parts[1]), let y = Int(parts[2]) else { return nil }
            if a >= 1 && a <= 12 && b >= 1 && b <= 31 {
                return LocalDate(year: y, month: a, day: b)
            }
            if b >= 1 && b <= 12 && a >= 1 && a <= 31 {
                return LocalDate(year: y, month: b, day: a)
            }
        }
        return nil
    }

    /// Parses a JSON object of preferences/backup metadata safely returning nil on malformed input.
    public static func parseJSONDictionary(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Validates user-entered numerical habit definition before saving.
    public static func validateNumericalHabit(unit: String, targetValue: Double) -> [String] {
        var issues: [String] = []
        if targetValue < 0 || !targetValue.isFinite {
            issues.append("Target value must be a non-negative finite number")
        }
        if unit.count > 24 {
            issues.append("Unit should be concise (24 characters or fewer)")
        }
        return issues
    }

    /// Validates reminder values.
    public static func validateReminder(hour: Int, minute: Int, days: WeekdayList) -> [String] {
        var issues: [String] = []
        if hour < 0 || hour > 23 {
            issues.append("Hour must be between 0 and 23")
        }
        if minute < 0 || minute > 59 {
            issues.append("Minute must be between 0 and 59")
        }
        if days.isEmpty {
            issues.append("Select at least one weekday")
        }
        return issues
    }
}
