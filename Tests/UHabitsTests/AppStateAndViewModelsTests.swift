// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class AppStateAndViewModelsTests: XCTestCase {
    private var tempDir: URL!
    private var appState: AppState!
    private let today = LocalDate(year: 2025, month: 9, day: 10)

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-appstate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        appState = AppState(
            dbPath: tempDir.appendingPathComponent("app.db").path,
            preferencesStorage: MemoryPreferencesStorage(),
            reminderScheduler: MemoryReminderScheduler(),
            seedIfEmpty: false,
            todayOverride: today
        )
    }

    override func tearDown() {
        appState.database?.close()
        try? FileManager.default.removeItem(at: tempDir)
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    func testAppStateCreateEditArchiveDeleteAndBackup() throws {
        let created = appState.createHabit(
            name: "Stretch",
            question: "Every morning?",
            description: "10 mins",
            category: "Mobility",
            color: PaletteColor(6),
            frequency: Frequency(5, 7),
            type: .yesNo,
            unit: "",
            targetType: .atLeast,
            targetValue: 0,
            reminder: Reminder(hour: 7, minute: 30, days: WeekdayList([false, true, true, true, true, true, false]))
        )
        XCTAssertNotNil(created.id)
        XCTAssertEqual(1, appState.habitList.size())
        XCTAssertEqual(5, appState.reminderScheduler.scheduledRequests().count)

        // Toggle checkmark
        appState.toggleCheckmark(for: created, date: today)
        XCTAssertTrue(created.isCompletedToday())
        // Toggle again (skip disabled => NO)
        appState.toggleCheckmark(for: created, date: today)
        XCTAssertFalse(created.isCompletedToday())
        // Set explicit entry + notes
        appState.setEntry(for: created, date: today, value: Entry.yesManual, notes: "Stretched calves")
        XCTAssertTrue(created.isCompletedToday())
        XCTAssertEqual("Stretched calves", created.originalEntries.get(today).notes)

        // Edit habit
        appState.editHabit(
            created,
            name: "Morning Stretch",
            question: "Done?",
            description: "15 mins",
            category: "Fitness",
            color: PaletteColor(9),
            frequency: .daily,
            type: .yesNo,
            unit: "",
            targetType: .atLeast,
            targetValue: 0,
            reminder: nil
        )
        XCTAssertEqual("Morning Stretch", created.name)
        XCTAssertEqual(9, created.color.paletteIndex)
        XCTAssertNil(created.reminder)
        XCTAssertTrue(appState.reminderScheduler.scheduledRequests().isEmpty)

        // Archive & filter
        appState.archiveHabits([created])
        XCTAssertTrue(created.isArchived)
        XCTAssertTrue(appState.filteredHabits().isEmpty)
        appState.preferences.showArchived = true
        XCTAssertEqual(1, appState.filteredHabits().count)
        appState.unarchiveHabits([created])
        XCTAssertFalse(created.isArchived)

        // Export CSV and database backup
        let csvData = appState.exportCSVArchive()
        XCTAssertFalse(csvData.isEmpty)
        let backupURL = appState.exportDatabaseBackup()
        XCTAssertNotNil(backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL?.path ?? ""))

        // Analytics Dashboard VM
        let analyticsVM = AnalyticsDashboardViewModel(habitList: appState.habitList, preferences: appState.preferences)
        let dash = analyticsVM.buildState(today: today)
        XCTAssertEqual(1, dash.globalSummary.activeHabitCount)
        XCTAssertFalse(analyticsVM.generateReport(today: today).isEmpty)
        XCTAssertTrue(analyticsVM.exportICS(today: today).contains("BEGIN:VCALENDAR"))
        let metrics = analyticsVM.consistencyForHabit(created, windowDays: 30, today: today)
        XCTAssertEqual(created.uuid, metrics.habitUUID)

        // Settings VM export & audit
        let settingsVM = SettingsViewModel(
            preferences: appState.preferences,
            habitList: appState.habitList,
            db: appState.database,
            dbPath: appState.dbPath,
            modelFactory: appState.modelFactory,
            commandRunner: appState.commandRunner,
            reminderScheduler: appState.reminderScheduler
        )
        let outDir = tempDir.appendingPathComponent("settings-exports")
        let exp = settingsVM.export(format: .csvArchive, outputDirectory: outDir)
        XCTAssertNotNil(exp)
        let audit = settingsVM.runDatabaseAudit()
        XCTAssertEqual(true, audit?.isClean)
        settingsVM.resyncAllReminders()
        let snap = settingsVM.buildWidgetSnapshot(today: today)
        XCTAssertEqual(1, snap.habitsWidget.count)

        // Delete habit
        appState.deleteHabits([created])
        XCTAssertEqual(0, appState.habitList.size())
    }

    func testQuickActionsCelebrationConfettiAndDiagnostics() {
        let fixtures = HabitFixtures(modelFactory: appState.modelFactory, habitList: appState.habitList)
        let med = fixtures.createLongHabit()
        let walk = fixtures.createNumericalHabit()
        XCTAssertEqual(2, appState.habitList.size())

        let shortcuts = QuickActionRegistry.dynamicToggleShortcuts(habitList: appState.habitList, limit: 4)
        XCTAssertEqual(2, shortcuts.count)
        XCTAssertTrue(shortcuts[0].title.hasPrefix("Toggle "))

        let effect = CelebrationEffectState.build(
            isDisabled: false,
            habitColor: PaletteColor(8),
            milestoneReached: 30
        )
        XCTAssertTrue(effect.isActive)
        XCTAssertEqual(55, effect.particleCount)
        XCTAssertEqual(4, effect.colorIndices.count)

        let disabled = CelebrationEffectState.build(
            isDisabled: true,
            habitColor: PaletteColor(8),
            milestoneReached: 30
        )
        XCTAssertFalse(disabled.isActive)

        let particles = ConfettiGenerator.generate(state: effect, seed: 99)
        XCTAssertEqual(55, particles.count)
        let posStart = ConfettiGenerator.position(atNormalizedTime: 0.0, particle: particles[0])
        let posMid = ConfettiGenerator.position(atNormalizedTime: 0.5, particle: particles[0])
        XCTAssertNotEqual(posStart.x, posMid.x)

        let diag = AppDiagnosticInfo.collect(habitList: appState.habitList, preferences: appState.preferences)
        XCTAssertEqual(DATABASE_VERSION, diag.databaseVersion)
        XCTAssertEqual(2, diag.habitCount)
        XCTAssertFalse(diag.formattedSummary.isEmpty)

        // Theme resolution
        XCTAssertEqual(.light, appState.resolvedTheme(isSystemDark: false))
        XCTAssertEqual(.dark, appState.resolvedTheme(isSystemDark: true))
        appState.preferences.appTheme = .pureBlack
        XCTAssertEqual(.pureBlack, appState.resolvedTheme(isSystemDark: false))

        // Theme palettes
        XCTAssertEqual("Light", ThemePalette.light.name)
        XCTAssertEqual("Dark", ThemePalette.dark.name)
        XCTAssertEqual("PureBlack", ThemePalette.pureBlack.name)
        XCTAssertEqual(20, ThemePalette.light.paletteColors.count)
        XCTAssertEqual(20, ThemePalette.dark.paletteColors.count)
        XCTAssertEqual(20, ThemePalette.widget.paletteColors.count)

        // Habit icons & templates
        XCTAssertEqual("run", HabitIcons.suggestIcon(for: "Evening Run").identifier)
        XCTAssertEqual("water", HabitIcons.suggestIcon(for: "Drink Water").identifier)
        XCTAssertEqual("book", HabitIcons.suggestIcon(for: "Read Book").identifier)
        XCTAssertTrue(StarterHabitTemplates.all.count >= 8)

        // Intro flow
        XCTAssertEqual(4, IntroFlow.totalSteps)
        XCTAssertTrue(IntroFlow.isLastStep(3))
        XCTAssertEqual(1, IntroFlow.nextIndex(current: 0))
        XCTAssertEqual(0, IntroFlow.previousIndex(current: 0))

        // Habit stats & milestones
        let stats = HabitStatistics.compute(for: med, firstWeekday: .monday, today: today)
        XCTAssertGreaterThan(stats.totalManualEntries, 10)
        XCTAssertGreaterThan(stats.bestStreakLength, 0)
        XCTAssertFalse(stats.weekdayStats.isEmpty)

        // Pairing advisor & milestones
        let pairings = HabitPairingAdvisor.suggestPairings(habitList: appState.habitList, today: today)
        XCTAssertLessThanOrEqual(pairings.count, 3)

        // Formatters
        XCTAssertEqual("1.5 KB", LoopFormatters.formatFileSize(1536))
        XCTAssertEqual("3mo 5d", LoopFormatters.formatDurationDays(95))
    }
}
