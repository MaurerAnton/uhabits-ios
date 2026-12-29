// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Comprehensive ViewModel for Create/Edit Habit screen (`EditHabitActivity`),
/// with validation, frequency preset/custom selection, reminder weekday mask, and live score preview.
public final class EditHabitViewModel {
    public enum Mode {
        case create
        case edit(habitId: Int64)
    }

    public enum ValidationError: Error, Equatable, Sendable {
        case emptyName
        case invalidFrequency
        case invalidTargetValue
        case emptyReminderDays
    }

    public var name: String = ""
    public var question: String = ""
    public var habitDescription: String = ""
    public var category: String = ""
    public var colorIndex: Int = 8
    public var habitType: HabitType = .yesNo
    public var unit: String = ""
    public var targetType: NumericalHabitType = .atLeast
    public var targetValue: Double = 1.0

    public var frequencyNumerator: Int = 1
    public var frequencyDenominator: Int = 1

    public var hasReminder: Bool = false
    public var reminderHour: Int = 8
    public var reminderMinute: Int = 0
    public var reminderDays: [Bool] = Array(repeating: true, count: 7)

    public let mode: Mode
    private let habitList: HabitList
    private let preferences: Preferences
    private let commandRunner: CommandRunner
    private let modelFactory: ModelFactory
    private let reminderScheduler: ReminderScheduler

    public init(
        mode: Mode,
        habitList: HabitList,
        preferences: Preferences,
        commandRunner: CommandRunner,
        modelFactory: ModelFactory,
        reminderScheduler: ReminderScheduler
    ) {
        self.mode = mode
        self.habitList = habitList
        self.preferences = preferences
        self.commandRunner = commandRunner
        self.modelFactory = modelFactory
        self.reminderScheduler = reminderScheduler

        switch mode {
        case .create:
            self.colorIndex = preferences.getDefaultHabitColor(fallback: 8)
        case .edit(let id):
            if let habit = habitList.getById(id) {
                load(from: habit)
            }
        }
    }

    public func load(from habit: Habit) {
        name = habit.name
        question = habit.question
        habitDescription = habit.description
        category = habit.category
        colorIndex = habit.color.paletteIndex
        habitType = habit.type
        unit = habit.unit
        targetType = habit.targetType
        targetValue = habit.isNumerical ? habit.targetValue : 1.0
        frequencyNumerator = habit.frequency.numerator
        frequencyDenominator = habit.frequency.denominator
        if let rem = habit.reminder {
            hasReminder = true
            reminderHour = rem.hour
            reminderMinute = rem.minute
            reminderDays = rem.days.toArray()
        } else {
            hasReminder = false
            reminderDays = Array(repeating: true, count: 7)
        }
    }

    public func applyPreset(_ preset: FrequencyPresets.Preset) {
        frequencyNumerator = preset.frequency.numerator
        frequencyDenominator = preset.frequency.denominator
    }

    public func setEveryNDays(_ n: Int) {
        let clamped = max(1, n)
        frequencyNumerator = 1
        frequencyDenominator = clamped
    }

    public func setTimesPerWeek(_ times: Int) {
        let clamped = min(6, max(1, times))
        frequencyNumerator = clamped
        frequencyDenominator = 7
    }

    public func setTimesPerMonth(_ times: Int) {
        let clamped = min(29, max(1, times))
        frequencyNumerator = clamped
        frequencyDenominator = clamped > 29 ? 31 : 30
    }

    public func setCustomFrequency(numerator: Int, denominator: Int) {
        let f = FrequencyPresets.validate(numerator: numerator, denominator: denominator)
        frequencyNumerator = f.numerator
        frequencyDenominator = f.denominator
    }

    public func toggleReminderDay(_ weekday: DayOfWeek) {
        reminderDays[weekday.daysSinceSunday].toggle()
    }

    public func setReminderTime(hour: Int, minute: Int) {
        reminderHour = ((hour % 24) + 24) % 24
        reminderMinute = min(59, max(0, minute))
    }

    public var resolvedFrequency: Frequency {
        FrequencyPresets.validate(numerator: frequencyNumerator, denominator: frequencyDenominator)
    }

    public var resolvedReminder: Reminder? {
        guard hasReminder else { return nil }
        let list = WeekdayList(reminderDays)
        if list.isEmpty { return nil }
        return Reminder(hour: reminderHour, minute: reminderMinute, days: list)
    }

    public func validate() -> [ValidationError] {
        var errors: [ValidationError] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(.emptyName)
        }
        if frequencyNumerator <= 0 || frequencyDenominator <= 0 || frequencyNumerator > frequencyDenominator {
            errors.append(.invalidFrequency)
        }
        if habitType == .numerical && (!targetValue.isFinite || targetValue < 0) {
            errors.append(.invalidTargetValue)
        }
        if hasReminder && WeekdayList(reminderDays).isEmpty {
            errors.append(.emptyReminderDays)
        }
        return errors
    }

    public var isValid: Bool {
        validate().isEmpty
    }

    public var suggestedColorIndex: Int {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return colorIndex }
        var hash: UInt64 = 5381
        for b in trimmed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(b)
        }
        return Int(hash % UInt64(PaletteColor.count))
    }

    /// Saves the habit; returns created/updated habit or nil if validation fails.
    @discardableResult
    public func save() -> Result<Habit, ValidationError> {
        let errors = validate()
        if let first = errors.first {
            return .failure(first)
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let freq = resolvedFrequency
        let rem = resolvedReminder

        switch mode {
        case .create:
            let h = modelFactory.buildHabit()
            h.name = trimmedName
            h.question = question.trimmingCharacters(in: .whitespacesAndNewlines)
            h.description = habitDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            h.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
            h.color = PaletteColor(colorIndex)
            h.frequency = freq
            h.type = habitType
            h.unit = habitType == .numerical ? unit.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            h.targetType = targetType
            h.targetValue = habitType == .numerical ? targetValue : 0.0
            h.reminder = rem
            commandRunner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: h))
            if rem != nil {
                reminderScheduler.scheduleReminder(for: h)
            } else {
                reminderScheduler.unScheduleReminder(for: h)
            }
            return .success(h)

        case .edit(let id):
            guard let existing = habitList.getById(id) else {
                return .failure(.emptyName)
            }
            let modified = existing.snapshot()
            modified.name = trimmedName
            modified.question = question.trimmingCharacters(in: .whitespacesAndNewlines)
            modified.description = habitDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            modified.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
            modified.color = PaletteColor(colorIndex)
            modified.frequency = freq
            modified.type = habitType
            modified.unit = habitType == .numerical ? unit.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            modified.targetType = targetType
            modified.targetValue = habitType == .numerical ? targetValue : 0.0
            modified.reminder = rem
            commandRunner.run(EditHabitCommand(habitList: habitList, habitId: id, modified: modified))
            if rem != nil {
                reminderScheduler.scheduleReminder(for: existing)
            } else {
                reminderScheduler.unScheduleReminder(for: existing)
            }
            return .success(existing)
        }
    }
}
