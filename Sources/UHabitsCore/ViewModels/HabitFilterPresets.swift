// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Smart filter presets and compound predicate builder for the iOS habit list.
public enum SmartFilterPreset: String, CaseIterable, Identifiable, Sendable {
    case allActive = "All Active"
    case incompleteToday = "Incomplete Today"
    case completedToday = "Completed Today"
    case highMomentum = "High Momentum (75%+)"
    case atRisk = "Needs Attention (<50%)"
    case numericalOnly = "Numerical Only"
    case booleanOnly = "Yes / No Only"
    case withReminders = "With Reminders"
    case archivedOnly = "Archived"

    public var id: String { rawValue }

    public var systemImageName: String {
        switch self {
        case .allActive: return "checklist"
        case .incompleteToday: return "circle.dashed"
        case .completedToday: return "checkmark.circle.fill"
        case .highMomentum: return "flame.fill"
        case .atRisk: return "exclamationmark.triangle.fill"
        case .numericalOnly: return "number.circle"
        case .booleanOnly: return "checkmark.square"
        case .withReminders: return "bell.fill"
        case .archivedOnly: return "archivebox.fill"
        }
    }

    public func matches(_ habit: Habit, today: LocalDate = DateContext.getToday()) -> Bool {
        let score = habit.scores[today].value
        switch self {
        case .allActive:
            return !habit.isArchived
        case .incompleteToday:
            return !habit.isArchived && !habit.isCompletedOn(today)
        case .completedToday:
            return !habit.isArchived && habit.isCompletedOn(today)
        case .highMomentum:
            return !habit.isArchived && score >= 0.75
        case .atRisk:
            return !habit.isArchived && score < 0.50 && !habit.originalEntries.getKnown().isEmpty
        case .numericalOnly:
            return !habit.isArchived && habit.isNumerical
        case .booleanOnly:
            return !habit.isArchived && !habit.isNumerical
        case .withReminders:
            return !habit.isArchived && habit.hasReminder()
        case .archivedOnly:
            return habit.isArchived
        }
    }
}

/// Composable predicate builder for combining presets, text search, categories, colors, tags, and score ranges.
public struct CompoundHabitFilter: Sendable {
    public var preset: SmartFilterPreset
    public var searchQuery: String
    public var categories: Set<String>
    public var colorIndices: Set<Int>
    public var includeWithNotesOnly: Bool
    public var minScore: Double?
    public var maxScore: Double?
    public var sortOrder: HabitOrder

    public init(
        preset: SmartFilterPreset = .allActive,
        searchQuery: String = "",
        categories: Set<String> = [],
        colorIndices: Set<Int> = [],
        includeWithNotesOnly: Bool = false,
        minScore: Double? = nil,
        maxScore: Double? = nil,
        sortOrder: HabitOrder = .byPosition
    ) {
        self.preset = preset
        self.searchQuery = searchQuery
        self.categories = categories
        self.colorIndices = colorIndices
        self.includeWithNotesOnly = includeWithNotesOnly
        self.minScore = minScore
        self.maxScore = maxScore
        self.sortOrder = sortOrder
    }

    public func apply(
        to habits: [Habit],
        today: LocalDate = DateContext.getToday()
    ) -> [Habit] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = habits.filter { habit in
            guard preset.matches(habit, today: today) else { return false }

            if !categories.isEmpty && !categories.contains(habit.category) {
                return false
            }
            if !colorIndices.isEmpty && !colorIndices.contains(habit.color.paletteIndex) {
                return false
            }
            if includeWithNotesOnly {
                let hasNote = habit.originalEntries.getKnown().contains { !$0.notes.isEmpty }
                if !hasNote { return false }
            }
            let score = habit.scores[today].value
            if let lo = minScore, score < lo { return false }
            if let hi = maxScore, score > hi { return false }
            if !query.isEmpty {
                let matchesText = habit.name.lowercased().contains(query)
                    || habit.question.lowercased().contains(query)
                    || habit.description.lowercased().contains(query)
                    || habit.category.lowercased().contains(query)
                    || habit.unit.lowercased().contains(query)
                if !matchesText { return false }
            }
            return true
        }

        return CompoundHabitFilter.sort(filtered, by: sortOrder, today: today)
    }

    /// Deterministic pure sorting helper independent of `MemoryHabitList`.
    public static func sort(
        _ habits: [Habit],
        by order: HabitOrder,
        today: LocalDate = DateContext.getToday()
    ) -> [Habit] {
        habits.sorted { a, b in
            switch order {
            case .byPosition:
                return a.position < b.position
            case .byNameAsc:
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case .byNameDesc:
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedDescending
            case .byColorAsc:
                return a.color.paletteIndex < b.color.paletteIndex
            case .byColorDesc:
                return a.color.paletteIndex > b.color.paletteIndex
            case .byScoreDesc:
                return a.scores[today].value > b.scores[today].value
            case .byScoreAsc:
                return a.scores[today].value < b.scores[today].value
            case .byStatusDesc:
                if a.isCompletedOn(today) != b.isCompletedOn(today) {
                    return a.isCompletedOn(today)
                }
                return a.scores[today].value > b.scores[today].value
            case .byStatusAsc:
                if a.isCompletedOn(today) != b.isCompletedOn(today) {
                    return !a.isCompletedOn(today)
                }
                return a.scores[today].value < b.scores[today].value
            }
        }
    }

    /// Summarizes counts per preset across the habit list.
    public static func presetCounts(
        habits: [Habit],
        today: LocalDate = DateContext.getToday()
    ) -> [(preset: SmartFilterPreset, count: Int)] {
        SmartFilterPreset.allCases.map { preset in
            let count = habits.filter { preset.matches($0, today: today) }.count
            return (preset, count)
        }
    }
}
