// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Habit kind matching `org.isoron.uhabits.core.models.HabitType`.
public enum HabitType: Int, CaseIterable, Codable, Sendable {
    case yesNo = 0
    case numerical = 1

    public var name: String {
        switch self {
        case .yesNo: return "YES_NO"
        case .numerical: return "NUMERICAL"
        }
    }

    public static func fromInt(_ value: Int) -> HabitType {
        HabitType(rawValue: value) ?? .yesNo
    }

    public static func fromString(_ raw: String) -> HabitType {
        switch raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "NUMERICAL", "1":
            return .numerical
        default:
            return .yesNo
        }
    }
}

/// Numerical target direction matching `org.isoron.uhabits.core.models.NumericalHabitType`.
public enum NumericalHabitType: Int, CaseIterable, Codable, Sendable {
    case atLeast = 0
    case atMost = 1

    public var name: String {
        switch self {
        case .atLeast: return "AT_LEAST"
        case .atMost: return "AT_MOST"
        }
    }

    public static func fromInt(_ value: Int) -> NumericalHabitType {
        NumericalHabitType(rawValue: value) ?? .atLeast
    }

    public static func fromString(_ raw: String) -> NumericalHabitType {
        switch raw.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "AT_MOST", "1":
            return .atMost
        default:
            return .atLeast
        }
    }
}

/// A single repetition entry for a habit on a given date.
public struct Entry: Hashable, Codable, Sendable {
    public let date: LocalDate
    public let value: Int
    public let notes: String
    public let completed: Bool

    public init(date: LocalDate, value: Int, notes: String = "", completed: Bool = false) {
        self.date = date
        self.value = value
        self.notes = notes
        self.completed = completed
    }

    public func withCompleted(_ completed: Bool) -> Entry {
        Entry(date: date, value: value, notes: notes, completed: completed)
    }

    public var formattedValue: String {
        switch value {
        case Entry.yesManual: return "YES_MANUAL"
        case Entry.yesAuto: return "YES_AUTO"
        case Entry.no: return "NO"
        case Entry.skip: return "SKIP"
        case Entry.unknown: return "UNKNOWN"
        default: return String(value)
        }
    }

    public var numericValue: Double {
        Double(value) / 1000.0
    }

    /// Value indicating that the habit is not applicable for this date.
    public static let skip = 3
    /// Value indicating that the user manually completed the habit at this date.
    public static let yesManual = 2
    /// Value indicating that the user was not expected to complete the habit due to frequency.
    public static let yesAuto = 1
    /// Value indicating that the user did not complete the habit when expected.
    public static let no = 0
    /// Value indicating that no data is available for this date.
    public static let unknown = -1

    /// Exact toggle cycle from upstream `Entry.nextToggleValue`.
    public static func nextToggleValue(
        value: Int,
        isSkipEnabled: Bool,
        areQuestionMarksEnabled: Bool
    ) -> Int {
        switch value {
        case yesAuto:
            return yesManual
        case yesManual:
            return isSkipEnabled ? skip : no
        case skip:
            return no
        case no:
            return areQuestionMarksEnabled ? unknown : yesManual
        case unknown:
            return yesManual
        default:
            return yesManual
        }
    }
}
