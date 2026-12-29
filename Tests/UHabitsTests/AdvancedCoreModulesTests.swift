// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class AdvancedCoreModulesTests: XCTestCase {
    private var tempDir: URL!
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private var commandRunner: CommandRunner!
    private var preferences: Preferences!
    private let today = LocalDate(year: 2025, month: 6, day: 15)

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-adv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        DateContext.setToday(today)
        DateContext.setFirstWeekday(.sunday)
        habitList = MemoryHabitList()
        modelFactory = ModelFactory(habitList: habitList)
        commandRunner = CommandRunner()
        preferences = Preferences(storage: MemoryPreferencesStorage())
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    func testMultiHabitCSVAndSingleHabitCSVParser() {
        let matrixCSV = """
        Date,Meditate,Run,Reading,
        2025-06-15,YES_MANUAL,2500,YES_MANUAL,
        2025-06-14,NO,1000,SKIP,
        invalid-date,YES_MANUAL,0,NO,
        """
        let parsed = MultiHabitMatrixParser.parse(matrixCSV)
        XCTAssertEqual(["Meditate", "Run", "Reading"], parsed.habitNames)
        XCTAssertEqual(2, parsed.rowCount)
        XCTAssertEqual(1, parsed.parseWarnings.count)
        XCTAssertEqual(.yesManual, MultiHabitMatrixParser.decodeEntryToken("YES_MANUAL"))
        XCTAssertEqual(.yesAuto, MultiHabitMatrixParser.decodeEntryToken("YES_AUTO"))
        XCTAssertEqual(.skip, MultiHabitMatrixParser.decodeEntryToken("SKIP"))
        XCTAssertEqual(.no, MultiHabitMatrixParser.decodeEntryToken("NO"))
        XCTAssertEqual(.unknown, MultiHabitMatrixParser.decodeEntryToken("UNKNOWN"))
        XCTAssertEqual(2500, MultiHabitMatrixParser.decodeEntryToken("2500"))

        let singleCSV = """
        Date,Value,Notes
        2025-06-15,YES_MANUAL,"Great session, felt calm"
        2025-06-14,NO,
        bad-row
        """
        let single = SingleHabitCheckmarksCSV.parse(singleCSV)
        XCTAssertEqual(2, single.entries.count)
        XCTAssertEqual(1, single.invalidLines)
        XCTAssertEqual("Great session, felt calm", single.entries[0].notes)
        let reencoded = SingleHabitCheckmarksCSV.serialize(single.entries)
        let reparsed = SingleHabitCheckmarksCSV.parse(reencoded)
        XCTAssertEqual(single.entries, reparsed.entries)

        let diag = CSVValidationDiagnostics.analyze(matrixCSV)
        XCTAssertEqual("LoopMultiHabitMatrixCSV", diag.detectedFormat)
        XCTAssertEqual(4, diag.totalRows)
    }

    func testSQLiteBatchRepositoryAndQueryBuilder() throws {
        let dbPath = tempDir.appendingPathComponent("batch.db").path
        let db = try SQLiteDatabase(path: dbPath)
        defer { db.close() }
        try db.createSchema()

        let batch = SQLiteBatchRepository(database: db)
        let habitRepo = HabitRepository(db: db)
        var h = HabitData(name: "Water", freqNum: 1, freqDen: 1, color: 9, unit: "L", type: 1, targetValue: 2.0, uuid: "water-1")
        h.reminderHour = 9
        h.reminderMin = 0
        h.reminderDays = 127
        let id = try habitRepo.insert(h)
        h.id = id

        let entries = [
            Entry(date: today, value: 2500, notes: "Good"),
            Entry(date: today.minus(1), value: 2000, notes: ""),
            Entry(date: today.minus(2), value: 1500, notes: "Light")
        ]
        let inserted = try batch.replaceEntries(forHabitId: id, with: entries)
        XCTAssertEqual(3, inserted)

        let fetched = try batch.entries(forHabitId: id, from: today.minus(5), to: today)
        XCTAssertEqual(3, fetched.count)
        XCTAssertEqual(2500, fetched[0].value)

        let sum = try batch.numericSum(forHabitId: id, from: today.minus(5), to: today)
        XCTAssertEqual(6000, sum)

        let counts = try batch.repetitionCountsByHabit()
        XCTAssertEqual(3, counts[id])

        let withRem = try batch.habitsWithReminders()
        XCTAssertEqual(1, withRem.count)
        XCTAssertEqual("Water", withRem[0].name)

        let q = SQLiteQueryBuilder()
            .select("id, name")
            .from("Habits")
            .whereClause("archived = ?", bind: [.int(0)])
            .orderBy("position ASC")
            .limit(10)
            .build()
        let rows = try db.query(q.sql, bind: q.bind) { $0.text(1) }
        XCTAssertEqual(["Water"], rows)

        let script = try batch.dumpSQLScript()
        XCTAssertTrue(script.contains("INSERT INTO Habits"))
        XCTAssertTrue(script.contains("INSERT INTO Repetitions"))
    }

    func testCanonicalBackupConversionAcrossFormats() throws {
        let runner = CommandRunner()
        _ = SyntheticDatasetGenerator.populate(
            habitList: habitList,
            modelFactory: modelFactory,
            habitCount: 4,
            days: 30,
            seed: 7,
            today: today
        )
        XCTAssertEqual(4, habitList.size())
        let snap = CanonicalBackup.snapshot(habitList: habitList, today: today)
        XCTAssertEqual(4, snap.habits.count)
        XCTAssertGreaterThan(snap.totalEntries, 20)

        // Write canonical JSON and read it back via ArchiveConversionEngine
        let jsonURL = tempDir.appendingPathComponent("canonical.json")
        try snap.toJSONData().write(to: jsonURL)
        let outcome = ArchiveConversionEngine.readFile(at: jsonURL.path)
        XCTAssertTrue(outcome.success)
        XCTAssertEqual(.canonicalJSON, outcome.sourceFormat)
        XCTAssertEqual(snap.habits.count, outcome.backup?.habits.count)

        // Normalize malformed backup
        let badRecord = CanonicalBackup.HabitRecord(
            uuid: "bad-1",
            name: "   ",
            colorIndex: 99,
            freqNum: 5,
            freqDen: 2,
            targetValue: -10.0,
            entries: [
                CanonicalBackup.EntrySnapshot(daysSince2000: 10, value: 2000),
                CanonicalBackup.EntrySnapshot(daysSince2000: 10, value: 3000)
            ]
        )
        let norm = ArchiveConversionEngine.normalize(CanonicalBackup(habits: [badRecord]))
        XCTAssertGreaterThanOrEqual(norm.fixesApplied.count, 4)
        XCTAssertEqual(0, norm.normalized.habits[0].colorIndex)
        XCTAssertEqual(1, norm.normalized.habits[0].freqNum)
        XCTAssertEqual(1, norm.normalized.habits[0].freqDen)
        XCTAssertEqual(0.0, norm.normalized.habits[0].targetValue)
        XCTAssertEqual(1, norm.normalized.habits[0].entries.count)
        XCTAssertEqual(3000, norm.normalized.habits[0].entries[0].value)

        // Restore with merge / skip / replace policies
        let fresh = MemoryHabitList()
        let freshFactory = ModelFactory(habitList: fresh)
        let r1 = CanonicalBackup.restore(snap, into: fresh, modelFactory: freshFactory, conflictPolicy: .mergeByUUID)
        XCTAssertEqual(4, r1.createdCount)
        let r2 = CanonicalBackup.restore(snap, into: fresh, modelFactory: freshFactory, conflictPolicy: .skipExisting)
        XCTAssertEqual(4, r2.skippedCount)
        let r3 = CanonicalBackup.restore(snap, into: fresh, modelFactory: freshFactory, conflictPolicy: .replaceExisting)
        XCTAssertEqual(4, r3.updatedCount)
    }

    func testWidgetProvidersAndUpdateScheduler() {
        let fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
        let h1 = fixtures.createLongHabit()
        h1.reminder = Reminder(hour: 8, minute: 0, days: .everyDay)
        let h2 = HabitFixtures(modelFactory: modelFactory, habitList: habitList).createNumericalHabit()
        h2.reminder = Reminder(hour: 18, minute: 30, days: WeekdayPickerLogic.selectWeekdaysOnly() > 0 ? WeekdayList(packedList: WeekdayPickerLogic.selectWeekdaysOnly()) : .everyDay)
        habitList.update([h1, h2])

        let wp = WidgetPreferences(storage: MemoryPreferencesStorage())
        wp.scoreHabitId = h1.id
        wp.historyHabitId = h1.id
        wp.targetHabitId = h2.id
        wp.historyColumnCount = 14

        let bundle = WidgetBundleSnapshot.build(
            habitList: habitList,
            widgetPrefs: wp,
            preferences: preferences,
            today: today
        )
        XCTAssertEqual(2, bundle.list.totalHabits)
        XCTAssertEqual(14, bundle.list.checkmarkCount)
        XCTAssertTrue(bundle.score.hasHabit)
        XCTAssertEqual("Meditate", bundle.score.habitName)
        XCTAssertEqual(14, bundle.history.series.count)
        XCTAssertTrue(bundle.target.hasHabit)
        XCTAssertEqual("Run", bundle.target.habitName)
        XCTAssertGreaterThan(bundle.target.progressRatio, 0.0)

        let sched = WidgetUpdateScheduler(storage: MemoryPreferencesStorage())
        XCTAssertTrue(sched.shouldRefresh(at: 1_000_000))
        sched.recordUpdate(timestampMillis: 1_000_000)
        XCTAssertFalse(sched.shouldRefresh(at: 1_000_000 + 60_000))
        XCTAssertTrue(sched.shouldRefresh(at: 1_000_000 + 20 * 60_000))
        sched.recordSnapshotDay(today)
        XCTAssertEqual(today, sched.lastSnapshotDay)
        let nextMs = WidgetUpdateScheduler.nextRefreshTimestamp(afterMillis: 1_000_000)
        XCTAssertGreaterThan(nextMs, 1_000_000)
    }

    func testInsightsPredictiveSchedulerAndFormattingUtils() {
        let fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
        let h = fixtures.createLongHabit()
        let num = HabitFixtures(modelFactory: modelFactory, habitList: habitList).createNumericalHabit()
        habitList.add(num)
        habitList.add(h)

        let metrics = HabitInsightsEngine.consistencyMetrics(for: h, windowDays: 30, today: today)
        XCTAssertGreaterThan(metrics.expectedDays, 20)
        XCTAssertGreaterThanOrEqual(metrics.completionRate, 0.0)
        XCTAssertLessThanOrEqual(metrics.completionRate, 1.0)

        let risk = HabitInsightsEngine.assessBreakRisk(for: h, today: today)
        XCTAssertGreaterThanOrEqual(risk.riskScore, 0.0)
        XCTAssertLessThanOrEqual(risk.riskScore, 1.0)

        let recs = HabitInsightsEngine.recommendations(habitList: habitList, today: today)
        XCTAssertFalse(recs.isEmpty)

        let numStats = HabitInsightsEngine.numericalSummary(for: num)
        XCTAssertEqual(8, numStats.count)
        XCTAssertGreaterThan(numStats.maxValue, numStats.minValue)

        let opt = PredictiveScheduler.optimizeSchedule(for: h, anchorHabit: num, windowDays: 60, today: today)
        XCTAssertEqual(7, opt.suggestions.count)
        XCTAssertEqual(7, opt.sevenDayForecast.count)

        let co = PredictiveScheduler.coOccurrenceMatrix(habitA: h, habitB: num, windowDays: 30, today: today)
        XCTAssertGreaterThanOrEqual(co.jaccard, 0.0)
        XCTAssertLessThanOrEqual(co.jaccard, 1.0)

        let pacing = PacingCalculator.evaluate(habit: h, firstWeekday: .sunday, today: today)
        XCTAssertGreaterThan(pacing.weeklyTarget, 0.0)

        // Text parsing utilities
        XCTAssertEqual(.daily, HabitParsingUtils.parseFrequency("Every day"))
        XCTAssertEqual(Frequency(1, 5), HabitParsingUtils.parseFrequency("every 5 days"))
        XCTAssertEqual(Frequency(3, 7), HabitParsingUtils.parseFrequency("3 times per week"))
        XCTAssertEqual(Frequency(2, 30), HabitParsingUtils.parseFrequency("2 times per month"))
        XCTAssertEqual(Frequency(2, 5), HabitParsingUtils.parseFrequency("2/5"))
        XCTAssertEqual(WeekdayPickerLogic.selectWeekdaysOnly(), HabitParsingUtils.parseWeekdays("weekdays").toInteger())
        XCTAssertEqual(20, HabitParsingUtils.parseTimeOfDay("8:30 PM")?.hour)
        XCTAssertEqual(30, HabitParsingUtils.parseTimeOfDay("8:30 PM")?.minute)
        XCTAssertEqual(LocalDate(year: 2025, month: 3, day: 15), HabitParsingUtils.parseFlexibleDate("03/15/2025"))
        XCTAssertEqual(LocalDate(year: 2025, month: 3, day: 15), HabitParsingUtils.parseFlexibleDate("2025-03-15"))

        XCTAssertEqual("2 weeks", LoopFormatters.formatDurationDays(14))
        XCTAssertEqual("1 year", LoopFormatters.formatDurationDays(365))
        XCTAssertEqual("+5%", LoopFormatters.formatSignedPercent(0.05))
        XCTAssertEqual("8:30 PM", LoopFormatters.formatTime12Wrapped(hour: 20, minute: 30))
    }
}

private extension LoopFormatters {
    static func formatTime12Wrapped(hour: Int, minute: Int) -> String {
        formatTime12h(hour: hour, minute: minute)
    }
}
