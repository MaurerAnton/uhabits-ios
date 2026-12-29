// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import UserNotifications

/// Notification request descriptor decoupled from UNUserNotificationCenter for testability.
public struct ScheduledReminderRequest: Hashable, Sendable {
    public let identifier: String
    public let habitId: Int64
    public let habitUUID: String
    public let habitName: String
    public let question: String
    public let hour: Int
    public let minute: Int
    public let weekday: Int // Calendar weekday: 1=Sunday..7=Saturday

    public init(
        identifier: String,
        habitId: Int64,
        habitUUID: String,
        habitName: String,
        question: String,
        hour: Int,
        minute: Int,
        weekday: Int
    ) {
        self.identifier = identifier
        self.habitId = habitId
        self.habitUUID = habitUUID
        self.habitName = habitName
        self.question = question
        self.hour = hour
        self.minute = minute
        self.weekday = weekday
    }

    public var bodyText: String {
        if !question.isEmpty {
            return question
        }
        return "Did you complete \(habitName) today?"
    }
}

/// Protocol matching `org.isoron.uhabits.core.reminders.ReminderScheduler`.
public protocol ReminderScheduler: AnyObject {
    func scheduleReminder(for habit: Habit)
    func unScheduleReminder(for habit: Habit)
    func rescheduleAllReminders(_ habitList: HabitList)
    func scheduledRequests() -> [ScheduledReminderRequest]
}

/// Deterministic in-memory reminder scheduler for unit testing.
public final class MemoryReminderScheduler: ReminderScheduler {
    private var requestsByHabitUUID: [String: [ScheduledReminderRequest]] = [:]
    private let lock = NSLock()

    public init() {}

    public func scheduleReminder(for habit: Habit) {
        guard let reminder = habit.reminder, !reminder.days.isEmpty else {
            unScheduleReminder(for: habit)
            return
        }
        let weekdays = reminder.activeCalendarWeekdays()
        var list: [ScheduledReminderRequest] = []
        for wd in weekdays {
            let identifier = "uhabits-reminder-\(habit.uuid)-\(wd)"
            list.append(ScheduledReminderRequest(
                identifier: identifier,
                habitId: habit.id ?? 0,
                habitUUID: habit.uuid,
                habitName: habit.name,
                question: habit.question,
                hour: reminder.hour,
                minute: reminder.minute,
                weekday: wd
            ))
        }
        lock.lock()
        requestsByHabitUUID[habit.uuid] = list
        lock.unlock()
    }

    public func unScheduleReminder(for habit: Habit) {
        lock.lock()
        requestsByHabitUUID.removeValue(forKey: habit.uuid)
        lock.unlock()
    }

    public func rescheduleAllReminders(_ habitList: HabitList) {
        lock.lock()
        requestsByHabitUUID.removeAll()
        lock.unlock()
        let all = habitList.getFiltered(.all).allHabits()
        for habit in all where habit.hasReminder() {
            scheduleReminder(for: habit)
        }
    }

    public func scheduledRequests() -> [ScheduledReminderRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requestsByHabitUUID.values.flatMap { $0 }.sorted { $0.identifier < $1.identifier }
    }
}

/// Real iOS local notification scheduler backed by `UNUserNotificationCenter`.
/// Registers actionable notification categories for `DONE` and `SNOOZE`.
public final class UserNotificationReminderScheduler: ReminderScheduler {
    public static let categoryIdentifier = "UHABITS_REMINDER"
    public static let doneActionIdentifier = "UHABITS_ACTION_DONE"
    public static let snoozeActionIdentifier = "UHABITS_ACTION_SNOOZE"

    private let center: UNUserNotificationCenter
    private let fallback = MemoryReminderScheduler()
    private let lock = NSLock()
    private var didRegisterCategories = false

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    public func registerCategories() {
        lock.lock()
        if didRegisterCategories {
            lock.unlock()
            return
        }
        didRegisterCategories = true
        lock.unlock()

        let done = UNNotificationAction(
            identifier: Self.doneActionIdentifier,
            title: "Mark Done",
            options: []
        )
        let snooze = UNNotificationAction(
            identifier: Self.snoozeActionIdentifier,
            title: "Snooze 15 minutes",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [done, snooze],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    public func requestAuthorizationIfNeeded(completion: ((Bool) -> Void)? = nil) {
        registerCategories()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            completion?(granted)
        }
    }

    public func scheduleReminder(for habit: Habit) {
        registerCategories()
        unScheduleReminder(for: habit)
        guard let reminder = habit.reminder, !reminder.days.isEmpty else { return }

        // Also maintain fallback state for immediate inspection
        fallback.scheduleReminder(for: habit)

        let content = UNMutableNotificationContent()
        content.title = habit.name
        content.body = habit.question.isEmpty ? "Did you complete \(habit.name) today?" : habit.question
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["habitUUID": habit.uuid, "habitId": habit.id ?? 0]

        var hour = reminder.hour
        var minute = reminder.minute
        if hour < 0 || hour > 23 { hour = 0 }
        if minute < 0 || minute > 59 { minute = 0 }

        for calendarWeekday in reminder.activeCalendarWeekdays() {
            var comps = DateComponents()
            comps.calendar = Calendar.current
            comps.weekday = calendarWeekday
            comps.hour = hour
            comps.minute = minute
            comps.second = 0

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            let identifier = "uhabits-reminder-\(habit.uuid)-\(calendarWeekday)"
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            center.add(request, withCompletionHandler: nil)
        }
    }

    public func unScheduleReminder(for habit: Habit) {
        fallback.unScheduleReminder(for: habit)
        let ids = (1...7).map { "uhabits-reminder-\(habit.uuid)-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    public func rescheduleAllReminders(_ habitList: HabitList) {
        registerCategories()
        center.removeAllPendingNotificationRequests()
        fallback.rescheduleAllReminders(habitList)
        let all = habitList.getFiltered(.all).allHabits()
        for habit in all where habit.hasReminder() {
            scheduleReminder(for: habit)
        }
    }

    public func scheduledRequests() -> [ScheduledReminderRequest] {
        fallback.scheduledRequests()
    }
}
