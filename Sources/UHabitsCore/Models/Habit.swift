// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Lightweight observer matching `org.isoron.uhabits.core.models.ModelObservable`.
public final class ModelObservable {
    private var listeners: [() -> Void] = []
    private let lock = NSLock()

    public init() {}

    public func addListener(_ listener: @escaping () -> Void) {
        lock.lock()
        listeners.append(listener)
        lock.unlock()
    }

    public func notifyListeners() {
        lock.lock()
        let snapshot = listeners
        lock.unlock()
        for listener in snapshot {
            listener()
        }
    }
}

/// Exact port of `org.isoron.uhabits.core.models.Habit`.
public final class Habit {
    public var id: Int64?
    public var name: String
    public var description: String
    public var question: String
    public var category: String
    public var color: PaletteColor
    public var frequency: Frequency
    public var isArchived: Bool
    public var position: Int
    public var reminder: Reminder?
    public var targetType: NumericalHabitType
    public var targetValue: Double
    public var type: HabitType
    public var unit: String
    public var uuid: String

    public let computedEntries: EntryList
    public let originalEntries: EntryList
    public let scores: ScoreList
    public let streaks: StreakList
    public let observable: ModelObservable

    public init(
        id: Int64? = nil,
        name: String = "",
        description: String = "",
        question: String = "",
        category: String = "",
        color: PaletteColor = PaletteColor(8),
        frequency: Frequency = .daily,
        isArchived: Bool = false,
        position: Int = 0,
        reminder: Reminder? = nil,
        targetType: NumericalHabitType = .atLeast,
        targetValue: Double = 0.0,
        type: HabitType = .yesNo,
        unit: String = "",
        uuid: String? = nil,
        computedEntries: EntryList = EntryList(),
        originalEntries: EntryList = EntryList(),
        scores: ScoreList = ScoreList(),
        streaks: StreakList = StreakList()
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.question = question
        self.category = category
        self.color = color
        self.frequency = frequency
        self.isArchived = isArchived
        self.position = position
        self.reminder = reminder
        self.targetType = targetType
        self.targetValue = targetValue
        self.type = type
        self.unit = unit
        self.uuid = uuid ?? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        self.computedEntries = computedEntries
        self.originalEntries = originalEntries
        self.scores = scores
        self.streaks = streaks
        self.observable = ModelObservable()
    }

    public var isNumerical: Bool {
        type == .numerical
    }

    public var uriString: String {
        "content://org.isoron.uhabits/habit/\(id ?? 0)"
    }

    public func hasReminder() -> Bool {
        reminder != nil
    }

    public func isCompletedOn(_ date: LocalDate) -> Bool {
        computedEntries.get(date).completed
    }

    public func isCompletedToday() -> Bool {
        isCompletedOn(DateContext.getToday())
    }

    public func isEnteredToday() -> Bool {
        let today = DateContext.getToday()
        return computedEntries.get(today).value != Entry.unknown
    }

    public func recompute() {
        computedEntries.recomputeFrom(
            originalEntries: originalEntries,
            frequency: frequency,
            isNumerical: isNumerical
        )
        computedEntries.recomputeCompletion(
            frequency: frequency,
            isNumerical: isNumerical,
            targetType: targetType,
            targetValue: targetValue
        )

        let today = DateContext.getToday()
        let to = today.plus(30)
        let entries = computedEntries.getKnown()
        var from = entries.last?.date ?? today
        if from.isNewerThan(to) { from = to }

        scores.recompute(
            frequency: frequency,
            isNumerical: isNumerical,
            numericalHabitType: targetType,
            targetValue: targetValue,
            computedEntries: computedEntries,
            from: from,
            to: to
        )
        streaks.recompute(
            computedEntries: computedEntries,
            from: from,
            to: to,
            isNumerical: isNumerical,
            targetValue: targetValue,
            targetType: targetType
        )
    }

    public func copyFrom(_ other: Habit) {
        self.category = other.category
        self.color = other.color
        self.description = other.description
        self.frequency = other.frequency
        self.isArchived = other.isArchived
        self.name = other.name
        self.position = other.position
        self.question = other.question
        self.reminder = other.reminder
        self.targetType = other.targetType
        self.targetValue = other.targetValue
        self.type = other.type
        self.unit = other.unit
        self.uuid = other.uuid
    }

    public func snapshot() -> Habit {
        Habit(
            id: id,
            name: name,
            description: description,
            question: question,
            category: category,
            color: color,
            frequency: frequency,
            isArchived: isArchived,
            position: position,
            reminder: reminder,
            targetType: targetType,
            targetValue: targetValue,
            type: type,
            unit: unit,
            uuid: uuid
        )
    }

    /// Total manual completions (for overview card total count).
    public func totalManualCompletions() -> Int {
        originalEntries.getKnown().filter { $0.value == Entry.yesManual }.count
    }
}

public extension Habit {
    /// Convenience helper: total numeric sum in date range (in raw ×1000 fixed-point units).
    func totalSumInRange(from: LocalDate, to: LocalDate) -> Double {
        computedEntries.getByInterval(from: from, to: to).reduce(0.0) { acc, entry in
            if entry.value == Entry.skip { return acc }
            return acc + Double(max(0, entry.value)) / 1000.0
        }
    }

    /// Computes score percentage over the past `days` window (matching 0..100 percentage display).
    func averageScorePercentage(days: Int, reference: LocalDate? = nil) -> Double {
        let today = reference ?? DateContext.getToday()
        let from = today.minus(days)
        let list = scores.getByInterval(from: from, to: today)
        guard !list.isEmpty else { return 0.0 }
        let sum = list.reduce(0.0) { $0 + $1.value }
        return (sum / Double(list.count)) * 100.0
    }
}
