// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Exact port of `org.isoron.uhabits.core.models.Score`.
public struct Score: Hashable, Codable, Sendable {
    public let date: LocalDate
    public let value: Double

    public init(date: LocalDate, value: Double) {
        self.date = date
        self.value = value
    }

    /// Exact Loop Habit Tracker exponential moving average score formula:
    /// `multiplier = 0.5 ^ (sqrt(frequency) / 13.0)`
    /// `score = previousScore * multiplier + checkmarkValue * (1 - multiplier)`
    public static func compute(
        frequency: Double,
        previousScore: Double,
        checkmarkValue: Double
    ) -> Double {
        let multiplier = pow(0.5, sqrt(frequency) / 13.0)
        var score = previousScore * multiplier
        score += checkmarkValue * (1.0 - multiplier)
        return score
    }
}
