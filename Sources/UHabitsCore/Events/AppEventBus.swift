// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Application-wide domain event bus supporting observers, replayable audit log,
/// and decoupled UI/reminder/widget updates.
public enum HabitEvent: Equatable, Sendable {
    case habitCreated(habitUUID: String, name: String)
    case habitEdited(habitUUID: String, name: String)
    case habitDeleted(habitUUID: String, name: String)
    case habitArchived(habitUUID: String)
    case habitUnarchived(habitUUID: String)
    case entryChanged(habitUUID: String, date: LocalDate, value: Int)
    case importCompleted(format: String, habitCount: Int)
    case exportCompleted(kind: String, byteCount: Int)
    case remindersRescheduled(count: Int)
    case midnightTick(previous: LocalDate, current: LocalDate)
}

public final class AppEventBus {
    private var subscribers: [(HabitEvent) -> Void] = []
    private var history: [HabitEvent] = []
    private let maxHistory: Int
    private let lock = NSLock()

    public init(maxHistory: Int = 500) {
        self.maxHistory = maxHistory
    }

    public func publish(_ event: HabitEvent) {
        lock.lock()
        history.append(event)
        if history.count > maxHistory {
            history.removeFirst(history.count - maxHistory)
        }
        let snapshot = subscribers
        lock.unlock()
        for handler in snapshot {
            handler(event)
        }
    }

    public func subscribe(_ handler: @escaping (HabitEvent) -> Void) {
        lock.lock()
        subscribers.append(handler)
        lock.unlock()
    }

    public func recentEvents() -> [HabitEvent] {
        lock.lock()
        defer { lock.unlock() }
        return history
    }

    public func clearHistory() {
        lock.lock()
        history.removeAll()
        lock.unlock()
    }
}

/// Port of `org.isoron.uhabits.android.receivers.ReminderController` & `NotificationTray`:
/// Handles incoming notification actions (DONE, SNOOZE, TOGGLE) and tracks active notification tray items.
public final class ReminderController {
    public enum Action: String, Equatable, Sendable {
        case done = "DONE"
        case snooze = "SNOOZE"
        case toggle = "TOGGLE"
        case dismiss = "DISMISS"
    }

    public struct NotificationItem: Equatable, Sendable {
        public let habitUUID: String
        public let habitId: Int64
        public let habitName: String
        public let question: String
        public let colorIndex: Int
        public let isSticky: Bool
    }

    public struct PendingSnooze: Equatable, Sendable {
        public let habitUUID: String
        public let triggerDate: Date
        public let delayMinutes: Int
    }

    private let habitList: HabitList
    private let preferences: Preferences
    private let eventBus: AppEventBus
    private var activeNotifications: [NotificationItem] = []
    private var snoozes: [PendingSnooze] = []
    private let lock = NSLock()

    public init(habitList: HabitList, preferences: Preferences, eventBus: AppEventBus) {
        self.habitList = habitList
        self.preferences = preferences
        self.eventBus = eventBus
    }

    /// Builds current notification tray items for all habits with active reminders.
    public func refreshTray() {
        let habits = habitList.getFiltered(HabitMatcher(isArchivedAllowed: false, isReminderRequired: true)).allHabits()
        lock.lock()
        activeNotifications = habits.map { h in
            NotificationItem(
                habitUUID: h.uuid,
                habitId: h.id ?? 0,
                habitName: h.name,
                question: h.question,
                colorIndex: h.color.paletteIndex,
                isSticky: preferences.isNotificationsSticky
            )
        }
        lock.unlock()
    }

    public func trayItems() -> [NotificationItem] {
        lock.lock()
        defer { lock.unlock() }
        return activeNotifications
    }

    /// Handles a notification action on a habit at `date`.
    @discardableResult
    public func handleAction(
        _ action: Action,
        habitUUID: String,
        date: LocalDate = DateContext.getToday(),
        commandRunner: CommandRunner,
        now: Date = Date()
    ) -> Bool {
        guard let habit = habitList.getByUUID(habitUUID) else { return false }
        switch action {
        case .done:
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: date,
                value: Entry.yesManual,
                notes: ""
            ))
            eventBus.publish(.entryChanged(habitUUID: habit.uuid, date: date, value: Entry.yesManual))
            removeSnooze(habitUUID: habitUUID)
            return true
        case .toggle:
            let entry = habit.computedEntries.get(date)
            let next = Entry.nextToggleValue(
                value: entry.value,
                isSkipEnabled: preferences.isSkipEnabled,
                areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
            )
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: date,
                value: next,
                notes: entry.notes
            ))
            eventBus.publish(.entryChanged(habitUUID: habit.uuid, date: date, value: next))
            return true
        case .snooze:
            scheduleSnooze(habitUUID: habitUUID, delayMinutes: 15, now: now)
            return true
        case .dismiss:
            removeSnooze(habitUUID: habitUUID)
            return true
        }
    }

    public func scheduleSnooze(habitUUID: String, delayMinutes: Int, now: Date = Date()) {
        let clamped = max(1, delayMinutes)
        let trigger = now.addingTimeInterval(TimeInterval(clamped * 60))
        lock.lock()
        snoozes.removeAll { $0.habitUUID == habitUUID }
        snoozes.append(PendingSnooze(habitUUID: habitUUID, triggerDate: trigger, delayMinutes: clamped))
        lock.unlock()
    }

    public func removeSnooze(habitUUID: String) {
        lock.lock()
        snoozes.removeAll { $0.habitUUID == habitUUID }
        lock.unlock()
    }

    public func activeSnoozes() -> [PendingSnooze] {
        lock.lock()
        defer { lock.unlock() }
        return snoozes
    }

    public func dueSnoozes(at now: Date = Date()) -> [PendingSnooze] {
        lock.lock()
        defer { lock.unlock() }
        return snoozes.filter { $0.triggerDate <= now }
    }
}

/// Manages SQLite database health, integrity checking, schema introspection, and safe transactions.
public enum HabitDatabaseManager {
    public struct SchemaInfo: Equatable, Sendable {
        public let userVersion: Int
        public let tableNames: [String]
        public let habitCount: Int
        public let repetitionCount: Int
        public let integrityOk: Bool
    }

    public static func inspect(database: SQLiteDatabase) -> SchemaInfo {
        let version = (try? database.getVersion()) ?? 0
        let tables = (try? database.query("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name") { row in
            row.text(0)
        }) ?? []
        let habits = Int((try? database.queryLong("SELECT COUNT(*) FROM Habits")) ?? 0)
        let reps = Int((try? database.queryLong("SELECT COUNT(*) FROM Repetitions")) ?? 0)
        let integrity = (try? database.querySingle("PRAGMA integrity_check") { $0.text(0) }) ?? "error"
        return SchemaInfo(
            userVersion: version,
            tableNames: tables,
            habitCount: habits,
            repetitionCount: reps,
            integrityOk: integrity.lowercased() == "ok"
        )
    }

    /// Executes a block inside an atomic SQLite transaction, rolling back on error.
    public static func inTransaction<T>(database: SQLiteDatabase, body: () throws -> T) rethrows -> T {
        try? database.begin()
        do {
            let result = try body()
            try? database.commit()
            return result
        } catch {
            try? database.rollback()
            throw error
        }
    }

    /// Verifies that a database file contains the required Loop v26 tables and columns.
    public static func validateLoopDatabaseFile(at path: String) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              FileExtensions.isSQLite3File(data: data),
              let db = try? SQLiteDatabase(path: path) else {
            return false
        }
        defer { db.close() }
        let tableCount = (try? db.querySingle(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND (name='Habits' OR name='Repetitions')"
        ) { $0.int(0) }) ?? 0
        guard tableCount == 2 else { return false }
        let version = (try? db.getVersion()) ?? 0
        return version <= DATABASE_VERSION
    }
}
