// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class ValidatorStreakFilterTests: XCTestCase {
    private var tempDir: URL!
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private let today = LocalDate(year: 2025, month: 8, day: 20)

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-vsf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        DateContext.setToday(today)
        DateContext.setFirstWeekday(.sunday)
        habitList = MemoryHabitList()
        modelFactory = ModelFactory(habitList: habitList)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    func testArchiveValidatorDetectsAllAnomalies() {
        let validBackup = CanonicalBackup(habits: [
            CanonicalBackup.HabitRecord(
                uuid: "u1",
                name: "Good",
                colorIndex: 8,
                freqNum: 3,
                freqDen: 7,
                entries: [
                    CanonicalBackup.EntrySnapshot(daysSince2000: 100, value: Entry.yesManual)
                ]
            )
        ])
        let okReport = HabitArchiveValidator.validate(validBackup)
        XCTAssertTrue(okReport.isValid)
        XCTAssertEqual(0, okReport.errorCount)
        XCTAssertEqual(0, okReport.warningCount)
        XCTAssertEqual(1, okReport.habitCount)
        XCTAssertEqual(1, okReport.entryCount)

        let brokenBackup = CanonicalBackup(habits: [
            CanonicalBackup.HabitRecord(
                uuid: "",
                name: "",
                colorIndex: 55,
                freqNum: 5,
                freqDen: 2,
                type: HabitType.numerical.rawValue,
                targetValue: -3.0,
                reminderHour: 29,
                reminderMinute: 75,
                reminderDaysPacked: 0,
                entries: [
                    CanonicalBackup.EntrySnapshot(daysSince2000: 50, value: 1000),
                    CanonicalBackup.EntrySnapshot(daysSince2000: 50, value: 2000),
                    CanonicalBackup.EntrySnapshot(daysSince2000: -50_000, value: 1000)
                ]
            )
        ])
        let badReport = HabitArchiveValidator.validate(brokenBackup)
        XCTAssertFalse(badReport.isValid)
        XCTAssertGreaterThanOrEqual(badReport.errorCount, 6)
        XCTAssertGreaterThanOrEqual(badReport.warningCount, 3)
        XCTAssertTrue(badReport.issues.contains { $0.code == "MISSING_UUID" })
        XCTAssertTrue(badReport.issues.contains { $0.code == "EMPTY_NAME" })
        XCTAssertTrue(badReport.issues.contains { $0.code == "INVALID_FREQUENCY" })
        XCTAssertTrue(badReport.issues.contains { $0.code == "INVALID_TARGET_VALUE" })
        XCTAssertTrue(badReport.issues.contains { $0.code == "DUPLICATE_ENTRY_DATE" })
    }

    func testSQLiteFileValidatorAndAutoDetect() throws {
        let dbPath = tempDir.appendingPathComponent("valid.db").path
        let db = try SQLiteDatabase(path: dbPath)
        try db.createSchema()
        db.close()

        let report = HabitArchiveValidator.validateSQLiteFile(at: dbPath)
        XCTAssertTrue(report.isValid)
        XCTAssertEqual(0, report.errorCount)

        let auto = HabitArchiveValidator.validateFile(at: dbPath)
        XCTAssertTrue(auto.isValid)

        // Non-SQLite invalid file
        let textPath = tempDir.appendingPathComponent("junk.txt").path
        try "hello world".write(toFile: textPath, atomically: true, encoding: .utf8)
        let invalid = HabitArchiveValidator.validateFile(at: textPath)
        XCTAssertFalse(invalid.isValid)
        XCTAssertTrue(invalid.issues.contains { $0.code == "UNRECOGNIZED_FORMAT" })
    }

    func testHabitStreakAnalyzerAndMilestones() {
        let fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
        let h = fixtures.createLongHabit()
        habitList.add(h)

        let profile = HabitStreakAnalyzer.analyze(habit: h, today: today)
        XCTAssertEqual("Meditate", profile.habitName)
        XCTAssertGreaterThan(profile.bestStreakLength, 0)
        XCTAssertGreaterThan(profile.totalStreakCount, 1)
        XCTAssertGreaterThan(profile.averageStreakLength, 0.0)
        XCTAssertGreaterThan(profile.medianStreakLength, 0.0)

        let cmp = HabitStreakAnalyzer.compareMonthOverMonth(habit: h, today: today)
        XCTAssertGreaterThanOrEqual(cmp.currentMonthCompletedDays, 0)
        XCTAssertGreaterThanOrEqual(cmp.bestStreakInCurrentMonth, 0)

        let run = HabitStreakAnalyzer.maxRunLength(in: [
            Entry(date: today.minus(4), value: Entry.yesManual, completed: true),
            Entry(date: today.minus(3), value: Entry.yesManual, completed: true),
            Entry(date: today.minus(2), value: Entry.no, completed: false),
            Entry(date: today.minus(1), value: Entry.skip, completed: false),
            Entry(date: today, value: Entry.yesManual, completed: true)
        ])
        XCTAssertEqual(2, run)

        XCTAssertEqual(7, HabitStreakAnalyzer.newlyReachedMilestone(currentStreak: 7, previousStreak: 6))
        XCTAssertNil(HabitStreakAnalyzer.newlyReachedMilestone(currentStreak: 5, previousStreak: 4))

        let live = HabitStreakAnalyzer.liveStreak(habit: h, today: today)
        XCTAssertGreaterThanOrEqual(live.length, 0)
    }

    func testSmartFilterPresetsAndCompoundFilter() {
        let fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
        let strong = fixtures.createLongHabit()
        strong.name = "Strong Habit"
        strong.category = "Health"
        strong.color = PaletteColor(8)
        strong.originalEntries.add(Entry(date: today, value: Entry.yesManual, notes: "Note"))
        strong.recompute()

        let weak = modelFactory.buildHabit()
        weak.name = "Weak Numerical"
        weak.type = .numerical
        weak.category = "Fitness"
        weak.color = PaletteColor(1)
        weak.originalEntries.add(Entry(date: today.minus(1), value: 500))
        weak.recompute()

        let arch = modelFactory.buildHabit()
        arch.name = "Old Habit"
        arch.isArchived = true

        habitList.add(strong)
        habitList.add(weak)
        habitList.add(arch)

        let all = habitList.allHabits()
        let counts = CompoundHabitFilter.presetCounts(habits: all, today: today)
        XCTAssertEqual(SmartFilterPreset.allCases.count, counts.count)
        XCTAssertEqual(2, counts.first(where: { $0.preset == .allActive })?.count)
        XCTAssertEqual(1, counts.first(where: { $0.preset == .archivedOnly })?.count)
        XCTAssertEqual(1, counts.first(where: { $0.preset == .numericalOnly })?.count)
        XCTAssertEqual(1, counts.first(where: { $0.preset == .booleanOnly })?.count)

        let filtered = CompoundHabitFilter(
            preset: .allActive,
            searchQuery: "strong",
            categories: ["Health"],
            colorIndices: [8],
            includeWithNotesOnly: true,
            minScore: 0.1
        ).apply(to: all, today: today)
        XCTAssertEqual(1, filtered.count)
        XCTAssertEqual("Strong Habit", filtered[0].name)

        let sorted = CompoundHabitFilter.sort([weak, strong], by: .byScoreDesc, today: today)
        XCTAssertEqual("Strong Habit", sorted[0].name)
    }
}
