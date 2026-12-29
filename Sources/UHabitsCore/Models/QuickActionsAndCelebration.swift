// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Defines iOS Home Screen Quick Actions and Siri / App Shortcut deep links
/// mirroring Loop Habit Tracker's launcher shortcuts and widget intents.
public struct QuickActionShortcut: Equatable, Codable, Sendable {
    public let type: String
    public let title: String
    public let subtitle: String
    public let systemImageName: String
    public let urlString: String

    public init(type: String, title: String, subtitle: String, systemImageName: String, urlString: String) {
        self.type = type
        self.title = title
        self.subtitle = subtitle
        self.systemImageName = systemImageName
        self.urlString = urlString
    }
}

public enum QuickActionRegistry {
    public static let shortcuts: [QuickActionShortcut] = [
        QuickActionShortcut(
            type: "com.maureranton.uhabits.new_habit",
            title: "New Habit",
            subtitle: "Create a new habit",
            systemImageName: "plus.circle",
            urlString: "uhabits://add/habit"
        ),
        QuickActionShortcut(
            type: "com.maureranton.uhabits.list_habits",
            title: "My Habits",
            subtitle: "Open habit list",
            systemImageName: "checklist",
            urlString: "uhabits://list"
        ),
        QuickActionShortcut(
            type: "com.maureranton.uhabits.analytics",
            title: "Analytics",
            subtitle: "View score rankings & insights",
            systemImageName: "chart.xyaxis.line",
            urlString: "uhabits://analytics"
        ),
        QuickActionShortcut(
            type: "com.maureranton.uhabits.settings",
            title: "Settings",
            subtitle: "App preferences & backup",
            systemImageName: "gearshape",
            urlString: "uhabits://settings"
        )
    ]

    /// Resolves a shortcut type identifier to its URI action.
    public static func resolve(type: String) -> HabitIntentAction {
        guard let match = shortcuts.first(where: { $0.type == type }) else {
            return .unknown
        }
        if match.urlString == "uhabits://add/habit" {
            return .addHabit(habitName: "", question: nil, colorIndex: nil)
        }
        return IntentParser.parse(match.urlString)
    }

    /// Generates dynamic toggle shortcuts for the top 4 active habits.
    public static func dynamicToggleShortcuts(
        habitList: HabitList,
        limit: Int = 4
    ) -> [QuickActionShortcut] {
        let active = habitList.getFiltered(HabitMatcher(isArchivedAllowed: false)).allHabits()
        return active.prefix(limit).map { habit in
            QuickActionShortcut(
                type: "com.maureranton.uhabits.toggle.\(habit.uuid)",
                title: "Toggle \(habit.name)",
                subtitle: "Mark \(habit.name) done today",
                systemImageName: habit.isNumerical ? "number" : "checkmark.circle",
                urlString: IntentFactory.createToggleHabitIntent(habitName: habit.name)?.absoluteString
                    ?? "uhabits://toggle/habit?name=\(habit.name)"
            )
        }
    }
}

/// Confetti and tactile feedback coordinator mirroring Loop's `isConfettiAnimationDisabled` preference.
public struct CelebrationEffectState: Equatable, Sendable {
    public let isActive: Bool
    public let particleCount: Int
    public let colorIndices: [Int]
    public let durationSeconds: Double

    public static let inactive = CelebrationEffectState(
        isActive: false,
        particleCount: 0,
        colorIndices: [],
        durationSeconds: 0.0
    )

    public static func build(
        isDisabled: Bool,
        habitColor: PaletteColor,
        milestoneReached: Int?
    ) -> CelebrationEffectState {
        guard !isDisabled, let milestone = milestoneReached else {
            return .inactive
        }
        let count: Int
        switch milestone {
        case 365...: count = 80
        case 30...: count = 55
        case 7...: count = 35
        default: count = 20
        }
        let adjacent = [
            habitColor.paletteIndex,
            (habitColor.paletteIndex + 3) % PaletteColor.count,
            (habitColor.paletteIndex + 6) % PaletteColor.count,
            (habitColor.paletteIndex + 9) % PaletteColor.count
        ]
        return CelebrationEffectState(
            isActive: true,
            particleCount: count,
            colorIndices: adjacent,
            durationSeconds: 1.4
        )
    }
}

/// Deterministic confetti particle geometry for SwiftUI Canvas rendering.
public struct ConfettiParticle: Equatable, Sendable {
    public let id: Int
    public let startXFraction: Double
    public let startYFraction: Double
    public let velocityX: Double
    public let velocityY: Double
    public let rotationSpeed: Double
    public let size: Double
    public let colorIndex: Int
}

public enum ConfettiGenerator {
    public static func generate(
        state: CelebrationEffectState,
        seed: UInt64 = 12345
    ) -> [ConfettiParticle] {
        guard state.isActive, state.particleCount > 0, !state.colorIndices.isEmpty else {
            return []
        }
        var rng = SeededGaussianRNG(seed: seed)
        var particles: [ConfettiParticle] = []
        particles.reserveCapacity(state.particleCount)
        for i in 0..<state.particleCount {
            let color = state.colorIndices[i % state.colorIndices.count]
            particles.append(ConfettiParticle(
                id: i,
                startXFraction: 0.5 + (rng.nextUniform() - 0.5) * 0.2,
                startYFraction: 0.45 + (rng.nextUniform() - 0.5) * 0.15,
                velocityX: (rng.nextUniform() - 0.5) * 1.8,
                velocityY: -(0.7 + rng.nextUniform() * 1.1),
                rotationSpeed: (rng.nextUniform() - 0.5) * 12.0,
                size: 5.0 + rng.nextUniform() * 6.0,
                colorIndex: color
            ))
        }
        return particles
    }

    /// Advances particle position at normalized time `t` in `[0, 1]` with gravity and drag.
    public static func position(atNormalizedTime t: Double, particle: ConfettiParticle) -> (x: Double, y: Double) {
        let clamped = min(1.0, max(0.0, t))
        let x = particle.startXFraction + particle.velocityX * clamped * 0.45
        let y = particle.startYFraction + particle.velocityY * clamped + 0.95 * clamped * clamped
        return (x, y)
    }
}

/// Collects diagnostic application info for bug reporting / About / Settings.
public struct AppDiagnosticInfo: Equatable, Sendable {
    public let appVersion: String
    public let databaseVersion: Int
    public let osVersion: String
    public let habitCount: Int
    public let entryCount: Int
    public let activeTheme: String

    public static func collect(
        habitList: HabitList,
        preferences: Preferences
    ) -> AppDiagnosticInfo {
        let habits = habitList.allHabits()
        let entries = habits.reduce(0) { $0 + $1.originalEntries.count }
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        return AppDiagnosticInfo(
            appVersion: "1.0.0 (1)",
            databaseVersion: DATABASE_VERSION,
            osVersion: os,
            habitCount: habits.count,
            entryCount: entries,
            activeTheme: preferences.appTheme.displayName
        )
    }

    public var formattedSummary: String {
        """
        Loop Habit Tracker iOS v\(appVersion)
        Database Schema: v\(databaseVersion)
        Habits: \(habitCount) (\(entryCount) entries)
        Theme: \(activeTheme)
        System: \(osVersion)
        """
    }
}
