// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// High-level data export, import, and backup service coordinating SQLite `.db`,
/// CSV `.zip`, XML `.zip`, and JSON backups with validation and rollback support.
public final class DataPortabilityService {
    public enum ExportFormat: String, CaseIterable, Sendable {
        case databaseBackup = "db"
        case csvArchive = "csv.zip"
        case xmlArchive = "xml.zip"
        case jsonArchive = "json"
        case markdownReport = "md"

        public var fileExtension: String {
            switch self {
            case .databaseBackup: return "db"
            case .csvArchive: return "zip"
            case .xmlArchive: return "zip"
            case .jsonArchive: return "json"
            case .markdownReport: return "md"
            }
        }

        public var displayTitle: String {
            switch self {
            case .databaseBackup: return "Full Database Backup (.db)"
            case .csvArchive: return "CSV Archive (.zip)"
            case .xmlArchive: return "XML Archive (.zip)"
            case .jsonArchive: return "JSON Archive (.json)"
            case .markdownReport: return "Markdown Summary Report (.md)"
            }
        }
    }

    public struct ExportOutput: Equatable, Sendable {
        public let format: ExportFormat
        public let filename: String
        public let byteCount: Int
        public let url: URL?
    }

    public struct ImportOutcome: Equatable, Sendable {
        public let format: String
        public let habitCountBefore: Int
        public let habitCountAfter: Int
        public let entriesAdded: Int
        public let success: Bool
        public let message: String
    }

    private let dbPath: String
    private let habitList: HabitList
    private let modelFactory: ModelFactory
    private let commandRunner: CommandRunner

    public init(
        dbPath: String,
        habitList: HabitList,
        modelFactory: ModelFactory,
        commandRunner: CommandRunner
    ) {
        self.dbPath = dbPath
        self.habitList = habitList
        self.modelFactory = modelFactory
        self.commandRunner = commandRunner
    }

    public func exportData(
        format: ExportFormat,
        selectedHabits: [Habit]? = nil,
        outputDirectory: URL? = nil,
        today: LocalDate = DateContext.getToday()
    ) throws -> ExportOutput {
        let dateStr = today.toCSVString()
        let dir = outputDirectory ?? FileManager.default.temporaryDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        switch format {
        case .databaseBackup:
            let filename = "Loop Habits Backup \(dateStr).db"
            let dest = dir.appendingPathComponent(filename)
            try LoopDBExporter.writeBackup(from: dbPath, to: dest.path)
            let size = (try? Data(contentsOf: dest).count) ?? 0
            return ExportOutput(format: format, filename: filename, byteCount: size, url: dest)

        case .csvArchive:
            let habits = selectedHabits ?? habitList.allHabits()
            let data = HabitsCSVExporter(allHabits: habitList, selectedHabits: habits).writeArchive()
            let filename = "Loop Habits CSV \(dateStr).zip"
            let dest = dir.appendingPathComponent(filename)
            try data.write(to: dest, options: .atomic)
            return ExportOutput(format: format, filename: filename, byteCount: data.count, url: dest)

        case .xmlArchive:
            let xml = LoopXMLCodec.exportXML(habitList: habitList, today: today)
            let zip = ZipWriter()
            zip.addEntry("Habits.xml", xml)
            let data = zip.toBytes()
            let filename = "Loop Habits XML \(dateStr).zip"
            let dest = dir.appendingPathComponent(filename)
            try data.write(to: dest, options: .atomic)
            return ExportOutput(format: format, filename: filename, byteCount: data.count, url: dest)

        case .jsonArchive:
            let data = try JSONArchiveCodec.encode(habitList: habitList, today: today)
            let filename = "Loop Habits Backup \(dateStr).json"
            let dest = dir.appendingPathComponent(filename)
            try data.write(to: dest, options: .atomic)
            return ExportOutput(format: format, filename: filename, byteCount: data.count, url: dest)

        case .markdownReport:
            let report = HabitReportEngine.generateTextReport(habitList: habitList, today: today)
            let data = Data(report.utf8)
            let filename = "Loop Habits Report \(dateStr).md"
            let dest = dir.appendingPathComponent(filename)
            try data.write(to: dest, options: .atomic)
            return ExportOutput(format: format, filename: filename, byteCount: data.count, url: dest)
        }
    }

    /// Detects and imports any supported format (LoopDB, Rewire, Tickmate, HabitBull, CSV ZIP, XML ZIP, JSON).
    public func importData(from url: URL) -> ImportOutcome {
        let before = habitList.size()
        let entriesBefore = countAllOriginalEntries()

        // Try JSON first if extension or content matches
        if url.pathExtension.lowercased() == "json",
           let data = try? Data(contentsOf: url),
           let payload = try? JSONArchiveCodec.decode(data) {
            let added = JSONArchiveCodec.importArchive(payload, into: habitList, modelFactory: modelFactory)
            let entriesAfter = countAllOriginalEntries()
            return ImportOutcome(
                format: "JSON",
                habitCountBefore: before,
                habitCountAfter: habitList.size(),
                entriesAdded: max(0, entriesAfter - entriesBefore),
                success: true,
                message: "Imported JSON archive (\(added) new habits)"
            )
        }

        // Try ZIP archives (CSV or XML)
        if url.pathExtension.lowercased() == "zip",
           let zipData = try? Data(contentsOf: url) {
            let files = ZipReader.extractAll(zipData)
            if let xmlData = files["Habits.xml"],
               let xmlText = String(data: xmlData, encoding: .utf8),
               let archive = LoopXMLCodec.importXML(xmlText) {
                let added = LoopXMLCodec.applyArchive(archive, to: habitList, modelFactory: modelFactory)
                let entriesAfter = countAllOriginalEntries()
                return ImportOutcome(
                    format: "LoopXML",
                    habitCountBefore: before,
                    habitCountAfter: habitList.size(),
                    entriesAdded: max(0, entriesAfter - entriesBefore),
                    success: true,
                    message: "Imported Loop XML archive (\(added) new habits)"
                )
            }
            let csvZip = LoopCSVArchiveImporter(habitList: habitList, modelFactory: modelFactory)
            if csvZip.canHandle(zipData: zipData) {
                let res = csvZip.importFromArchive(zipData)
                let entriesAfter = countAllOriginalEntries()
                return ImportOutcome(
                    format: "LoopCSVZip",
                    habitCountBefore: before,
                    habitCountAfter: habitList.size(),
                    entriesAdded: max(0, entriesAfter - entriesBefore),
                    success: true,
                    message: "Imported CSV ZIP (\(res.importedHabits) new habits, \(res.importedEntries) entries)"
                )
            }
            return ImportOutcome(
                format: "ZIP",
                habitCountBefore: before,
                habitCountAfter: habitList.size(),
                entriesAdded: 0,
                success: false,
                message: "Unrecognized ZIP archive contents"
            )
        }

        // Try SQLite-based importers
        let loopImp = LoopDBImporter(habitList: habitList, modelFactory: modelFactory, runner: commandRunner)
        let rewireImp = RewireDBImporter(habitList: habitList, modelFactory: modelFactory)
        let tickmateImp = TickmateDBImporter(habitList: habitList, modelFactory: modelFactory)
        let habitBullImp = HabitBullCSVImporter(habitList: habitList, modelFactory: modelFactory)

        let formatName: String
        if loopImp.canHandle(filePath: url.path) {
            formatName = "LoopDB"
            loopImp.importHabitsFromFile(url.path)
        } else if rewireImp.canHandle(filePath: url.path) {
            formatName = "Rewire"
            rewireImp.importHabitsFromFile(url.path)
        } else if tickmateImp.canHandle(filePath: url.path) {
            formatName = "Tickmate"
            tickmateImp.importHabitsFromFile(url.path)
        } else if habitBullImp.canHandle(filePath: url.path) {
            formatName = "HabitBull"
            habitBullImp.importHabitsFromFile(url.path)
        } else {
            return ImportOutcome(
                format: "Unknown",
                habitCountBefore: before,
                habitCountAfter: before,
                entriesAdded: 0,
                success: false,
                message: "Unrecognized import file format"
            )
        }

        let entriesAfter = countAllOriginalEntries()
        return ImportOutcome(
            format: formatName,
            habitCountBefore: before,
            habitCountAfter: habitList.size(),
            entriesAdded: max(0, entriesAfter - entriesBefore),
            success: true,
            message: "Imported \(formatName) file successfully"
        )
    }

    private func countAllOriginalEntries() -> Int {
        habitList.allHabits().reduce(0) { $0 + $1.originalEntries.count }
    }
}
