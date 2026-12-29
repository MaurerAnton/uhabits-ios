// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class DatabaseAndMigrationTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-db-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    // Port of SQLParserTest
    func testSQLParser() {
        let sql = """
        -- line comment;
        CREATE TABLE foo (id INTEGER);
        /* block ; comment */
        INSERT INTO foo VALUES (1);
        INSERT INTO foo VALUES (';not a split;');
        """
        let stmts = SQLParser.parse(sql)
        XCTAssertEqual(3, stmts.count)
        XCTAssertEqual("CREATE TABLE foo (id INTEGER)", stmts[0])
        XCTAssertEqual("INSERT INTO foo VALUES (1)", stmts[1])
        XCTAssertEqual("INSERT INTO foo VALUES (';not a split;')", stmts[2])
    }

    func testSQLiteSchemaAndRepositoriesCRUD() throws {
        let dbPath = tempDir.appendingPathComponent("test.db").path
        let db = try SQLiteDatabase(path: dbPath)
        defer { db.close() }
        try db.createSchema()
        XCTAssertEqual(DATABASE_VERSION, try db.getVersion())

        let habitRepo = HabitRepository(db: db)
        let entryRepo = EntryRepository(db: db)

        var data = HabitData(
            name: "Read",
            description: "Books",
            question: "Did you read?",
            freqNum: 3,
            freqDen: 7,
            color: 8,
            position: 0,
            reminderHour: 8,
            reminderMin: 30,
            reminderDays: 127,
            archived: 0,
            type: HabitType.yesNo.rawValue,
            targetValue: 0,
            targetType: NumericalHabitType.atLeast.rawValue,
            unit: "",
            uuid: "abc123",
            category: "Learning"
        )
        let id = try habitRepo.insert(data)
        data.id = id
        let loaded = try habitRepo.findAll()
        XCTAssertEqual(1, loaded.count)
        XCTAssertEqual("Read", loaded[0].name)
        XCTAssertEqual(3, loaded[0].freqNum)
        XCTAssertEqual(7, loaded[0].freqDen)
        XCTAssertEqual(8, loaded[0].reminderHour)
        XCTAssertEqual("Learning", loaded[0].category)

        data.name = "Read More"
        try habitRepo.update(data)
        XCTAssertEqual("Read More", try habitRepo.findAll()[0].name)

        // Entry CRUD
        let date = LocalDate(year: 2025, month: 5, day: 10)
        _ = try entryRepo.insert(EntryData(habitId: id, timestamp: date.unixTime, value: Entry.yesManual, notes: "Chapter 1"))
        let entries = try entryRepo.findAllByHabitId(id)
        XCTAssertEqual(1, entries.count)
        XCTAssertEqual(Entry.yesManual, entries[0].value)
        XCTAssertEqual("Chapter 1", entries[0].notes)

        try entryRepo.deleteByHabitIdAndTimestamp(habitId: id, timestamp: date.unixTime)
        XCTAssertTrue(try entryRepo.findAllByHabitId(id).isEmpty)

        try habitRepo.delete(id)
        XCTAssertTrue(try habitRepo.findAll().isEmpty)
    }

    // Port of MigrationTest & Version22Test
    func testMigrationFromVersion21To26() throws {
        let dbPath = tempDir.appendingPathComponent("legacy.db").path
        let db = try SQLiteDatabase(path: dbPath)
        defer { db.close() }

        // Build a v19 legacy database matching pre-v22 Loop schema
        try db.exec("""
        CREATE TABLE Habits (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT,
            description TEXT,
            question TEXT,
            freq_num INTEGER DEFAULT 1,
            freq_den INTEGER DEFAULT 1,
            color INTEGER DEFAULT 0,
            position INTEGER DEFAULT 0,
            reminder_hour INTEGER,
            reminder_min INTEGER,
            reminder_days INTEGER DEFAULT 0,
            highlight INTEGER DEFAULT 0,
            archived INTEGER DEFAULT 0,
            type INTEGER DEFAULT 0,
            target_value REAL DEFAULT 0.0,
            target_type INTEGER DEFAULT 0,
            unit TEXT DEFAULT ''
        );
        CREATE TABLE Repetitions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            habit INTEGER NOT NULL,
            timestamp INTEGER NOT NULL,
            value INTEGER NOT NULL
        );
        INSERT INTO Habits(name, description, question, freq_num, freq_den, color, position)
        VALUES ('Legacy', 'Old desc', 'Old q', 1, 1, 25, 0);
        INSERT INTO Repetitions(habit, timestamp, value) VALUES (1, 1420070400000, 2);
        INSERT INTO Repetitions(habit, timestamp, value) VALUES (1, 1420070400000, 2);
        INSERT INTO Repetitions(habit, timestamp, value) VALUES (999, 1420070400000, 2);
        PRAGMA user_version = 19;
        """)

        try db.migrateTo(26)
        XCTAssertEqual(26, try db.getVersion())

        let habits = try HabitRepository(db: db).findAll()
        XCTAssertEqual(1, habits.count)
        XCTAssertEqual(0, habits[0].color) // color 25 clamped to 0 by migration 21
        XCTAssertNotNil(habits[0].uuid)
        let reps = try EntryRepository(db: db).findAllByHabitId(1)
        XCTAssertEqual(1, reps.count) // duplicate & orphan removed by migration 22
    }

    func testSQLiteHabitListEndToEndPersistence() throws {
        let dbPath = tempDir.appendingPathComponent("loop.db").path
        let db = try SQLiteDatabase(path: dbPath)
        try db.createSchema()

        let list = SQLiteHabitList(database: db)
        let factory = ModelFactory(habitList: list)
        let fixtures = HabitFixtures(modelFactory: factory, habitList: list)
        let today = LocalDate(year: 2025, month: 6, day: 15)
        DateContext.setToday(today)
        defer { DateContext.resetToday() }

        let habit = fixtures.createLongHabit()
        XCTAssertNotNil(habit.id)
        XCTAssertEqual(1, list.size())
        XCTAssertEqual(3, habit.frequency.numerator)
        XCTAssertEqual(7, habit.frequency.denominator)
        let scoreBefore = habit.scores[today].value
        XCTAssertGreaterThan(scoreBefore, 0.1)
        db.close()

        // Reopen and verify persistence
        let db2 = try SQLiteDatabase(path: dbPath)
        defer { db2.close() }
        let list2 = SQLiteHabitList(database: db2)
        XCTAssertEqual(1, list2.size())
        let reloaded = list2.getByPosition(0)!
        XCTAssertEqual("Meditate", reloaded.name)
        XCTAssertEqual(43, reloaded.originalEntries.count)
        reloaded.recompute()
        XCTAssertEqual(scoreBefore, reloaded.scores[today].value, accuracy: 1e-6)
    }

    func testAutoBackupAndDatabaseMaintenance() throws {
        let dbPath = tempDir.appendingPathComponent("main.db").path
        let db = try SQLiteDatabase(path: dbPath)
        try db.createSchema()
        db.close()

        let backupDir = tempDir.appendingPathComponent("backups").path
        let autoBackup = AutoBackup(backupDir: backupDir)
        let today = LocalDate(year: 2025, month: 7, day: 1)
        let created = autoBackup.runBackupIfNeeded(from: dbPath, today: today)
        XCTAssertNotNil(created)
        XCTAssertTrue(FileManager.default.fileExists(atPath: created!))
        XCTAssertEqual(1, autoBackup.listBackups().count)

        // Calling again on same day should not duplicate
        let again = autoBackup.runBackupIfNeeded(from: dbPath, today: today)
        XCTAssertEqual(created, again)
        XCTAssertEqual(1, autoBackup.listBackups().count)

        let zipData = autoBackup.createConsolidatedArchive(today: today)
        XCTAssertFalse(zipData.isEmpty)

        // Inspect database health
        let db2 = try SQLiteDatabase(path: dbPath)
        defer { db2.close() }
        let report = DatabaseMaintenance.audit(database: db2)
        XCTAssertTrue(report.integrityOk)
        XCTAssertEqual(26, report.schemaVersion)
        XCTAssertTrue(report.isClean)
        let plan = DatabaseMaintenance.planMigrations(fromVersion: 21, target: 26)
        XCTAssertEqual([22, 23, 24, 25, 26], plan.steps)
    }
}
