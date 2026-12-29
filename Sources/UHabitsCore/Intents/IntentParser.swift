// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.uhabits.android.intents.IntentParser` and `IntentFactory`.
/// Supports Loop Habit Tracker URI intents:
/// - `uhabits://view/habit?name=...`
/// - `uhabits://add/habit?name=...`
/// - `uhabits://toggle/habit?name=...`
/// - `uhabits://edit/habit?name=...`
public enum HabitIntentAction: Equatable, Sendable {
    case viewHabit(habitName: String)
    case addHabit(habitName: String, question: String?, colorIndex: Int?)
    case toggleHabit(habitName: String)
    case editHabit(habitName: String)
    case listHabits
    case settings
    case unknown

    public var schemeDescription: String {
        switch self {
        case .viewHabit(let name): return "view \(name)"
        case .addHabit(let name, _, _): return "add \(name)"
        case .toggleHabit(let name): return "toggle \(name)"
        case .editHabit(let name): return "edit \(name)"
        case .listHabits: return "list"
        case .settings: return "settings"
        case .unknown: return "unknown"
        }
    }
}

/// Pending scheduled intent matching `IntentScheduler`.
public struct ScheduledIntent: Equatable, Sendable {
    public let id: String
    public let action: HabitIntentAction
    public let hour: Int
    public let minute: Int
    public let repeatDaily: Bool

    public init(
        id: String,
        action: HabitIntentAction,
        hour: Int,
        minute: Int,
        repeatDaily: Bool = true
    ) {
        self.id = id
        self.action = action
        self.hour = hour
        self.minute = minute
        self.repeatDaily = repeatDaily
    }
}

public enum IntentParser {
    public static let scheme = "uhabits"

    /// Parses an `uhabits://` URL into a `HabitIntentAction`.
    public static func parse(_ url: URL) -> HabitIntentAction {
        guard url.scheme?.lowercased() == scheme else {
            return .unknown
        }
        let host = (url.host ?? "").lowercased()
        let pathParts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }.map { $0.lowercased() }
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []

        func queryValue(_ key: String) -> String? {
            queryItems.first { $0.name.lowercased() == key.lowercased() }?.value
        }

        let firstSegment = pathParts.first ?? ""
        let nameParam = queryValue("name") ?? queryValue("habit")
        let questionParam = queryValue("question")
        let colorParam = queryValue("color").flatMap { Int($0) }

        if host == "view" || firstSegment == "view" {
            if let name = nameParam, !name.isEmpty {
                return .viewHabit(habitName: name)
            }
        }
        if host == "add" || firstSegment == "add" {
            if let name = nameParam, !name.isEmpty {
                return .addHabit(habitName: name, question: questionParam, colorIndex: colorParam)
            }
        }
        if host == "toggle" || firstSegment == "toggle" {
            if let name = nameParam, !name.isEmpty {
                return .toggleHabit(habitName: name)
            }
        }
        if host == "edit" || firstSegment == "edit" {
            if let name = nameParam, !name.isEmpty {
                return .editHabit(habitName: name)
            }
        }
        if host == "list" || firstSegment == "list" || (host.isEmpty && firstSegment.isEmpty) {
            return .listHabits
        }
        if host == "settings" || firstSegment == "settings" {
            return .settings
        }
        return .unknown
    }

    /// Parses a raw URL string.
    public static func parse(_ string: String) -> HabitIntentAction {
        guard let url = URL(string: string) else { return .unknown }
        return parse(url)
    }

    /// Executes a parsed intent against the habit list and preferences.
    @discardableResult
    public static func execute(
        _ action: HabitIntentAction,
        habitList: HabitList,
        preferences: Preferences,
        commandRunner: CommandRunner,
        modelFactory: ModelFactory,
        today: LocalDate = DateContext.getToday()
    ) -> Habit? {
        switch action {
        case .viewHabit(let name), .editHabit(let name):
            return findHabit(named: name, in: habitList)
        case .addHabit(let name, let question, let colorIndex):
            if let existing = findHabit(named: name, in: habitList) {
                return existing
            }
            let habit = modelFactory.buildHabit()
            habit.name = name
            if let q = question { habit.question = q }
            let c = colorIndex ?? preferences.getDefaultHabitColor(fallback: 8)
            habit.color = PaletteColor(c)
            commandRunner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: habit))
            return habit
        case .toggleHabit(let name):
            guard let habit = findHabit(named: name, in: habitList), !habit.isNumerical else {
                return findHabit(named: name, in: habitList)
            }
            let entry = habit.computedEntries.get(today)
            let next = Entry.nextToggleValue(
                value: entry.value,
                isSkipEnabled: preferences.isSkipEnabled,
                areQuestionMarksEnabled: preferences.areQuestionMarksEnabled
            )
            commandRunner.run(CreateRepetitionCommand(
                habitList: habitList,
                habit: habit,
                timestamp: today,
                value: next,
                notes: entry.notes
            ))
            return habit
        case .listHabits, .settings, .unknown:
            return nil
        }
    }

    public static func findHabit(named name: String, in habitList: HabitList) -> Habit? {
        let target = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return habitList.allHabits().first {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target
        }
    }
}

/// Builder matching `IntentFactory` for constructing Loop URI intent strings.
public enum IntentFactory {
    public static func createViewHabitIntent(habitName: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = IntentParser.scheme
        comps.host = "view"
        comps.path = "/habit"
        comps.queryItems = [URLQueryItem(name: "name", value: habitName)]
        return comps.url
    }

    public static func createAddHabitIntent(habitName: String, question: String? = nil) -> URL? {
        var comps = URLComponents()
        comps.scheme = IntentParser.scheme
        comps.host = "add"
        comps.path = "/habit"
        var items = [URLQueryItem(name: "name", value: habitName)]
        if let q = question, !q.isEmpty {
            items.append(URLQueryItem(name: "question", value: q))
        }
        comps.queryItems = items
        return comps.url
    }

    public static func createToggleHabitIntent(habitName: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = IntentParser.scheme
        comps.host = "toggle"
        comps.path = "/habit"
        comps.queryItems = [URLQueryItem(name: "name", value: habitName)]
        return comps.url
    }

    public static func createListHabitsIntent() -> URL? {
        var comps = URLComponents()
        comps.scheme = IntentParser.scheme
        comps.host = "list"
        return comps.url
    }
}

/// In-memory scheduler for scheduled URI intents matching `IntentScheduler`.
public final class IntentScheduler {
    private var scheduled: [String: ScheduledIntent] = [:]
    private let lock = NSLock()

    public init() {}

    public func schedule(_ intent: ScheduledIntent) {
        lock.lock()
        scheduled[intent.id] = intent
        lock.unlock()
    }

    public func cancel(_ id: String) {
        lock.lock()
        scheduled.removeValue(forKey: id)
        lock.unlock()
    }

    public func cancelAll() {
        lock.lock()
        scheduled.removeAll()
        lock.unlock()
    }

    public func allScheduled() -> [ScheduledIntent] {
        lock.lock()
        defer { lock.unlock() }
        return scheduled.values.sorted { $0.id < $1.id }
    }
}
