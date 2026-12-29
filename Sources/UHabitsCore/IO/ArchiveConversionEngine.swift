// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Canonical, version-independent backup representation supporting lossless conversion
/// between LoopDB SQLite, Loop CSV ZIP, Loop XML ZIP, JSON, Rewire DB, Tickmate DB, and HabitBull CSV.
public struct CanonicalBackup: Codable, Equatable, Sendable {
    public struct HabitRecord: Codable, Equatable, Sendable {
        public var uuid: String
        public var name: String
        public var question: String
        public var description: String
        public var category: String
        public var colorIndex: Int
        public var freqNum: Int
        public var freqDen: Int
        public var type: Int
        public var unit: String
        public var targetType: Int
        public var targetValue: Double
        public var isArchived: Bool
        public var position: Int
        public var reminderHour: Int?
        public var reminderMinute: Int?
        public var reminderDaysPacked: Int
        public var entries: [EntrySnapshot]

        public init(
            uuid: String,
            name: String,
            question: String = "",
            description: String = "",
            category: String = "",
            colorIndex: Int = 8,
            freqNum: Int = 1,
            freqDen: Int = 1,
            type: Int = 0,
            unit: String = "",
            targetType: Int = 0,
            targetValue: Double = 0.0,
            isArchived: Bool = false,
            position: Int = 0,
            reminderHour: Int? = nil,
            reminderMinute: Int? = nil,
            reminderDaysPacked: Int = 0,
            entries: [EntrySnapshot] = []
        ) {
            self.uuid = uuid
            self.name = name
            self.question = question
            self.description = description
            self.category = category
            self.colorIndex = colorIndex
            self.freqNum = freqNum
            self.freqDen = freqDen
            self.type = type
            self.unit = unit
            self.targetType = targetType
            self.targetValue = targetValue
            self.isArchived = isArchived
            self.position = position
            self.reminderHour = reminderHour
            self.reminderMinute = reminderMinute
            self.reminderDaysPacked = reminderDaysPacked
            self.entries = entries
        }
    }

    public struct EntrySnapshot: Codable, Equatable, Sendable {
        public var daysSince2000: Int
        public var timestampMillis: Int64
        public var value: Int
        public var notes: String

        public init(daysSince2000: Int, value: Int, notes: String = "") {
            self.daysSince2000 = daysSince2000
            self.timestampMillis = LocalDate(daysSince2000: daysSince2000).unixTime
            self.value = value
            self.notes = notes
        }

        public var date: LocalDate {
            LocalDate(daysSince2000: daysSince2000)
        }
    }

    public let formatVersion: Int
    public let generator: String
    public let exportedOnDay: Int
    public let habits: [HabitRecord]

    public init(
        formatVersion: Int = 1,
        generator: String = "UHabitsCore",
        exportedOnDay: Int = DateContext.getToday().daysSince2000,
        habits: [HabitRecord]
    ) {
        self.formatVersion = formatVersion
        self.generator = generator
        self.exportedOnDay = exportedOnDay
        self.habits = habits
    }

    public var totalEntries: Int {
        habits.reduce(0) { $0 + $1.entries.count }
    }

    public static func snapshot(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> CanonicalBackup {
        let records = habitList.allHabits().map { h -> HabitRecord in
            let entries = h.originalEntries.getKnown().map { e in
                EntrySnapshot(daysSince2000: e.date.daysSince2000, value: e.value, notes: e.notes)
            }
            return HabitRecord(
                uuid: h.uuid,
                name: h.name,
                question: h.question,
                description: h.description,
                category: h.category,
                colorIndex: h.color.paletteIndex,
                freqNum: h.frequency.numerator,
                freqDen: h.frequency.denominator,
                type: h.type.rawValue,
                unit: h.unit,
                targetType: h.targetType.rawValue,
                targetValue: h.targetValue,
                isArchived: h.isArchived,
                position: h.position,
                reminderHour: h.reminder?.hour,
                reminderMinute: h.reminder?.minute,
                reminderDaysPacked: h.reminder?.days.toInteger() ?? 0,
                entries: entries
            )
        }
        return CanonicalBackup(exportedOnDay: today.daysSince2000, habits: records)
    }

    /// Applies this canonical backup to a destination `HabitList` using the chosen conflict policy.
    @discardableResult
    public static func restore(
        _ backup: CanonicalBackup,
        into habitList: HabitList,
        modelFactory: ModelFactory,
        conflictPolicy: ConflictPolicy = .mergeByUUID
    ) -> RestoreResult {
        var created = 0
        var updated = 0
        var skipped = 0
        var entriesWritten = 0

        for item in backup.habits {
            let existing = habitList.getByUUID(item.uuid)
            if existing != nil && conflictPolicy == .skipExisting {
                skipped += 1
                continue
            }

            let target: Habit
            if let found = existing {
                target = found
                updated += 1
                if conflictPolicy == .replaceExisting {
                    target.originalEntries.clear()
                }
            } else {
                let h = modelFactory.buildHabit()
                h.uuid = item.uuid
                habitList.add(h)
                target = h
                created += 1
            }

            target.name = item.name
            target.question = item.question
            target.description = item.description
            target.category = item.category
            target.color = PaletteColor(item.colorIndex)
            target.frequency = Frequency(item.freqNum, item.freqDen)
            target.type = HabitType.fromInt(item.type)
            target.unit = item.unit
            target.targetType = NumericalHabitType.fromInt(item.targetType)
            target.targetValue = item.targetValue
            target.isArchived = item.isArchived
            target.position = item.position
            if let h = item.reminderHour, let m = item.reminderMinute, item.reminderDaysPacked != 0 {
                target.reminder = Reminder(
                    hour: h,
                    minute: m,
                    days: WeekdayList(packedList: item.reminderDaysPacked)
                )
            } else {
                target.reminder = nil
            }

            for snap in item.entries {
                target.originalEntries.add(Entry(
                    date: snap.date,
                    value: snap.value,
                    notes: snap.notes
                ))
                entriesWritten += 1
            }
            target.recompute()
            habitList.update(target)
        }
        habitList.resort()

        return RestoreResult(
            createdCount: created,
            updatedCount: updated,
            skippedCount: skipped,
            entriesWritten: entriesWritten
        )
    }

    public enum ConflictPolicy: String, CaseIterable, Sendable {
        case mergeByUUID
        case replaceExisting
        case skipExisting
    }

    public struct RestoreResult: Equatable, Sendable {
        public let createdCount: Int
        public let updatedCount: Int
        public let skippedCount: Int
        public let entriesWritten: Int
    }

    public func toJSONData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    public static func fromJSONData(_ data: Data) throws -> CanonicalBackup {
        try JSONDecoder().decode(CanonicalBackup.self, from: data)
    }
}

/// Reads any supported file on disk into a `CanonicalBackup`, validating integrity and normalizing fields.
public enum ArchiveConversionEngine {
    public enum SupportedSource: String, CaseIterable, Sendable {
        case loopSQLiteDB = "LoopDB"
        case loopCSVZip = "LoopCSVZip"
        case loopXMLZip = "LoopXMLZip"
        case canonicalJSON = "CanonicalJSON"
        case rewireSQLiteDB = "RewireDB"
        case tickmateSQLiteDB = "TickmateDB"
        case habitBullCSV = "HabitBullCSV"
        case unknown = "Unknown"
    }

    public struct ConversionOutcome: Equatable, Sendable {
        public let sourceFormat: SupportedSource
        public let backup: CanonicalBackup?
        public let warnings: [String]
        public let success: Bool
    }

    /// Detects the format of `filePath`, imports it into an isolated temporary memory model,
    /// and returns a clean `CanonicalBackup`.
    public static func readFile(at filePath: String) -> ConversionOutcome {
        let tempList = MemoryHabitList()
        let tempFactory = ModelFactory(habitList: tempList)
        let tempRunner = CommandRunner()
        let beforeCount = tempList.size()

        // 1. Canonical JSON
        if let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
           let canonical = try? CanonicalBackup.fromJSONData(data) {
            return ConversionOutcome(sourceFormat: .canonicalJSON, backup: canonical, warnings: [], success: true)
        }

        // 2. ZIP archive (CSV or XML)
        if filePath.lowercased().hasSuffix(".zip"),
           let zipData = try? Data(contentsOf: URL(fileURLWithPath: filePath)) {
            let entries = ZipReader.extractAll(zipData)
            if let xmlData = entries["Habits.xml"],
               let xmlText = String(data: xmlData, encoding: .utf8),
               let parsed = LoopXMLCodec.importXML(xmlText) {
                let created = LoopXMLCodec.applyArchive(parsed, to: tempList, modelFactory: tempFactory)
                let backup = CanonicalBackup.snapshot(habitList: tempList, today: parsed.exportDay)
                return ConversionOutcome(
                    sourceFormat: .loopXMLZip,
                    backup: backup,
                    warnings: created == 0 ? ["XML archive contained no habits"] : [],
                    success: !backup.habits.isEmpty
                )
            }
            let csvImp = LoopCSVArchiveImporter(habitList: tempList, modelFactory: tempFactory)
            if csvImp.canHandle(zipData: zipData) {
                let res = csvImp.importFromArchive(zipData)
                let backup = CanonicalBackup.snapshot(habitList: tempList)
                return ConversionOutcome(
                    sourceFormat: .loopCSVZip,
                    backup: backup,
                    warnings: res.skippedLines > 0 ? ["Skipped \(res.skippedLines) malformed lines"] : [],
                    success: backup.habits.count > 0
                )
            }
        }

        // 3. SQLite formats
        if let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)),
           FileExtensions.isSQLite3File(data: data) {
            let loopImp = LoopDBImporter(habitList: tempList, modelFactory: tempFactory, runner: tempRunner)
            if loopImp.canHandle(filePath: filePath) {
                loopImp.importHabitsFromFile(filePath)
                let backup = CanonicalBackup.snapshot(habitList: tempList)
                return ConversionOutcome(sourceFormat: .loopSQLiteDB, backup: backup, warnings: [], success: true)
            }
            let rewire = RewireDBImporter(habitList: tempList, modelFactory: tempFactory)
            if rewire.canHandle(filePath: filePath) {
                rewire.importHabitsFromFile(filePath)
                let backup = CanonicalBackup.snapshot(habitList: tempList)
                return ConversionOutcome(sourceFormat: .rewireSQLiteDB, backup: backup, warnings: [], success: true)
            }
            let tickmate = TickmateDBImporter(habitList: tempList, modelFactory: tempFactory)
            if tickmate.canHandle(filePath: filePath) {
                tickmate.importHabitsFromFile(filePath)
                let backup = CanonicalBackup.snapshot(habitList: tempList)
                return ConversionOutcome(sourceFormat: .tickmateSQLiteDB, backup: backup, warnings: [], success: true)
            }
        }

        // 4. HabitBull CSV
        let hb = HabitBullCSVImporter(habitList: tempList, modelFactory: tempFactory)
        if hb.canHandle(filePath: filePath) {
            hb.importHabitsFromFile(filePath)
            let backup = CanonicalBackup.snapshot(habitList: tempList)
            return ConversionOutcome(sourceFormat: .habitBullCSV, backup: backup, warnings: [], success: true)
        }

        _ = beforeCount
        return ConversionOutcome(
            sourceFormat: .unknown,
            backup: nil,
            warnings: ["File format could not be recognized"],
            success: false
        )
    }

    /// Normalizes a `CanonicalBackup` by fixing color bounds, sorting entries newest-first,
    /// deduplicating timestamps, and clamping invalid frequencies/targets.
    public static func normalize(_ backup: CanonicalBackup) -> (normalized: CanonicalBackup, fixesApplied: [String]) {
        var fixes: [String] = []
        let normalizedHabits: [CanonicalBackup.HabitRecord] = backup.habits.enumerated().map { idx, item in
            var copy = item
            if copy.colorIndex < 0 || copy.colorIndex >= PaletteColor.count {
                fixes.append("Clamped color index for \(copy.name)")
                copy.colorIndex = 0
            }
            if copy.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fixes.append("Filled missing name at position \(idx)")
                copy.name = "Habit \(idx + 1)"
            }
            if copy.freqNum <= 0 || copy.freqDen <= 0 || copy.freqNum > copy.freqDen {
                fixes.append("Reset invalid frequency for \(copy.name)")
                copy.freqNum = 1
                copy.freqDen = 1
            }
            if copy.targetValue < 0 || !copy.targetValue.isFinite {
                fixes.append("Clamped target value for \(copy.name)")
                copy.targetValue = 0.0
            }
            // Deduplicate entries by date keeping last occurrence, sort descending
            var byDay: [Int: CanonicalBackup.EntrySnapshot] = [:]
            for e in copy.entries {
                byDay[e.daysSince2000] = e
            }
            copy.entries = byDay.values.sorted { $0.daysSince2000 > $1.daysSince2000 }
            copy.position = idx
            return copy
        }
        return (CanonicalBackup(
            formatVersion: backup.formatVersion,
            generator: backup.generator,
            exportedOnDay: backup.exportedOnDay,
            habits: normalizedHabits
        ), fixes)
    }
}
