// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Pre-flight validation and integrity verification for Loop Habit Tracker archives
/// (SQLite `.db`, CSV `.zip`, XML `.zip`, Canonical JSON, and third-party imports).
public struct HabitArchiveValidator: Sendable {
    public enum Severity: String, Comparable, Sendable {
        case info = "INFO"
        case warning = "WARNING"
        case error = "ERROR"

        private var rank: Int {
            switch self {
            case .info: return 0
            case .warning: return 1
            case .error: return 2
            }
        }

        public static func < (lhs: Severity, rhs: Severity) -> Bool {
            lhs.rank < rhs.rank
        }
    }

    public struct Issue: Equatable, Sendable {
        public let severity: Severity
        public let code: String
        public let message: String
        public let habitName: String?

        public init(severity: Severity, code: String, message: String, habitName: String? = nil) {
            self.severity = severity
            self.code = code
            self.message = message
            self.habitName = habitName
        }
    }

    public struct ValidationReport: Equatable, Sendable {
        public let issues: [Issue]
        public let habitCount: Int
        public let entryCount: Int
        public let isValid: Bool

        public var errorCount: Int {
            issues.filter { $0.severity == .error }.count
        }

        public var warningCount: Int {
            issues.filter { $0.severity == .warning }.count
        }

        public var summaryText: String {
            if isValid && warningCount == 0 {
                return "Archive is valid (\(habitCount) habits, \(entryCount) entries)"
            }
            return "\(errorCount) error(s), \(warningCount) warning(s)"
        }
    }

    /// Validates a `CanonicalBackup` for structural, referential, and domain invariants.
    public static func validate(_ backup: CanonicalBackup) -> ValidationReport {
        var issues: [Issue] = []
        var seenUUIDs = Set<String>()
        var seenNames: [String: Int] = [:]
        var totalEntries = 0

        if backup.habits.isEmpty {
            issues.append(Issue(
                severity: .warning,
                code: "EMPTY_ARCHIVE",
                message: "Archive contains zero habits"
            ))
        }

        for (idx, habit) in backup.habits.enumerated() {
            let label = habit.name.isEmpty ? "Habit #\(idx + 1)" : habit.name

            if habit.uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(Issue(
                    severity: .error,
                    code: "MISSING_UUID",
                    message: "Habit has an empty UUID",
                    habitName: label
                ))
            } else if seenUUIDs.contains(habit.uuid) {
                issues.append(Issue(
                    severity: .error,
                    code: "DUPLICATE_UUID",
                    message: "Duplicate UUID \(habit.uuid)",
                    habitName: label
                ))
            } else {
                seenUUIDs.insert(habit.uuid)
            }

            let trimmedName = habit.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedName.isEmpty {
                issues.append(Issue(
                    severity: .error,
                    code: "EMPTY_NAME",
                    message: "Habit name is empty",
                    habitName: label
                ))
            } else {
                let lower = trimmedName.lowercased()
                if let prevCount = seenNames[lower] {
                    seenNames[lower] = prevCount + 1
                    issues.append(Issue(
                        severity: .info,
                        code: "DUPLICATE_NAME",
                        message: "Habit name \"\(trimmedName)\" appears \(prevCount + 1) times",
                        habitName: label
                    ))
                } else {
                    seenNames[lower] = 1
                }
            }

            if habit.colorIndex < 0 || habit.colorIndex >= PaletteColor.count {
                issues.append(Issue(
                    severity: .warning,
                    code: "COLOR_OUT_OF_RANGE",
                    message: "Color index \(habit.colorIndex) is outside 0..19",
                    habitName: label
                ))
            }

            if habit.freqNum <= 0 || habit.freqDen <= 0 || habit.freqNum > habit.freqDen {
                issues.append(Issue(
                    severity: .error,
                    code: "INVALID_FREQUENCY",
                    message: "Invalid frequency \(habit.freqNum)/\(habit.freqDen)",
                    habitName: label
                ))
            }

            if habit.type == HabitType.numerical.rawValue && (!habit.targetValue.isFinite || habit.targetValue < 0) {
                issues.append(Issue(
                    severity: .error,
                    code: "INVALID_TARGET_VALUE",
                    message: "Numerical habit has invalid target \(habit.targetValue)",
                    habitName: label
                ))
            }

            if let hour = habit.reminderHour, (hour < 0 || hour > 23) {
                issues.append(Issue(
                    severity: .error,
                    code: "INVALID_REMINDER_HOUR",
                    message: "Reminder hour \(hour) is out of range",
                    habitName: label
                ))
            }
            if let min = habit.reminderMinute, (min < 0 || min > 59) {
                issues.append(Issue(
                    severity: .error,
                    code: "INVALID_REMINDER_MINUTE",
                    message: "Reminder minute \(min) is out of range",
                    habitName: label
                ))
            }
            if habit.reminderHour != nil && habit.reminderDaysPacked == 0 {
                issues.append(Issue(
                    severity: .warning,
                    code: "EMPTY_REMINDER_DAYS",
                    message: "Reminder has no active weekdays",
                    habitName: label
                ))
            }

            var seenDays = Set<Int>()
            for entry in habit.entries {
                totalEntries += 1
                if seenDays.contains(entry.daysSince2000) {
                    issues.append(Issue(
                        severity: .warning,
                        code: "DUPLICATE_ENTRY_DATE",
                        message: "Duplicate entry on day \(entry.daysSince2000)",
                        habitName: label
                    ))
                } else {
                    seenDays.insert(entry.daysSince2000)
                }
                if entry.daysSince2000 < -10_000 || entry.daysSince2000 > 100_000 {
                    issues.append(Issue(
                        severity: .warning,
                        code: "SUSPICIOUS_DATE",
                        message: "Entry date offset \(entry.daysSince2000) looks unusual",
                        habitName: label
                    ))
                }
                if habit.type == HabitType.yesNo.rawValue &&
                    entry.value > Entry.skip && entry.value < 0 {
                    issues.append(Issue(
                        severity: .info,
                        code: "UNEXPECTED_VALUE",
                        message: "Value \(entry.value) outside standard boolean set",
                        habitName: label
                    ))
                }
            }
        }

        let hasErrors = issues.contains { $0.severity == .error }
        return ValidationReport(
            issues: issues,
            habitCount: backup.habits.count,
            entryCount: totalEntries,
            isValid: !hasErrors
        )
    }

    /// Validates a Loop SQLite file on disk, checking header, schema version, table existence,
    /// orphan repetitions, duplicate timestamps, and SQLite integrity check.
    public static func validateSQLiteFile(at path: String) -> ValidationReport {
        var issues: [Issue] = []
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              FileExtensions.isSQLite3File(data: data) else {
            return ValidationReport(
                issues: [Issue(severity: .error, code: "NOT_SQLITE", message: "File is not a valid SQLite 3 database")],
                habitCount: 0,
                entryCount: 0,
                isValid: false
            )
        }
        guard let db = try? SQLiteDatabase(path: path) else {
            return ValidationReport(
                issues: [Issue(severity: .error, code: "OPEN_FAILED", message: "Unable to open SQLite file")],
                habitCount: 0,
                entryCount: 0,
                isValid: false
            )
        }
        defer { db.close() }

        let tableCount = (try? db.querySingle(
            "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND (name='Habits' OR name='Repetitions')"
        ) { $0.int(0) }) ?? 0
        if tableCount != 2 {
            issues.append(Issue(
                severity: .error,
                code: "MISSING_TABLES",
                message: "Expected Habits and Repetitions tables"
            ))
        }

        let version = (try? db.getVersion()) ?? 0
        if version > DATABASE_VERSION {
            issues.append(Issue(
                severity: .error,
                code: "VERSION_TOO_NEW",
                message: "Database version \(version) exceeds supported \(DATABASE_VERSION)"
            ))
        } else if version < DATABASE_VERSION {
            issues.append(Issue(
                severity: .info,
                code: "MIGRATION_REQUIRED",
                message: "Database version \(version) will be upgraded to \(DATABASE_VERSION)"
            ))
        }

        let audit = DatabaseMaintenance.audit(database: db)
        if !audit.integrityOk {
            issues.append(Issue(severity: .error, code: "INTEGRITY_FAIL", message: "SQLite PRAGMA integrity_check failed"))
        }
        if audit.orphanRepetitions > 0 {
            issues.append(Issue(
                severity: .warning,
                code: "ORPHAN_REPETITIONS",
                message: "Found \(audit.orphanRepetitions) orphan repetition(s)"
            ))
        }
        if audit.duplicateRepetitionPairs > 0 {
            issues.append(Issue(
                severity: .warning,
                code: "DUPLICATE_REPETITIONS",
                message: "Found \(audit.duplicateRepetitionPairs) duplicate repetition date pair(s)"
            ))
        }

        let hasErrors = issues.contains { $0.severity == .error }
        return ValidationReport(
            issues: issues,
            habitCount: audit.habitsCount,
            entryCount: audit.repetitionsCount,
            isValid: !hasErrors
        )
    }

    /// Auto-detects file format and validates accordingly without modifying the file.
    public static func validateFile(at path: String) -> ValidationReport {
        if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            if let backup = try? CanonicalBackup.fromJSONData(data) {
                return validate(backup)
            }
            if FileExtensions.isSQLite3File(data: data) {
                return validateSQLiteFile(at: path)
            }
        }
        let converted = ArchiveConversionEngine.readFile(at: path)
        if let backup = converted.backup {
            var report = validate(backup)
            if !converted.warnings.isEmpty {
                let extra = converted.warnings.map { Issue(severity: .warning, code: "CONVERSION_WARNING", message: $0) }
                report = ValidationReport(
                    issues: report.issues + extra,
                    habitCount: report.habitCount,
                    entryCount: report.entryCount,
                    isValid: report.isValid
                )
            }
            return report
        }
        return ValidationReport(
            issues: [Issue(severity: .error, code: "UNRECOGNIZED_FORMAT", message: "Could not detect any supported Loop archive format")],
            habitCount: 0,
            entryCount: 0,
            isValid: false
        )
    }
}
