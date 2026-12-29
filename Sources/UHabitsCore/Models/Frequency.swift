// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Represents habit target frequency as a fraction `numerator / denominator`,
/// matching `org.isoron.uhabits.core.models.Frequency`.
/// If `numerator == denominator`, normalized to `(1, 1)` with `denominator = 1`.
public struct Frequency: Hashable, Codable, Sendable {
    public var numerator: Int
    public var denominator: Int

    public init(_ numerator: Int, _ denominator: Int) {
        if numerator == denominator {
            self.denominator = 1
            self.numerator = 1
        } else {
            self.numerator = numerator
            self.denominator = denominator
        }
    }

    public var toDouble: Double {
        Double(numerator) / Double(denominator)
    }

    public static let daily = Frequency(1, 1)
    public static let threeTimesPerWeek = Frequency(3, 7)
    public static let twoTimesPerWeek = Frequency(2, 7)
    public static let weekly = Frequency(1, 7)

    /// Human-readable description matching Loop's frequency label.
    public func formattedDescription() -> String {
        if numerator == 1 && denominator == 1 {
            return "Every day"
        }
        if numerator == 1 && denominator > 1 {
            return "Every \(denominator) days"
        }
        if denominator == 7 {
            return "\(numerator) times per week"
        }
        if denominator == 30 || denominator == 31 {
            return "\(numerator) times per month"
        }
        return "\(numerator) times every \(denominator) days"
    }
}
