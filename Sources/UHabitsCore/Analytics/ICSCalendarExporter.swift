// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// RFC 5545 iCalendar exporter for Loop Habit Tracker habits and reminders.
/// Exports daily completions, habit metadata, and recurring VEVENT reminders with BYDAY rules.
public enum ICSCalendarExporter {
    public struct ExportOptions: Sendable {
        public var includeReminders: Bool
        public var includeCompletionEvents: Bool
        public var calendarName: String
        public var maxCompletionEventsPerHabit: Int
        public var timeZoneIdentifier: String

        public init(
            includeReminders: Bool = true,
            includeCompletionEvents: Bool = true,
            calendarName: String = "Loop Habit Tracker",
            maxCompletionEventsPerHabit: Int = 500,
            timeZoneIdentifier: String = "UTC"
        ) {
            self.includeReminders = includeReminders
            self.includeCompletionEvents = includeCompletionEvents
            self.calendarName = calendarName
            self.maxCompletionEventsPerHabit = maxCompletionEventsPerHabit
            self.timeZoneIdentifier = timeZoneIdentifier
        }
    }

    private static let icsDayCodes: [DayOfWeek: String] = [
        .sunday: "SU",
        .monday: "MO",
        .tuesday: "TU",
        .wednesday: "WE",
        .thursday: "TH",
        .friday: "FR",
        .saturday: "SA"
    ]

    /// Generates an RFC 5545 calendar string for the given habits.
    public static func exportICS(
        habits: [Habit],
        options: ExportOptions = ExportOptions(),
        today: LocalDate = DateContext.getToday()
    ) -> String {
        var lines: [String] = []
        lines.append("BEGIN:VCALENDAR")
        lines.append("VERSION:2.0")
        lines.append("PRODID:-//MaurerAnton//Loop Habit Tracker iOS//EN")
        lines.append("CALSCALE:GREGORIAN")
        lines.append("METHOD:PUBLISH")
        lines.append("X-WR-CALNAME:\(escapeICSText(options.calendarName))")
        lines.append("X-WR-TIMEZONE:\(options.timeZoneIdentifier)")

        let stamp = icsStamp(today: today)

        if options.includeReminders {
            for habit in habits {
                guard let reminder = habit.reminder, !reminder.days.isEmpty else { continue }
                let byday = bydayString(reminder.days)
                guard !byday.isEmpty else { continue }
                lines.append("BEGIN:VEVENT")
                lines.append("UID:reminder-\(habit.uuid)@uhabits.ios")
                lines.append("DTSTAMP:\(stamp)")
                lines.append("DTSTART;TZID=\(options.timeZoneIdentifier):\(icsDateTime(today: today, hour: reminder.hour, minute: reminder.minute, dateOnly: true))")
                lines.append("RRULE:FREQ=WEEKLY;BYDAY=\(byday)")
                lines.append("SUMMARY:\(escapeICSText(habit.name))")
                let desc = habit.question.isEmpty ? habit.frequency.formattedDescription() : habit.question
                lines.append("DESCRIPTION:\(escapeICSText(desc))")
                lines.append("CATEGORIES:\(escapeICSText(habit.category.isEmpty ? "Habit" : habit.category))")
                lines.append("END:VEVENT")
            }
        }

        if options.includeCompletionEvents {
            for habit in habits {
                let completed = habit.originalEntries.getKnown()
                    .filter { $0.value == Entry.yesManual }
                    .prefix(options.maxCompletionEventsPerHabit)
                for entry in completed {
                    lines.append("BEGIN:VEVENT")
                    lines.append("UID:done-\(habit.uuid)-\(entry.date.daysSince2000)@uhabits.ios")
                    lines.append("DTSTAMP:\(stamp)")
                    lines.append("DTSTART;VALUE=DATE:\(icsDate(entry.date))")
                    lines.append("DTEND;VALUE=DATE:\(icsDate(entry.date.plus(1)))")
                    lines.append("SUMMARY:\(escapeICSText("\(habit.name) ✓"))")
                    if !entry.notes.isEmpty {
                        lines.append("DESCRIPTION:\(escapeICSText(entry.notes))")
                    }
                    lines.append("CATEGORIES:\(escapeICSText(habit.category.isEmpty ? "Habit" : habit.category))")
                    lines.append("END:VEVENT")
                }
            }
        }

        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func bydayString(_ weekdays: WeekdayList) -> String {
        var codes: [String] = []
        for day in DayOfWeek.allCases {
            if weekdays.contains(day), let code = icsDayCodes[day] {
                codes.append(code)
            }
        }
        return codes.joined(separator: ",")
    }

    public static func icsDate(_ date: LocalDate) -> String {
        String(format: "%04d%02d%02d", date.year, date.month, date.day)
    }

    public static func icsDateTime(
        today: LocalDate,
        hour: Int,
        minute: Int,
        dateOnly: Bool = false
    ) -> String {
        if dateOnly {
            return String(format: "%04d%02d%02dT%02d%02d00", today.year, today.month, today.day, hour, minute)
        }
        return String(format: "%04d%02d%02dT%02d%02d00Z", today.year, today.month, today.day, hour, minute)
    }

    private static func icsStamp(today: LocalDate) -> String {
        String(format: "%04d%02d%02dT120000Z", today.year, today.month, today.day)
    }

    private static func escapeICSText(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

/// Generates ATOM/RSS-like plain feed summary for sharing a habit streak milestone.
public enum MilestoneShareFormatter {
    public static func formatStreakShareText(
        habitName: String,
        streakLength: Int,
        scorePercent: Int,
        includeEmoji: Bool = true
    ) -> String {
        let badge: String
        switch streakLength {
        case 365...: badge = "Year Legend"
        case 180..<365: badge = "Half-Year Hero"
        case 90..<180: badge = "Quarter Champion"
        case 30..<90: badge = "Monthly Master"
        case 14..<30: badge = "Two-Week Titan"
        case 7..<14: badge = "Week Warrior"
        default: badge = "Getting Started"
        }
        let prefix = includeEmoji ? "🔥 " : ""
        return "\(prefix)I'm on a \(streakLength)-day streak with \"\(habitName)\" on Loop Habit Tracker! Habit score: \(scorePercent)% (\(badge))."
    }

    public static func badgeName(forStreak days: Int) -> String {
        switch days {
        case 365...: return "Year Legend"
        case 180..<365: return "Half-Year Hero"
        case 90..<180: return "Quarter Champion"
        case 30..<90: return "Monthly Master"
        case 14..<30: return "Two-Week Titan"
        case 7..<14: return "Week Warrior"
        case 3..<7: return "Three-Day Spark"
        case 1..<3: return "First Step"
        default: return "New Habit"
        }
    }
}
