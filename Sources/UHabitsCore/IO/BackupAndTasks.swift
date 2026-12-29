// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.uhabits.core.database.AutoBackup`.
/// Manages daily automatic SQLite backups with a bounded retention policy.
public final class AutoBackup {
    public struct BackupRecord: Equatable, Sendable {
        public let filename: String
        public let date: LocalDate
        public let fileSize: Int64
        public let url: URL
    }

    public static let maxBackups = 30
    public static let backupPrefix = "uhabits "
    public static let backupExtension = ".db"

    public let backupDir: String
    private let fm = FileManager.default

    public init(backupDir: String) {
        self.backupDir = backupDir
    }

    /// Runs backup if no backup for today exists yet; rotates old backups beyond `maxBackups`.
    @discardableResult
    public func runBackupIfNeeded(from dbPath: String, today: LocalDate = DateContext.getToday()) -> String? {
        let expectedName = "\(AutoBackup.backupPrefix)\(today.toCSVString())\(AutoBackup.backupExtension)"
        let targetPath = (backupDir as NSString).appendingPathComponent(expectedName)
        if fm.fileExists(atPath: targetPath) {
            return targetPath
        }
        do {
            try fm.createDirectory(atPath: backupDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: dbPath) {
                try fm.copyItem(atPath: dbPath, toPath: targetPath)
            } else {
                // Create empty placeholder database backup file
                fm.createFile(atPath: targetPath, contents: Data())
            }
            rotateBackups()
            return targetPath
        } catch {
            return nil
        }
    }

    public func listBackups() -> [BackupRecord] {
        guard let names = try? fm.contentsOfDirectory(atPath: backupDir) else {
            return []
        }
        var records: [BackupRecord] = []
        for name in names {
            guard name.hasPrefix(AutoBackup.backupPrefix), name.hasSuffix(AutoBackup.backupExtension) else {
                continue
            }
            let path = (backupDir as NSString).appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? Int64 else { continue }
            let dateStr = String(
                name.dropFirst(AutoBackup.backupPrefix.count).dropLast(AutoBackup.backupExtension.count)
            )
            let date = parseDate(dateStr) ?? LocalDate(daysSince2000: 0)
            records.append(BackupRecord(
                filename: name,
                date: date,
                fileSize: size,
                url: URL(fileURLWithPath: path)
            ))
        }
        return records.sorted { $0.date > $1.date }
    }

    public func rotateBackups() {
        let existing = listBackups()
        if existing.count <= AutoBackup.maxBackups { return }
        for old in existing.dropFirst(AutoBackup.maxBackups) {
            try? fm.removeItem(at: old.url)
        }
    }

    /// Packs the most recent backups into a ZIP archive for consolidated export.
    public func createConsolidatedArchive(today: LocalDate = DateContext.getToday()) -> Data {
        let zip = ZipWriter()
        let backups = listBackups()
        for rec in backups {
            if let data = try? Data(contentsOf: rec.url) {
                zip.addEntry(rec.filename, data)
            }
        }
        zip.addEntry("README.txt", "Loop Habit Tracker backup archive generated on \(today.toCSVString())\nCount: \(backups.count)\n")
        return zip.toBytes()
    }

    private func parseDate(_ s: String) -> LocalDate? {
        let parts = s.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else {
            return nil
        }
        return LocalDate(year: y, month: m, day: d)
    }
}

/// Port of `org.isoron.uhabits.android.tasks.ExportDBTask`.
/// Writes a standalone SQLite `.db` backup file and reports completion via listener.
public final class ExportDBTask: BackgroundTask {
    private let sourceDBPath: String
    private let outputDir: String
    private let today: LocalDate
    private let onFinished: (String?) -> Void
    public private(set) var exportedPath: String?

    public init(
        sourceDBPath: String,
        outputDir: String,
        today: LocalDate = DateContext.getToday(),
        onFinished: @escaping (String?) -> Void
    ) {
        self.sourceDBPath = sourceDBPath
        self.outputDir = outputDir
        self.today = today
        self.onFinished = onFinished
    }

    public func doInBackground() {
        let filename = "\(AutoBackup.backupPrefix)\(today.toCSVString())\(AutoBackup.backupExtension)"
        let dest = (outputDir as NSString).appendingPathComponent(filename)
        do {
            try FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
            try LoopDBExporter.writeBackup(from: sourceDBPath, to: dest)
            exportedPath = dest
        } catch {
            exportedPath = nil
        }
    }

    public func onPostExecute() {
        onFinished(exportedPath)
    }
}

/// Port of `org.isoron.uhabits.android.tasks.ImportDataTask`.
/// Detects file type, imports habit data, restores entries, and triggers reschedule.
public final class ImportDataTask: BackgroundTask {
    public struct Result: Equatable, Sendable {
        public let fileName: String
        public let formatType: String
        public let success: Bool
        public let importedHabitCount: Int
        public let message: String
    }

    private let filePath: String
    private let habitList: HabitList
    private let modelFactory: ModelFactory
    private let commandRunner: CommandRunner
    private let reminderScheduler: ReminderScheduler?
    private let onFinished: (Result) -> Void

    public init(
        filePath: String,
        habitList: HabitList,
        modelFactory: ModelFactory,
        commandRunner: CommandRunner,
        reminderScheduler: ReminderScheduler? = nil,
        onFinished: @escaping (Result) -> Void
    ) {
        self.filePath = filePath
        self.habitList = habitList
        self.modelFactory = modelFactory
        self.commandRunner = commandRunner
        self.reminderScheduler = reminderScheduler
        self.onFinished = onFinished
    }

    public func doInBackground() {
        // Executed in sequential synchronous pipeline
    }

    public func onPostExecute() {
        let beforeCount = habitList.size()
        let fileName = (filePath as NSString).lastPathComponent

        let loopImp = LoopDBImporter(habitList: habitList, modelFactory: modelFactory, runner: commandRunner)
        let rewireImp = RewireDBImporter(habitList: habitList, modelFactory: modelFactory)
        let tickmateImp = TickmateDBImporter(habitList: habitList, modelFactory: modelFactory)
        let habitBullImp = HabitBullCSVImporter(habitList: habitList, modelFactory: modelFactory)

        let formatName: String
        if loopImp.canHandle(filePath: filePath) {
            formatName = "LoopDB"
            loopImp.importHabitsFromFile(filePath)
        } else if rewireImp.canHandle(filePath: filePath) {
            formatName = "Rewire"
            rewireImp.importHabitsFromFile(filePath)
        } else if tickmateImp.canHandle(filePath: filePath) {
            formatName = "Tickmate"
            tickmateImp.importHabitsFromFile(filePath)
        } else if habitBullImp.canHandle(filePath: filePath) {
            formatName = "HabitBull"
            habitBullImp.importHabitsFromFile(filePath)
        } else {
            onFinished(Result(
                fileName: fileName,
                formatType: "Unknown",
                success: false,
                importedHabitCount: 0,
                message: "Unrecognized backup format"
            ))
            return
        }

        reminderScheduler?.rescheduleAllReminders(habitList)
        let added = max(0, habitList.size() - beforeCount)
        onFinished(Result(
            fileName: fileName,
            formatType: formatName,
            success: true,
            importedHabitCount: habitList.size(),
            message: "Imported \(formatName) data (\(habitList.size()) habits total, \(added) new)"
        ))
    }
}

/// Port of `AndroidDirFinder` / file layout helper.
public enum BackupDirectoryFinder {
    public static func backupsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("Backups", isDirectory: true)
    }

    public static func exportsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("Exports", isDirectory: true)
    }
}
