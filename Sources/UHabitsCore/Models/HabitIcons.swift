// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Symbol catalog mirroring Loop Habit Tracker's icon & glyph support (including emoji icons and SF Symbol mappings).
public struct HabitIconOption: Hashable, Codable, Sendable {
    public let identifier: String
    public let emoji: String?
    public let sfSymbolName: String
    public let label: String

    public init(identifier: String, emoji: String?, sfSymbolName: String, label: String) {
        self.identifier = identifier
        self.emoji = emoji
        self.sfSymbolName = sfSymbolName
        self.label = label
    }
}

public enum HabitIcons {
    public static let catalog: [HabitIconOption] = [
        HabitIconOption(identifier: "meditation", emoji: "\u{1F9D8}", sfSymbolName: "figure.mind.and.body", label: "Meditation"),
        HabitIconOption(identifier: "run", emoji: "\u{1F3C3}", sfSymbolName: "figure.run", label: "Run"),
        HabitIconOption(identifier: "water", emoji: "\u{1F4A7}", sfSymbolName: "drop.fill", label: "Water"),
        HabitIconOption(identifier: "book", emoji: "\u{1F4DA}", sfSymbolName: "book.fill", label: "Reading"),
        HabitIconOption(identifier: "sleep", emoji: "\u{1F634}", sfSymbolName: "bed.double.fill", label: "Sleep"),
        HabitIconOption(identifier: "diet", emoji: "\u{1F957}", sfSymbolName: "fork.knife", label: "Nutrition"),
        HabitIconOption(identifier: "exercise", emoji: "\u{1F4AA}", sfSymbolName: "dumbbell.fill", label: "Exercise"),
        HabitIconOption(identifier: "code", emoji: "\u{1F4BB}", sfSymbolName: "laptopcomputer", label: "Coding"),
        HabitIconOption(identifier: "music", emoji: "\u{1F3B5}", sfSymbolName: "music.note", label: "Music"),
        HabitIconOption(identifier: "money", emoji: "\u{1F4B0}", sfSymbolName: "dollarsign.circle.fill", label: "Savings"),
        HabitIconOption(identifier: "sun", emoji: "\u{2600}\u{FE0F}", sfSymbolName: "sun.max.fill", label: "Morning"),
        HabitIconOption(identifier: "moon", emoji: "\u{1F319}", sfSymbolName: "moon.stars.fill", label: "Evening"),
        HabitIconOption(identifier: "leaf", emoji: "\u{1F331}", sfSymbolName: "leaf.fill", label: "Nature"),
        HabitIconOption(identifier: "heart", emoji: "\u{2764}\u{FE0F}", sfSymbolName: "heart.fill", label: "Health"),
        HabitIconOption(identifier: "star", emoji: "\u{2B50}", sfSymbolName: "star.fill", label: "Goal"),
        HabitIconOption(identifier: "check", emoji: "\u{2705}", sfSymbolName: "checkmark.circle.fill", label: "General")
    ]

    /// Resolves a leading emoji in a habit name (matching Loop's PNG emoji icon parser).
    public static func leadingEmoji(from name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstScalar = trimmed.unicodeScalars.first else { return nil }
        let v = firstScalar.value
        if v >= 0x1F300 || (v >= 0x2600 && v <= 0x27BF) {
            return String(firstScalar)
        }
        return nil
    }

    /// Suggests a default icon based on habit name keywords.
    public static func suggestIcon(for name: String) -> HabitIconOption {
        let lower = name.lowercased()
        let pairs: [([String], String)] = [
            (["meditat", "yoga", "mind"], "meditation"),
            (["run", "jog", "walk", "cardio"], "run"),
            (["water", "drink", "hydrat"], "water"),
            (["read", "book", "study", "learn"], "book"),
            (["sleep", "bed", "rest"], "sleep"),
            (["eat", "diet", "food", "sugar", "veg"], "diet"),
            (["gym", "exercise", "workout", "push"], "exercise"),
            (["code", "program", "swift", "dev"], "code"),
            (["music", "piano", "guitar", "practice"], "music"),
            (["save", "money", "budget", "spend"], "money"),
            (["wake", "early", "morning", "sunrise"], "sun"),
            (["night", "journal", "reflect"], "moon"),
            (["nature", "garden", "plant"], "leaf")
        ]
        for (keywords, id) in pairs {
            if keywords.contains(where: { lower.contains($0) }) {
                if let found = catalog.first(where: { $0.identifier == id }) {
                    return found
                }
            }
        }
        return catalog.first(where: { $0.identifier == "check" }) ?? catalog[0]
    }
}
