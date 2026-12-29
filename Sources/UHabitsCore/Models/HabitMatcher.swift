// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.models.HabitMatcher`.
public struct HabitMatcher: Hashable, Codable, Sendable {
    public var isArchivedAllowed: Bool
    public var isReminderRequired: Bool
    public var isCompletedAllowed: Bool
    public var isEnteredAllowed: Bool
    public var searchQuery: String

    public init(
        isArchivedAllowed: Bool = false,
        isReminderRequired: Bool = false,
        isCompletedAllowed: Bool = true,
        isEnteredAllowed: Bool = true,
        searchQuery: String = ""
    ) {
        self.isArchivedAllowed = isArchivedAllowed
        self.isReminderRequired = isReminderRequired
        self.isCompletedAllowed = isCompletedAllowed
        self.isEnteredAllowed = isEnteredAllowed
        self.searchQuery = searchQuery
    }

    public func matches(_ habit: Habit) -> Bool {
        if !isArchivedAllowed && habit.isArchived { return false }
        if isReminderRequired && !habit.hasReminder() { return false }
        if !isCompletedAllowed && habit.isCompletedToday() { return false }
        if !isEnteredAllowed && habit.isEnteredToday() { return false }
        if !searchQuery.isEmpty {
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                let inName = habit.name.localizedCaseInsensitiveContains(q)
                let inQuestion = habit.question.localizedCaseInsensitiveContains(q)
                let inDesc = habit.description.localizedCaseInsensitiveContains(q)
                if !inName && !inQuestion && !inDesc {
                    return false
                }
            }
        }
        return true
    }

    public static let withAlarm = HabitMatcher(isArchivedAllowed: true, isReminderRequired: true)
    public static let all = HabitMatcher(isArchivedAllowed: true)
}

/// Exception thrown when a habit id is not found, matching `HabitNotFoundException`.
public struct HabitNotFoundException: Error, LocalizedError, Sendable {
    public init() {}
    public var errorDescription: String? { "Habit not found" }
}
