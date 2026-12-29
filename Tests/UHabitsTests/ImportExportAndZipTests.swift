// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class ImportExportAndZipTests: XCTestCase {
    private var tempDir: URL!
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private var commandRunner: CommandRunner!
    private var fixtures: HabitFixtures!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-io-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let today = LocalDate(year: 2025, month: 3, day: 15)
        DateContext.setToday(today)
        DateContext.setFirstWeekday(.sunday)
        habitList = MemoryHabitList()
        modelFactory = ModelFactory(habitList: habitList)
        commandRunner = CommandRunner()
        fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    func testCSVCodecEscapingAndParsing() {
        let row = ["Hello, world", "She said \"hi\"", "line1\nline2", "simple"]
        let line = CSVCodec.formatLine(row).trimmingCharacters(in: .newlines)
        XCTAssertEqual("\"Hello, world\",\"She said \"\"hi\"\"\",\"line1\nline2\",simple", line)
        let parsed = CSVCodec.parseLine(line)
        XCTAssertEqual(["Hello, world", "She said \"hi\"", "line1\nline2", "simple"], parsed)
    }

    func testZipWriterAndReaderRoundTrip() {
        let zip = ZipWriter()
        let payload1 = String(repeating: "Loop Habit Tracker CSV Data! ", count: 200)
        let payload2 = "Date,Value\n2025-01-01,YES_MANUAL\n"
        zip.addEntry("001 Big File/Notes.txt", payload1)
        zip.addEntry("small.csv", payload2)
        let data = zip.toBytes()
        XCTAssertGreaterThan(data.count, 4)
        // Verify PK signature
        XCTAssertEqual([0x50, 0x4B], Array(data.prefix(2)))

        let extracted = ZipReader.extractAll(data)
        XCTAssertEqual(2, extracted.count)
        XCTAssertEqual(payload2, String(data: extracted["small.csv"] ?? Data(), encoding: .utf8))
        XCTAssertEqual(payload1, String(data: extracted["001 Big File/Notes.txt"] ?? Data(), encoding: .utf8))
    }

    // Port of HabitsCSVExporterTest
    func testHabitsCSVExporter() throws {
        let h = fixtures.createShortHabit()
        let exporter = HabitsCSVExporter(allHabits: habitList, selectedHabits: [h])
        let archive = exporter.writeArchive()
        XCTAssertFalse(archive.isEmpty)

        let files = ZipReader.extractAll(archive)
        XCTAssertNotNil(files["Habits.csv"])
        XCTAssertNotNil(files["Scores.csv"])
        XCTAssertNotNil(files["Checkmarks.csv"])
        XCTAssertNotNil(files["001 Wake up early/Scores.csv"])
        XCTAssertNotNil(files["001 Wake up early/Checkmarks.csv"])

        let habitsCSV = String(data: files["Habits.csv"] ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(habitsCSV.contains("Position,Name,Type,Question,Description"))
        XCTAssertTrue(habitsCSV.contains("Wake up early"))
        XCTAssertTrue(habitsCSV.contains("2,3"))

        let checkmarksCSV = String(data: files["001 Wake up early/Checkmarks.csv"] ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(checkmarksCSV.hasPrefix("Date,Value,Notes"))
        XCTAssertTrue(checkmarksCSV.contains("YES_MANUAL"))
        XCTAssertTrue(checkmarksCSV.contains("\"\"\"Vacation\"\"\""))
    }

    func testLoopCSVArchiveRoundTrip() throws {
        let h = fixtures.createShortHabit()
        let archive = HabitsCSVExporter(allHabits: habitList, selectedHabits: [h]).writeArchive()

        let targetList = MemoryHabitList()
        let targetFactory = ModelFactory(habitList: targetList)
        let importer = LoopCSVArchiveImporter(habitList: targetList, modelFactory: targetFactory)
        XCTAssertTrue(importer.canHandle(zipData: archive))
        let result = importer.importFromArchive(archive)
        XCTAssertEqual(1, result.importedHabits)
        XCTAssertGreaterThanOrEqual(result.importedEntries, 10)

        let imported = targetList.getByPosition(0)
        XCTAssertNotNil(imported)
        XCTAssertEqual("Wake up early", imported?.name)
        XCTAssertEqual(Frequency(2, 3), imported?.frequency)
        XCTAssertEqual(Entry.yesManual, imported?.originalEntries.get(DateContext.getToday()).value)
    }

    // Port of ImportTest.testHabitBullCSV
    func testHabitBullCSVImporter() {
        let csv = ThirdPartyDatabaseBuilder.sampleHabitBullCSV()
        let importer = HabitBullCSVImporter(habitList: habitList, modelFactory: modelFactory)
        XCTAssertTrue(importer.canHandle(filePath: "/nonexistent"))
        // Import directly from text equivalent
        let tmp = tempDir.appendingPathComponent("habitbull.csv")
        try? csv.write(to: tmp, atomically: true, encoding: .utf8)
        XCTAssertTrue(importer.canHandle(filePath: tmp.path))
        importer.importHabitsFromFile(tmp.path)

        XCTAssertEqual(2, habitList.size())
        let water = habitList.getByPosition(0)
        XCTAssertEqual("Drink Water", water?.name)
        XCTAssertEqual("Health", water?.category)
        XCTAssertEqual(HabitType.yesNo, water?.type)
        XCTAssertEqual(Entry.yesManual, water?.originalEntries.get(LocalDate(year: 2025, month: 1, day: 1)).value)
        XCTAssertEqual("Forgot", water?.originalEntries.get(LocalDate(year: 2025, month: 1, day: 2)).notes)

        let pushups = habitList.getByPosition(1)
        XCTAssertEqual("Pushups", pushups?.name)
        XCTAssertEqual(HabitType.numerical, pushups?.type)
        XCTAssertEqual(20_000, pushups?.originalEntries.get(LocalDate(year: 2025, month: 1, day: 1)).value)
    }

    func testHabitBullSlashDateImport() {
        let tmp = tempDir.appendingPathComponent("slash.csv")
        try? ThirdPartyDatabaseBuilder.sampleHabitBullSlashCSV().write(to: tmp, atomically: true, encoding: .utf8)
        let importer = HabitBullCSVImporter(habitList: habitList, modelFactory: modelFactory)
        importer.importHabitsFromFile(tmp.path)
        XCTAssertEqual(1, habitList.size())
        let j = habitList.getByPosition(0)
        XCTAssertEqual("Journal", j?.name)
        XCTAssertEqual(Entry.yesManual, j?.originalEntries.get(LocalDate(year: 2025, month: 1, day: 10)).value)
    }

    // Port of ImportTest.testRewireDB
    func testRewireDBImporter() throws {
        let path = tempDir.appendingPathComponent("rewire.db").path
        let db = try ThirdPartyDatabaseBuilder.createRewireDatabase(at: path)
        try db.run("INSERT INTO UNIT(_id, name) VALUES (1, 'days')")
        try db.run("""
            INSERT INTO habits(_id, name, description, schedule, active_days, repeating_count, days, period)
            VALUES (1, 'Wake up early', 'Morning', 0, '1,3,5', 1, 1, 0)
            """)
        try db.run("""
            INSERT INTO habits(_id, name, description, schedule, active_days, repeating_count, days, period)
            VALUES (2, 'brush teeth', '', 1, NULL, 1, 3, 0)
            """)
        try db.run("INSERT INTO checkins(habit_id, date, type) VALUES (1, '20160118', 2)")
        try db.run("INSERT INTO checkins(habit_id, date, type) VALUES (1, '20160128', 2)")
        try db.run("INSERT INTO reminders(habit_id, time, active_days) VALUES (2, 480, '1,2,3,4,5')")
        db.close()

        let importer = RewireDBImporter(habitList: habitList, modelFactory: modelFactory)
        XCTAssertTrue(importer.canHandle(filePath: path))
        importer.importHabitsFromFile(path)

        XCTAssertEqual(2, habitList.size())
        let h0 = habitList.getByPosition(0)!
        XCTAssertEqual("Wake up early", h0.name)
        XCTAssertEqual(Frequency(3, 7), h0.frequency)
        XCTAssertFalse(h0.hasReminder())
        XCTAssertEqual(Entry.yesManual, h0.originalEntries.get(LocalDate(year: 2016, month: 1, day: 18)).value)
        XCTAssertEqual(Entry.yesManual, h0.originalEntries.get(LocalDate(year: 2016, month: 1, day: 28)).value)

        let h1 = habitList.getByPosition(1)!
        XCTAssertEqual("brush teeth", h1.name)
        XCTAssertEqual(Frequency(3, 7), h1.frequency)
        XCTAssertEqual(8, h1.reminder?.hour)
        XCTAssertEqual(0, h1.reminder?.minute)
        // Rewire active_days 1..5 maps to Monday..Friday in Loop bitmask (Sun=0, Mon=1..Fri=5, Sat=6)
        XCTAssertEqual(WeekdayPickerLogic.selectWeekdaysOnly(), h1.reminder?.days.toInteger())
    }

    // Port of ImportTest.testTickmateDB
    func testTickmateDBImporter() throws {
        let path = tempDir.appendingPathComponent("tickmate.db").path
        let db = try ThirdPartyDatabaseBuilder.createTickmateDatabase(at: path)
        try db.run("INSERT INTO groups(_id, name, \"order\") VALUES (1, 'Exercise', 0)")
        try db.run("INSERT INTO tracks(_id, name, description) VALUES (1, 'I love you', '')")
        try db.run("INSERT INTO tracks(_id, name, description) VALUES (2, 'Sport', '')")
        try db.run("INSERT INTO tracks(_id, name, description) VALUES (3, 'Vegan', '')")
        try db.run("INSERT INTO track2groups(_track_id, _group_id) VALUES (2, 1)")
        try db.run("INSERT INTO track2groups(_track_id, _group_id) VALUES (3, 1)")
        try db.run("INSERT INTO ticks(_track_id, year, month, day) VALUES (3, 2016, 2, 18)") // 0-indexed month 2 = March
        db.close()

        let importer = TickmateDBImporter(habitList: habitList, modelFactory: modelFactory)
        XCTAssertTrue(importer.canHandle(filePath: path))
        importer.importHabitsFromFile(path)

        XCTAssertEqual(3, habitList.size())
        XCTAssertEqual("", habitList.getByPosition(0)?.category)
        XCTAssertEqual("Exercise", habitList.getByPosition(1)?.category)
        let vegan = habitList.getByPosition(2)!
        XCTAssertEqual("Vegan", vegan.name)
        XCTAssertEqual("Exercise", vegan.category)
        XCTAssertEqual(Entry.yesManual, vegan.originalEntries.get(LocalDate(year: 2016, month: 3, day: 18)).value)
        XCTAssertEqual(Entry.unknown, vegan.originalEntries.get(LocalDate(year: 2016, month: 3, day: 14)).value)
    }

    // Port of ImportTest.testLoopDB
    func testLoopDBImporter() throws {
        let path = tempDir.appendingPathComponent("loop.db").path
        let sourceDB = try SQLiteDatabase(path: path)
        try sourceDB.createSchema()
        let repo = HabitRepository(db: sourceDB)
        let entryRepo = EntryRepository(db: sourceDB)
        let id = try repo.insert(HabitData(
            name: "Wake up early",
            freqNum: 3,
            freqDen: 7,
            color: 3,
            position: 0,
            uuid: "loop-uuid-1"
        ))
        let d1 = LocalDate(year: 2016, month: 3, day: 14)
        let d2 = LocalDate(year: 2016, month: 3, day: 16)
        let d3 = LocalDate(year: 2016, month: 3, day: 17)
        _ = try entryRepo.insert(EntryData(habitId: id, timestamp: d1.unixTime, value: Entry.yesManual, notes: "Good"))
        _ = try entryRepo.insert(EntryData(habitId: id, timestamp: d2.unixTime, value: Entry.yesManual, notes: ""))
        _ = try entryRepo.insert(EntryData(habitId: id, timestamp: d3.unixTime, value: Entry.no, notes: ""))
        sourceDB.close()

        let importer = LoopDBImporter(habitList: habitList, modelFactory: modelFactory, runner: commandRunner)
        XCTAssertTrue(importer.canHandle(filePath: path))
        importer.importHabitsFromFile(path)

        XCTAssertEqual(1, habitList.size())
        let habit = habitList.getByPosition(0)!
        XCTAssertEqual("Wake up early", habit.name)
        XCTAssertEqual(Frequency(3, 7), habit.frequency)
        XCTAssertEqual(Entry.yesManual, habit.originalEntries.get(d1).value)
        XCTAssertEqual("Good", habit.originalEntries.get(d1).notes)
        XCTAssertEqual(Entry.yesManual, habit.originalEntries.get(d2).value)
        XCTAssertEqual(Entry.no, habit.originalEntries.get(d3).value)
    }

    func testLoopXMLAndJSONAndICSRoundTrip() throws {
        let h = fixtures.createNumericalHabit()
        h.name = "Run & Sprint <Fast>"
        h.reminder = Reminder(hour: 7, minute: 15, days: WeekdayList([true, true, true, true, true, false, false]))
        habitList.update(h)

        // XML round-trip
        let xml = LoopXMLCodec.exportXML(habitList: habitList)
        XCTAssertTrue(xml.contains("Run &amp; Sprint &lt;Fast&gt;"))
        let parsedXML = LoopXMLCodec.importXML(xml)
        XCTAssertNotNil(parsedXML)
        XCTAssertEqual(1, parsedXML?.habits.count)
        XCTAssertEqual("Run & Sprint <Fast>", parsedXML?.habits[0].name)
        XCTAssertEqual(7, parsedXML?.habits[0].reminderHour)

        let targetList1 = MemoryHabitList()
        let targetFactory1 = ModelFactory(habitList: targetList1)
        let xmlImport = LoopXMLCodec.applyArchive(parsedXML!, to: targetList1, modelFactory: targetFactory1)
        XCTAssertEqual(1, xmlImport)
        XCTAssertEqual(8, targetList1.getByPosition(0)?.originalEntries.count)

        // JSON round-trip
        let jsonData = try JSONArchiveCodec.encode(habitList: habitList)
        let decoded = try JSONArchiveCodec.decode(jsonData)
        XCTAssertEqual(1, decoded.habits.count)
        XCTAssertEqual("Run & Sprint <Fast>", decoded.habits[0].name)
        let targetList2 = MemoryHabitList()
        let targetFactory2 = ModelFactory(habitList: targetList2)
        let jsonImport = JSONArchiveCodec.importArchive(decoded, into: targetList2, modelFactory: targetFactory2)
        XCTAssertEqual(1, jsonImport)
        XCTAssertEqual(8, targetList2.getByPosition(0)?.originalEntries.count)

        // ICS export
        let ics = ICSCalendarExporter.exportICS(habits: habitList.allHabits())
        XCTAssertTrue(ics.hasPrefix("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(ics.contains("BEGIN:VEVENT"))
        XCTAssertTrue(ics.contains("RRULE:FREQ=WEEKLY;BYDAY=SU,MO,TU,WE,TH"))
        XCTAssertTrue(ics.contains("END:VCALENDAR"))
    }

    func testFileExtensionsAndPortabilityService() throws {
        XCTAssertEqual("db", FileExtensions.getExtension("/tmp/Loop Habits.db"))
        XCTAssertEqual("/tmp/Loop Habits", FileExtensions.removeExtension("/tmp/Loop Habits.db"))
        let sqliteHeader = Data("SQLite format 3\0rest".utf8)
        XCTAssertTrue(FileExtensions.isSQLite3File(data: sqliteHeader))
        XCTAssertFalse(FileExtensions.isSQLite3File(data: Data("not sqlite".utf8)))

        // Full portability export/import
        _ = fixtures.createShortHabit()
        _ = fixtures.createNumericalHabit()
        let dbPath = tempDir.appendingPathComponent("port.db").path
        let db = try SQLiteDatabase(path: dbPath)
        try db.createSchema()
        let sqlList = SQLiteHabitList(database: db)
        let sqlFactory = ModelFactory(habitList: sqlList)
        let h = sqlFactory.buildHabit()
        h.name = "Meditate"
        h.originalEntries.add(Entry(date: DateContext.getToday(), value: Entry.yesManual))
        commandRunner.run(CreateHabitCommand(modelFactory: sqlFactory, habitList: sqlList, habit: h))
        db.close()

        let service = DataPortabilityService(
            dbPath: dbPath,
            habitList: sqlList,
            modelFactory: sqlFactory,
            commandRunner: commandRunner
        )
        let outDir = tempDir.appendingPathComponent("exports")
        let csvOut = try service.exportData(format: .csvArchive, outputDirectory: outDir)
        XCTAssertEqual("zip", (csvOut.filename as NSString).pathExtension)
        let jsonOut = try service.exportData(format: .jsonArchive, outputDirectory: outDir)
        XCTAssertEqual("json", (jsonOut.filename as NSString).pathExtension)
        let xmlOut = try service.exportData(format: .xmlArchive, outputDirectory: outDir)
        XCTAssertEqual("zip", (xmlOut.filename as NSString).pathExtension)
        let mdOut = try service.exportData(format: .markdownReport, outputDirectory: outDir)
        XCTAssertEqual("md", (mdOut.filename as NSString).pathExtension)
        let dbOut = try service.exportData(format: .databaseBackup, outputDirectory: outDir)
        XCTAssertEqual("db", (dbOut.filename as NSString).pathExtension)

        let freshList = MemoryHabitList()
        let freshFactory = ModelFactory(habitList: freshList)
        let freshService = DataPortabilityService(
            dbPath: dbPath,
            habitList: freshList,
            modelFactory: freshFactory,
            commandRunner: commandRunner
        )
        let importCsv = freshService.importData(from: csvOut.url!)
        XCTAssertTrue(importCsv.success)
        XCTAssertEqual(1, importCsv.habitCountAfter)
    }
}
