// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `IntroActivity` step model and first-run state management.
public struct IntroStep: Equatable, Sendable {
    public let id: Int
    public let title: String
    public let subtitle: String
    public let systemImageName: String
    public let accentPaletteIndex: Int

    public init(id: Int, title: String, subtitle: String, systemImageName: String, accentPaletteIndex: Int) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImageName = systemImageName
        self.accentPaletteIndex = accentPaletteIndex
    }
}

public enum IntroFlow {
    public static let steps: [IntroStep] = [
        IntroStep(
            id: 0,
            title: "Welcome to Loop Habit Tracker",
            subtitle: "Build lasting routines with scientific habit strength scoring, visual heatmaps, and flexible schedules.",
            systemImageName: "checkmark.circle.fill",
            accentPaletteIndex: 8
        ),
        IntroStep(
            id: 1,
            title: "Track Boolean & Numerical Habits",
            subtitle: "Check off daily habits with one tap, skip days that do not apply, or record measurable values with targets and units.",
            systemImageName: "chart.bar.fill",
            accentPaletteIndex: 11
        ),
        IntroStep(
            id: 2,
            title: "Understand Your Score & Streaks",
            subtitle: "Loop calculates an exponential moving average score so consistent habits reach 100% while partial completion stays accurate.",
            systemImageName: "flame.fill",
            accentPaletteIndex: 1
        ),
        IntroStep(
            id: 3,
            title: "100% Private & Offline",
            subtitle: "Your data stays on your device in a Loop-compatible SQLite database. Export or import backups anytime.",
            systemImageName: "lock.shield.fill",
            accentPaletteIndex: 14
        )
    ]

    public static let totalSteps: Int { steps.count }

    public static func step(at index: Int) -> IntroStep {
        let clamped = min(max(0, index), steps.count - 1)
        return steps[clamped]
    }

    public static func isLastStep(_ index: Int) -> Bool {
        index >= steps.count - 1
    }

    public static func nextIndex(current: Int) -> Int {
        min(steps.count - 1, max(0, current) + 1)
    }

    public static func previousIndex(current: Int) -> Int {
        max(0, current - 1)
    }
}

/// Port of Loop's starter habit templates & sample guides.
public struct HabitTemplate: Equatable, Sendable {
    public let name: String
    public let question: String
    public let description: String
    public let category: String
    public let colorIndex: Int
    public let type: HabitType
    public let frequency: Frequency
    public let unit: String
    public let targetType: NumericalHabitType
    public let targetValue: Double

    public init(
        name: String,
        question: String,
        description: String,
        category: String,
        colorIndex: Int,
        type: HabitType = .yesNo,
        frequency: Frequency = .daily,
        unit: String = "",
        targetType: NumericalHabitType = .atLeast,
        targetValue: Double = 0.0
    ) {
        self.name = name
        self.question = question
        self.description = description
        self.category = category
        self.colorIndex = colorIndex
        self.type = type
        self.frequency = frequency
        self.unit = unit
        self.targetType = targetType
        self.targetValue = targetValue
    }

    public func instantiate(using factory: ModelFactory) -> Habit {
        let h = factory.buildHabit()
        h.name = name
        h.question = question
        h.description = description
        h.category = category
        h.color = PaletteColor(colorIndex)
        h.type = type
        h.frequency = frequency
        h.unit = unit
        h.targetType = targetType
        h.targetValue = targetValue
        return h
    }
}

public enum StarterHabitTemplates {
    public static let all: [HabitTemplate] = [
        HabitTemplate(
            name: "Drink water",
            question: "Did you drink enough water today?",
            description: "Stay hydrated throughout the day.",
            category: "Health",
            colorIndex: 9,
            type: .numerical,
            frequency: .daily,
            unit: "L",
            targetType: .atLeast,
            targetValue: 2.0
        ),
        HabitTemplate(
            name: "Meditate",
            question: "Did you meditate today?",
            description: "Short daily mindfulness practice.",
            category: "Wellness",
            colorIndex: 8,
            type: .yesNo,
            frequency: .daily
        ),
        HabitTemplate(
            name: "Exercise",
            question: "Did you exercise for at least 20 minutes?",
            description: "Any movement counts.",
            category: "Health",
            colorIndex: 1,
            type: .yesNo,
            frequency: .threeTimesPerWeek
        ),
        HabitTemplate(
            name: "Read",
            question: "Did you read 20 pages?",
            description: "Daily reading habit.",
            category: "Learning",
            colorIndex: 11,
            type: .numerical,
            frequency: .daily,
            unit: "pages",
            targetType: .atLeast,
            targetValue: 20.0
        ),
        HabitTemplate(
            name: "Wake up early",
            question: "Did you wake up before 7am?",
            description: "Build a consistent morning routine.",
            category: "Lifestyle",
            colorIndex: 3,
            type: .yesNo,
            frequency: .daily
        ),
        HabitTemplate(
            name: "No added sugar",
            question: "Did you avoid added sugar today?",
            description: "Track clean eating days.",
            category: "Health",
            colorIndex: 7,
            type: .yesNo,
            frequency: .daily
        ),
        HabitTemplate(
            name: "Save money",
            question: "Did you avoid unnecessary purchases today?",
            description: "Spend consciously.",
            category: "Finance",
            colorIndex: 6,
            type: .yesNo,
            frequency: .twoTimesPerWeek
        ),
        HabitTemplate(
            name: "Sleep on time",
            question: "Did you go to bed before 11pm?",
            description: "Protect restful sleep.",
            category: "Wellness",
            colorIndex: 13,
            type: .yesNo,
            frequency: .daily
        )
    ]
}
