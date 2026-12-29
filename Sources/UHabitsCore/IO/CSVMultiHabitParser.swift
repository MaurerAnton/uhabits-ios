// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Multi-habit matrix CSV parser matching Loop's `Scores.csv` and `Checkmarks.csv`
/// multi-habit export format (`Date,Habit1,Habit2,...,`).
public enum MultiHabitMatrixParser {
    public struct MatrixRow: Equatable, Sendable {
        public let date: LocalDate
        public let values: [String]

        public init(date: LocalDate, values: [String]) {
            self.date = date
            self.values = values
        }
    }

    public struct ParsedMatrix: Equatable, Sendable {
        public let habitNames: [String]
        public let rows: [MatrixRow]
        public let parseWarnings: [String]

        public var rowCount: Int { rows.count }
        public var columnCount: Int { habitNames.count }

        public func dateRange() -> (oldest: LocalDate, newest: LocalDate)? {
            guard let first = rows.first, let last = rows.last else { return nil }
            let dates = rows.map { $0.date }
            guard let minD = dates.min(), let maxD = dates.max() else { return nil }
            _ = first; _ = last
            return (minD, maxD)
        }
    }

    public static func parse(_ csvText: String) -> ParsedMatrix {
        let lines = CSVCodec.splitLines(csvText).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let headerLine = lines.first else {
            return ParsedMatrix(habitNames: [], rows: [], parseWarnings: ["Empty CSV"])
        }
        let headerCols = CSVCodec.parseLine(headerLine)
        // Drop leading "Date" and trailing empty column if present
        var names: [String] = []
        if headerCols.count > 1 {
            let endIdx = (headerCols.last?.isEmpty == true) ? headerCols.count - 1 : headerCols.count
            for idx in 1..<endIdx {
                names.append(headerCols[idx].trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        var rows: [MatrixRow] = []
        var warnings: [String] = []
        for (lineNo, line) in lines.dropFirst().enumerated() {
            let cols = CSVCodec.parseLine(line)
            guard let firstCol = cols.first, let date = parseISODate(firstCol) else {
                warnings.append("Skipping invalid date at data line \(lineNo + 1)")
                continue
            }
            var vals: [String] = []
            for idx in 0..<names.count {
                let colIdx = idx + 1
                if colIdx < cols.count {
                    vals.append(cols[colIdx].trimmingCharacters(in: .whitespacesAndNewlines))
                } else {
                    vals.append("")
                }
            }
            rows.append(MatrixRow(date: date, values: vals))
        }
        return ParsedMatrix(habitNames: names, rows: rows, parseWarnings: warnings)
    }

    /// Extracts a single habit's score series from a parsed multi-habit matrix.
    public static func extractScores(forHabitName name: String, from matrix: ParsedMatrix) -> [Score] {
        guard let colIdx = matrix.habitNames.firstIndex(of: name) else { return [] }
        var result: [Score] = []
        for row in matrix.rows {
            if colIdx < row.values.count, let d = Double(row.values[colIdx]) {
                result.append(Score(date: row.date, value: d))
            }
        }
        return result
    }

    /// Extracts a single habit's entries from a parsed multi-habit checkmark matrix.
    public static func extractEntries(forHabitName name: String, from matrix: ParsedMatrix) -> [Entry] {
        guard let colIdx = matrix.habitNames.firstIndex(of: name) else { return [] }
        var result: [Entry] = []
        for row in matrix.rows {
            if colIdx < row.values.count {
                let raw = row.values[colIdx]
                let val = decodeEntryToken(raw)
                if val != Entry.unknown {
                    result.append(Entry(date: row.date, value: val))
                }
            }
        }
        return result
    }

    public static func decodeEntryToken(_ raw: String) -> Int {
        switch raw {
        case "YES_MANUAL": return Entry.yesManual
        case "YES_AUTO": return Entry.yesAuto
        case "NO": return Entry.no
        case "SKIP": return Entry.skip
        case "UNKNOWN", "": return Entry.unknown
        default: return Int(raw) ?? Entry.unknown
        }
    }

    public static func encodeEntryToken(_ value: Int) -> String {
        switch value {
        case Entry.yesManual: return "YES_MANUAL"
        case Entry.yesAuto: return "YES_AUTO"
        case Entry.no: return "NO"
        case Entry.skip: return "SKIP"
        case Entry.unknown: return "UNKNOWN"
        default: return String(value)
        }
    }

    public static func parseISODate(_ raw: String) -> LocalDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              y >= 1900 && y <= 2200,
              m >= 1 && m <= 12,
              d >= 1 && d <= 31 else {
            return nil
        }
        return LocalDate(year: y, month: m, day: d)
    }
}

/// Standard single-habit `Checkmarks.csv` parser & serializer (`Date,Value,Notes`).
public enum SingleHabitCheckmarksCSV {
    public struct ParseResult: Equatable, Sendable {
        public let entries: [Entry]
        public let invalidLines: Int
    }

    public static func parse(_ csvText: String) -> ParseResult {
        let lines = CSVCodec.splitLines(csvText)
        var entries: [Entry] = []
        var invalid = 0
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let cols = CSVCodec.parseLine(line)
            if idx == 0 && cols.first == "Date" { continue }
            guard cols.count >= 2,
                  let date = MultiHabitMatrixParser.parseISODate(cols[0]) else {
                invalid += 1
                continue
            }
            let token = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let val = MultiHabitMatrixParser.decodeEntryToken(token)
            let notes = cols.count >= 3 ? cols[2] : ""
            entries.append(Entry(date: date, value: val, notes: notes))
        }
        return ParseResult(entries: entries, invalidLines: invalid)
    }

    public static func serialize(_ entriesNewestFirst: [Entry]) -> String {
        var out = CSVCodec.formatLine(["Date", "Value", "Notes"])
        for e in entriesNewestFirst {
            out += CSVCodec.formatLine([e.date.toCSVString(), e.formattedValue, e.notes])
        }
        return out
    }

    /// Computes a compact per-day summary map for UI lookup.
    public static func indexByDate(_ entries: [Entry]) -> [LocalDate: Entry] {
        var map: [LocalDate: Entry] = [:]
        for e in entries {
            map[e.date] = e
        }
        return map
    }

    /// Filters entries within `[from, to]` inclusive.
    public static func filter(_ entries: [Entry], from: LocalDate, to: LocalDate) -> [Entry] {
        entries.filter { !$0.date.isOlderThan(from) && !$0.date.isNewerThan(to) }
    }

    /// Merges an imported CSV file into a habit's original entries and recomputes scores.
    @discardableResult
    public static func merge(csvText: String, into habit: Habit) -> ParseResult {
        let res = parse(csvText)
        for e in res.entries {
            habit.originalEntries.add(e)
        }
        habit.recompute()
        return res
    }
}

/// Generic CSV diagnostics & column-aware validator for import workflows.
public enum CSVValidationDiagnostics {
    public struct Diagnostic: Equatable, Sendable {
        public let rowNumber: Int
        public let severity: Severity
        public let message: String

        public enum Severity: String, Sendable {
            case info
            case warning
            case error
        }
    }

    public struct Report: Equatable, Sendable {
        public let totalRows: Int
        public let validRows: Int
        public let diagnostics: [Diagnostic]
        public let detectedFormat: String

        public var hasErrors: Bool {
            diagnostics.contains { $0.severity == .error }
        }
    }

    public static func analyze(_ text: String) -> Report {
        let lines = CSVCodec.splitLines(text).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let header = lines.first else {
            return Report(totalRows: 0, validRows: 0, diagnostics: [], detectedFormat: "Empty")
        }

        var detected = "GenericCSV"
        var diagnostics: [Diagnostic] = []
        var valid = 0

        if header.hasPrefix("HabitName,HabitDescription,HabitCategory") {
            detected = "HabitBullCSV"
        } else if header.hasPrefix("Position,Name,Type,Question,Description") {
            detected = "LoopHabitsCSV"
        } else if header == "Date,Score" || header.hasPrefix("Date,Score") {
            detected = "LoopScoresCSV"
        } else if header == "Date,Value,Notes" {
            detected = "LoopCheckmarksCSV"
        } else if header.hasPrefix("Date,") {
            detected = "LoopMultiHabitMatrixCSV"
        }

        for (idx, line) in lines.dropFirst().enumerated() {
            let rowNo = idx + 2
            let cols = CSVCodec.parseLine(line)
            if cols.count < 2 {
                diagnostics.append(Diagnostic(
                    rowNumber: rowNo,
                    severity: .error,
                    message: "Row has fewer than 2 columns"
                ))
            } else {
                valid += 1
            }
        }

        return Report(
            totalRows: lines.count,
            validRows: valid,
            diagnostics: diagnostics,
            detectedFormat: detected
        )
    }
}
