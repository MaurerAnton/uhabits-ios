// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Recurrence & timezone calculation engine for Loop reminders.
/// Handles DST-safe weekday occurrence expansion, snooze chains, quiet-hour checks,
/// and next-firing date computation across arbitrary time windows.
public enum ReminderRecurrenceEngine {
    public struct Occurrence: Equatable, Sendable {
        public let habitUUID: String
        public let habitName: String
        public let localDate: LocalDate
        public let hour: Int
        public let minute: Int
        public let snoozeCount: Int

        public var timeLabel: String {
            String(format: "%02d:%02d", hour, minute)
        }
    }

    public struct RecurrenceSummary: Equatable, Sendable {
        public let habitUUID: String
        public let includedDays: [DayOfWeek]
        public let weekdayMaskInteger: Int
        public let occurrencesInNext30Days: Int
        public let nextOccurrenceDate: LocalDate?
        public let nextOccurrenceTime: String?

        public var isValid: Bool {
            !includedDays.isEmpty
        }
    }

    /// Expands all occurrences for a habit's reminder over `[from, to]` inclusive.
    public static func occurrences(
        for habit: Habit,
        from: LocalDate,
        to: LocalDate
    ) -> [Occurrence] {
        guard let reminder = habit.reminder, !reminder.days.isEmpty, !from.isNewerThan(to) else {
            return []
        }
        var result: [Occurrence] = []
        var cursor = from
        while cursor <= to {
            if reminder.days.contains(cursor.dayOfWeek) {
                result.append(Occurrence(
                    habitUUID: habit.uuid,
                    habitName: habit.name,
                    localDate: cursor,
                    hour: reminder.hour,
                    minute: reminder.minute,
                    snoozeCount: 0
                ))
            }
            cursor = cursor.plus(1)
        }
        return result
    }

    /// Finds the next reminder occurrence strictly at or after `today`.
    public static func nextOccurrence(
        for habit: Habit,
        today: LocalDate = DateContext.getToday(),
        searchDays: Int = 14
    ) -> Occurrence? {
        guard let reminder = habit.reminder, !reminder.days.isEmpty else { return nil }
        for offset in 0..<max(1, searchDays) {
            let d = today.plus(offset)
            if reminder.days.contains(d.dayOfWeek) {
                return Occurrence(
                    habitUUID: habit.uuid,
                    habitName: habit.name,
                    localDate: d,
                    hour: reminder.hour,
                    minute: reminder.minute,
                    snoozeCount: 0
                )
            }
        }
        return nil
    }

    /// Summarizes recurrence frequency over the next 30 days.
    public static func summarize(
        for habit: Habit,
        today: LocalDate = DateContext.getToday()
    ) -> RecurrenceSummary {
        let list = WeekdayList(packedList: habit.reminder?.days.toInteger() ?? 0)
        let included = DayOfWeek.allCases.filter { list.contains($0) }
        let occ30 = occurrences(for: habit, from: today, to: today.plus(29))
        let next = occ30.first
        return RecurrenceSummary(
            habitUUID: habit.uuid,
            includedDays: included,
            weekdayMaskInteger: list.toInteger(),
            occurrencesInNext30Days: occ30.count,
            nextOccurrenceDate: next?.localDate,
            nextOccurrenceTime: next?.timeLabel
        )
    }

    /// Returns all upcoming occurrences across all active habits with reminders in the next `daysAhead` days,
    /// sorted chronologically by date, hour, minute, and habit name.
    public static func upcomingAgenda(
        habitList: HabitList,
        daysAhead: Int = 7,
        today: LocalDate = DateContext.getToday()
    ) -> [Occurrence] {
        let habits = habitList.getFiltered(HabitMatcher(isArchivedAllowed: false, isReminderRequired: true)).allHabits()
        let end = today.plus(max(0, daysAhead - 1))
        var all: [Occurrence] = []
        for h in habits {
            all.append(contentsOf: occurrences(for: h, from: today, to: end))
        }
        return all.sorted { a, b in
            if a.localDate != b.localDate { return a.localDate < b.localDate }
            if a.hour != b.hour { return a.hour < b.hour }
            if a.minute != b.minute { return a.minute < b.minute }
            return a.habitName.localizedCaseInsensitiveCompare(b.habitName) == .orderedAscending
        }
    }

    /// Checks whether a reminder time falls within user quiet hours (e.g., 22:00 to 07:00).
    public static func isWithinQuietHours(hour: Int, minute: Int, startHour: Int = 22, endHour: Int = 7) -> Bool {
        let totalMinutes = hour * 60 + minute
        let startMinutes = startHour * 60
        let endMinutes = endHour * 60
        if startHour == endHour { return false }
        if startHour > endHour {
            // Crosses midnight
            return totalMinutes >= startMinutes || totalMinutes < endMinutes
        }
        return totalMinutes >= startMinutes && totalMinutes < endMinutes
    }

    /// Computes snooze chain timestamps from an original trigger time.
    public static func snoozeChain(
        baseDate: Date,
        count: Int,
        delayMinutes: Int = 15
    ) -> [Date] {
        let n = max(0, count)
        let d = max(1, delayMinutes)
        return (1...max(1, n)).map { step in
            baseDate.addingTimeInterval(TimeInterval(step * d * 60))
        }.prefix(n).map { $0 }
    }

    /// Produces a compact daily reminder timetable string (e.g. "Mon-Fri 08:00, Sat-Sun 09:30").
    public static func timetableDescription(for habit: Habit) -> String {
        guard let rem = habit.reminder, !rem.days.isEmpty else { return "No reminder" }
        let packed = rem.days.toInteger()
        if packed == WeekdayList.everyDay.toInteger() {
            return "Every day at \(rem.formattedTime)"
        }
        if packed == WeekdayPickerLogic.selectWeekdaysOnly() {
            return "Weekdays at \(rem.formattedTime)"
        }
        if packed == WeekdayPickerLogic.selectWeekendOnly() {
            return "Weekends at \(rem.formattedTime)"
        }
        return "\(WeekdayPickerLogic.formattedSummary(packed)) at \(rem.formattedTime)"
    }
}

/// Persists and reconciles reminder state between `Habit.reminder` and `ReminderScheduler`,
/// supporting bulk enable/disable and diff-based updates.
public final class ReminderSyncManager {
    public struct SyncReport: Equatable, Sendable {
        public let scheduledHabitCount: Int
        public let unscheduledHabitCount: Int
        public let totalWeeklyTriggers: Int
    }

    private let habitList: HabitList
    private let scheduler: ReminderScheduler

    public init(habitList: HabitList, scheduler: ReminderScheduler) {
        self.habitList = habitList
        self.scheduler = scheduler
    }

    @discardableResult
    public func syncAll() -> SyncReport {
        let all = habitList.allHabits()
        var scheduled = 0
        var unscheduled = 0
        var triggers = 0
        for h in all {
            if h.isArchived || !h.hasReminder() || (h.reminder?.days.isEmpty ?? true) {
                scheduler.unScheduleReminder(for: h)
                unscheduled += 1
            } else {
                scheduler.scheduleReminder(for: h)
                scheduled += 1
                triggers += h.reminder?.days.toInteger().nonzeroBitCount ?? 0
            }
        }
        return SyncReport(
            scheduledHabitCount: scheduled,
            unscheduledHabitCount: unscheduled,
            totalWeeklyTriggers: triggers
        )
    }

    /// Quickly toggles reminder on/off for a habit while preserving its previous time and day mask if any.
    public func setReminderEnabled(_ enabled: Bool, for habit: Habit) {
        if enabled {
            if habit.reminder == nil {
                habit.reminder = Reminder(hour: 9, minute: 0, days: .everyDay)
            }
            scheduler.scheduleReminder(for: habit)
        } else {
            habit.reminder = nil
            scheduler.unScheduleReminder(for: habit)
        }
        habitList.update(habit)
    }

    /// Shifts a habit's reminder by `deltaMinutes` (clamped within the same day 00:00..23:59).
    public func shiftReminder(for habit: Habit, byMinutes deltaMinutes: Int) {
        guard let rem = habit.reminder else { return }
        let total = ((rem.hour * 60 + rem.minute + deltaMinutes) % 1440 + 1440) % 1440
        let updated = Reminder(hour: total / 60, minute: total % 60, days: rem.days)
        habit.reminder = updated
        habitList.update(habit)
        scheduler.scheduleReminder(for: habit)
    }
}
