// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Round-trip importer for Loop Habit Tracker CSV ZIP archives produced by `HabitsCSVExporter`.
/// Supports `Habits.csv`, per-habit `Checkmarks.csv`, `Scores.csv`, and multi-habit `Checkmarks.csv`.
public final class LoopCSVArchiveImporter {
    public struct ImportResult: Equatable, Sendable {
        public let importedHabits: Int
        public let importedEntries: Int
        public let skippedLines: Int

        public init(importedHabits: Int, importedEntries: Int, skippedLines: Int) {
            self.importedHabits = importedHabits
            self.importedEntries = importedEntries
            self.skippedLines = skippedLines
        }
    }

    private let habitList: HabitList
    private let modelFactory: ModelFactory

    public init(habitList: HabitList, modelFactory: ModelFactory) {
        self.habitList = habitList
        self.modelFactory = modelFactory
    }

    public func canHandle(zipData: Data) -> Bool {
        let files = ZipReader.extractAll(zipData)
        return files["Habits.csv"] != nil
    }

    public func importFromArchive(_ zipData: Data) -> ImportResult {
        let files = ZipReader.extractAll(zipData)
        guard let habitsCSVData = files["Habits.csv"],
              let habitsCSV = String(data: habitsCSVData, encoding: .utf8) else {
            return ImportResult(importedHabits: 0, importedEntries: 0, skippedLines: 0)
        }

        var importedHabits = 0
        var importedEntries = 0
        var skippedLines = 0
        var createdHabits: [Int: Habit] = [:]
        var positionIndex = 0

        let lines = CSVCodec.splitLines(habitsCSV)
        for (lineIdx, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cols = CSVCodec.parseLine(line)
            if lineIdx == 0 && cols.first == "Position" { continue }
            if cols.count < 8 {
                skippedLines += 1
                continue
            }

            let posString = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let posNum = Int(posString) ?? (positionIndex + 1)
            let name = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                skippedLines += 1
                continue
            }
            let typeName = cols.count > 2 ? cols[2] : "YES_NO"
            let question = cols.count > 3 ? cols[3] : ""
            let description = cols.count > 4 ? cols[4] : ""
            let freqNum = cols.count > 5 ? (Int(cols[5]) ?? 1) : 1
            let freqDen = cols.count > 6 ? (Int(cols[6]) ?? 1) : 1
            let csvColor = cols.count > 7 ? cols[7] : "#00897B"
            let unit = cols.count > 8 ? cols[8] : ""
            let targetTypeStr = cols.count > 9 ? cols[9] : ""
            let targetVal = cols.count > 10 ? (Double(cols[10]) ?? 0.0) : 0.0
            let archivedStr = cols.count > 11 ? cols[11].lowercased() : "false"
            let category = cols.count > 12 ? cols[12] : ""

            let colorIndex = resolvePaletteIndex(from: csvColor)

            let habit: Habit
            if let existing = habitList.allHabits().first(where: { $0.name == name }) {
                habit = existing
            } else {
                let h = modelFactory.buildHabit()
                h.name = name
                h.question = question
                h.description = description
                h.category = category
                h.color = PaletteColor(colorIndex)
                h.frequency = Frequency(freqNum, freqDen)
                h.type = HabitType.fromString(typeName)
                h.unit = unit
                h.targetType = NumericalHabitType.fromString(targetTypeStr)
                h.targetValue = targetVal
                h.isArchived = (archivedStr == "true" || archivedStr == "1")
                h.position = positionIndex
                habitList.add(h)
                habit = h
                importedHabits += 1
            }
            createdHabits[posNum] = habit
            positionIndex += 1
        }

        // Parse per-habit Checkmarks.csv entries
        for (path, data) in files {
            guard path.hasSuffix("Checkmarks.csv"), let text = String(data: data, encoding: .utf8) else {
                continue
            }
            // Skip root multi-habit Checkmarks.csv (doesn't start with "Date,Value,Notes")
            let lines = CSVCodec.splitLines(text)
            guard let header = lines.first else { continue }
            let headerCols = CSVCodec.parseLine(header)
            if headerCols.count != 3 || headerCols[0] != "Date" || headerCols[1] != "Value" {
                continue
            }
            // Determine target habit from directory prefix "<NNN> <Name>/Checkmarks.csv"
            let folder = (path as NSString).deletingLastPathComponent
            let folderName = (folder as NSString).lastPathComponent
            let posPrefix = folderName.split(separator: " ").first.flatMap { Int($0) }
            let habit: Habit?
            if let pos = posPrefix, let matched = createdHabits[pos] {
                habit = matched
            } else {
                let stripped = folderName.split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
                habit = habitList.allHabits().first { $0.name == stripped }
            }
            guard let targetHabit = habit else {
                skippedLines += max(0, lines.count - 1)
                continue
            }

            for line in lines.dropFirst() {
                if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let cols = CSVCodec.parseLine(line)
                guard cols.count >= 2, let date = parseCSVDate(cols[0]) else {
                    skippedLines += 1
                    continue
                }
                let rawVal = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let parsedVal = parseEntryValue(rawVal)
                let notes = cols.count >= 3 ? cols[2] : ""
                if parsedVal != Entry.unknown || !notes.isEmpty {
                    targetHabit.originalEntries.add(Entry(date: date, value: parsedVal, notes: notes))
                    importedEntries += 1
                }
            }
        }

        for habit in habitList.allHabits() {
            habit.recompute()
        }
        habitList.resort()

        return ImportResult(
            importedHabits: importedHabits,
            importedEntries: importedEntries,
            skippedLines: skippedLines
        )
    }

    private func resolvePaletteIndex(from hex: String) -> Int {
        let normalized = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let idx = PaletteColor.csvColors.firstIndex(where: { $0.uppercased() == normalized }) {
            return idx
        }
        if let rgba = RGBA.fromHexString(normalized) {
            let targetHex = rgba.toHexString().uppercased()
            if let idx = PaletteColor.csvColors.firstIndex(where: { $0.uppercased() == targetHex }) {
                return idx
            }
        }
        return 8
    }

    private func parseCSVDate(_ raw: String) -> LocalDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              m >= 1 && m <= 12, d >= 1 && d <= 31 else {
            return nil
        }
        return LocalDate(year: y, month: m, day: d)
    }

    private func parseEntryValue(_ raw: String) -> Int {
        switch raw {
        case "YES_MANUAL": return Entry.yesManual
        case "YES_AUTO": return Entry.yesAuto
        case "NO": return Entry.no
        case "SKIP": return Entry.skip
        case "UNKNOWN": return Entry.unknown
        default: return Int(raw) ?? Entry.unknown
        }
    }
}

/// Parser for Loop's `Scores.csv` output (`Date,Score`).
public enum ScoresCSVParser {
    public static func parse(_ csvText: String) -> [Score] {
        let lines = CSVCodec.splitLines(csvText)
        var results: [Score] = []
        for (idx, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cols = CSVCodec.parseLine(line)
            if idx == 0 && cols.first == "Date" { continue }
            guard cols.count >= 2 else { continue }
            let dateParts = cols[0].split(separator: "-")
            guard dateParts.count == 3,
                  let y = Int(dateParts[0]), let m = Int(dateParts[1]), let d = Int(dateParts[2]),
                  let val = Double(cols[1]) else { continue }
            results.append(Score(date: LocalDate(year: y, month: m, day: d), value: val))
        }
        return results
    }
}

/// Parser for Loop's `Habits.csv` output without ZIP wrapper.
public enum HabitsCSVParser {
    public struct Row: Equatable, Sendable {
        public let position: Int
        public let name: String
        public let type: HabitType
        public let question: String
        public let description: String
        public let frequencyNumerator: Int
        public let frequencyDenominator: Int
        public let csvColor: String
        public let unit: String
        public let targetType: NumericalHabitType
        public let targetValue: Double
        public let archived: Bool
        public let category: String
    }

    public static func parse(_ csvText: String) -> [Row] {
        let lines = CSVCodec.splitLines(csvText)
        var rows: [Row] = []
        for (idx, line) in lines.enumerated() {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cols = CSVCodec.parseLine(line)
            if idx == 0 && cols.first == "Position" { continue }
            guard cols.count >= 8 else { continue }
            rows.append(Row(
                position: Int(cols[0]) ?? (rows.count + 1),
                name: cols[1],
                type: HabitType.fromString(cols[2]),
                question: cols.count > 3 ? cols[3] : "",
                description: cols.count > 4 ? cols[4] : "",
                frequencyNumerator: cols.count > 5 ? (Int(cols[5]) ?? 1) : 1,
                frequencyDenominator: cols.count > 6 ? (Int(cols[6]) ?? 1) : 1,
                csvColor: cols.count > 7 ? cols[7] : "#00897B",
                unit: cols.count > 8 ? cols[8] : "",
                targetType: NumericalHabitType.fromString(cols.count > 9 ? cols[9] : "AT_LEAST"),
                targetValue: cols.count > 10 ? (Double(cols[10]) ?? 0.0) : 0.0,
                archived: cols.count > 11 && (cols[11].lowercased() == "true" || cols[11] == "1"),
                category: cols.count > 12 ? cols[12] : ""
            ))
        }
        return rows
    }
}
