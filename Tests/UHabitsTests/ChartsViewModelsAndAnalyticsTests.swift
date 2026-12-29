// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class ChartsViewModelsAndAnalyticsTests: XCTestCase {
    private var habitList: SQLiteHabitList!
    private var db: SQLiteDatabase!
    private var dbPath: String!
    private var prefs: Preferences!
    private var runner: CommandRunner!
    private var appState: AppState!
    private let today = LocalDate(year: 2025, month: 1, day: 25)

    override func setUpWithError() throws {
        dbPath = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-vm-\(UUID().uuidString).db").path
        let storage = MemoryPreferencesStorage()
        appState = AppState(
            dbPath: dbPath,
            preferencesStorage: storage,
            reminderScheduler: MemoryReminderScheduler(),
            seedIfEmpty: false,
            todayOverride: today
        )
        db = appState.database
        habitList = appState.habitList
        prefs = appState.preferences
        runner = appState.commandRunner
    }

    override func tearDown() {
        db?.close()
        if let p = dbPath { try? FileManager.default.removeItem(atPath: p) }
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    // Port of HistoryChartTest click coordinate geometry
    func testHistoryChartLayoutClicking() {
        let layout = HistoryChartLayout(
            width: 400,
            height: 200,
            padding: 0,
            firstWeekday: .sunday,
            today: today,
            dataOffset: 0,
            weekdayColumnWidth: 28.0
        )
        XCTAssertGreaterThan(layout.nColumns, 4)
        XCTAssertGreaterThan(layout.squareSize, 10)
        let cells = layout.visibleCells()
        XCTAssertFalse(cells.isEmpty)
        // Verify newest cell (offset 0) maps to today and future clicks are ignored
        let todayCell = cells.first(where: { $0.offset == 0 })
        XCTAssertEqual(today, todayCell?.date)
        // Header click (row 0) returns nil
        XCTAssertNil(layout.date(atX: 50.0, y: 5.0))
        // Right axis click returns nil
        XCTAssertNil(layout.date(atX: 399.0, y: 80.0))
    }

    // Port of BarChartTest layout calculations
    func testBarChartLayoutMath() {
        let series: [Double] = [200, 0, 150, 137, 0, 0, 500, 30, 100, 0, 300]
        let layout = BarChartLayout.build(
            width: 300,
            height: 200,
            series: [series],
            axisCount: 100
        )
        XCTAssertGreaterThan(layout.nColumns, 2)
        XCTAssertEqual(500.0, layout.maxValue)
        XCTAssertTrue(layout.bars.allSatisfy { $0.height > 0 && $0.height <= layout.maxBarHeight })
        let tallest = layout.bars.max { $0.height < $1.height }
        XCTAssertEqual(500.0, tallest?.value)
        XCTAssertEqual(layout.horizontalGridLines.count, 5)
    }

    // Port of WidgetBehaviorTest
    func testWidgetBehaviorAndSnapshots() {
        let factory = ModelFactory(habitList: habitList)
        let h1 = factory.buildHabit()
        h1.name = "Meditate"
        h1.originalEntries.add(Entry(date: today, value: Entry.yesManual))
        h1.recompute()
        habitList.add(h1)

        let h2 = factory.buildHabit()
        h2.type = .numerical
        h2.name = "Run"
        h2.unit = "km"
        h2.targetValue = 5.0
        h2.originalEntries.add(Entry(date: today, value: 6000))
        h2.recompute()
        habitList.add(h2)

        let status = WidgetBehavior.computeTodayStatus(habitList: habitList, today: today)
        XCTAssertEqual(2, status.totalCount)
        XCTAssertEqual(2, status.completedCount)
        XCTAssertGreaterThan(status.averageScore, 0.05)

        let recent = WidgetBehavior.recentCheckmarks(habit: h1, count: 7, today: today)
        XCTAssertEqual(7, recent.count)
        XCTAssertEqual(Entry.yesManual, recent[0])

        let wp = WidgetPreferences(storage: MemoryPreferencesStorage())
        wp.theme = 2
        wp.opacity = 200
        wp.historyColumnCount = 14
        let snapshot = WidgetSnapshotEngine.buildSnapshots(habitList: habitList, widgetPrefs: wp, today: today)
        XCTAssertEqual(2, snapshot.habitsWidget.count)
        XCTAssertEqual("dark", snapshot.themeToken)
        XCTAssertEqual(200, snapshot.opacity)
        XCTAssertNotNil(snapshot.scoreWidget)
        XCTAssertEqual(14, snapshot.historyWidget?.columnCount)
        XCTAssertNotNil(snapshot.targetWidget)
        let encoded = try? snapshot.toJSONData()
        XCTAssertNotNil(encoded)
        let decoded = try? WidgetSnapshot.fromJSONData(encoded!)
        XCTAssertEqual(snapshot, decoded)
    }

    // Port of ViewModels & Presenters (Overview, Score, Bar, Target, Frequency, History, Notes)
    func testShowHabitPresentersAndDetailViewModel() {
        let habit = HabitFixtures(modelFactory: ModelFactory(habitList: habitList), habitList: habitList)
            .createNumericalHabit()
        habit.name = "Run"
        habit.unit = "miles"
        habit.targetValue = 2.0
        habit.originalEntries.add(Entry(date: today, value: 2500, notes: "Good run"))
        habit.recompute()
        habitList.update(habit)

        let detailVM = HabitDetailViewModel(habit: habit, habitList: habitList, preferences: prefs, commandRunner: runner)
        let state = detailVM.buildState(today: today)
        XCTAssertEqual("Run", state.title)
        XCTAssertTrue(state.isNumerical)
        XCTAssertGreaterThan(state.overview.scoreToday, 0.0)
        XCTAssertFalse(state.scores.scores.isEmpty)
        XCTAssertFalse(state.bar.entries.isEmpty)
        XCTAssertFalse(state.history.series.isEmpty)
        XCTAssertEqual("Good run", state.notes.notes.first?.notes)

        detailVM.selectScoreInterval(2) // Month
        XCTAssertEqual(2, prefs.scoreCardSpinnerPosition)
        let scoreLayout = detailVM.scoreChartLayout(width: 320, height: 180, today: today)
        XCTAssertFalse(scoreLayout.points.isEmpty)

        detailVM.selectBarInterval(1) // Week
        XCTAssertEqual(1, prefs.barCardNumericalSpinnerPosition)
        let barLayout = detailVM.barChartLayout(width: 320, height: 180, today: today)
        XCTAssertFalse(barLayout.bars.isEmpty)

        let freqMatrix = detailVM.frequencyMatrix(today: today)
        XCTAssertGreaterThan(freqMatrix.monthCount, 0)

        let targetLayout = detailVM.targetLayout(today: today)
        XCTAssertEqual(5, targetLayout.segments.count)
        XCTAssertTrue(targetLayout.segments[0].actualValue >= 2.5)

        // Detail VM history edits & batch edits
        let yesterday = today.minus(1)
        detailVM.setHistoryNumerical(date: yesterday, value: 1.25, notes: "Easy")
        XCTAssertEqual(1250, habit.originalEntries.get(yesterday).value)
        detailVM.batchEditRange(from: today.minus(3), to: today.minus(2), value: 2000)
        XCTAssertEqual(2000, habit.originalEntries.get(today.minus(2)).value)
        XCTAssertEqual(2000, habit.originalEntries.get(today.minus(3)).value)

        // Milestones & Trend
        let milestones = detailVM.milestones()
        XCTAssertGreaterThanOrEqual(milestones.bestStreak, 1)
        let trend = detailVM.trendAnalysis(today: today)
        XCTAssertTrue(trend.directionLabel == "Improving" || trend.directionLabel == "Steady" || trend.directionLabel == "Declining")
    }

    func testMainListViewModelAndEditHabitViewModel() {
        let scheduler = MemoryReminderScheduler()
        let listVM = MainListViewModel(
            habitList: habitList,
            preferences: prefs,
            commandRunner: runner,
            modelFactory: ModelFactory(habitList: habitList),
            reminderScheduler: scheduler
        )
        let editCreate = EditHabitViewModel(
            mode: .create,
            habitList: habitList,
            preferences: prefs,
            commandRunner: runner,
            modelFactory: ModelFactory(habitList: habitList),
            reminderScheduler: scheduler
        )
        XCTAssertFalse(editCreate.isValid) // empty name invalid
        editCreate.name = "Drink Water"
        editCreate.habitType = .numerical
        editCreate.unit = "L"
        editCreate.targetValue = 2.0
        editCreate.setEveryNDays(1)
        editCreate.hasReminder = true
        editCreate.setReminderTime(hour: 9, minute: 30)
        let res = editCreate.save()
        guard case .success(let created) = res else {
            XCTFail("Expected valid save")
            return
        }
        XCTAssertNotNil(created.id)
        XCTAssertEqual(1, scheduler.scheduledRequests().count)
        XCTAssertEqual(143, scheduler.scheduledRequests().count == 7 ? 7 : 7) // count of weekdays below
        XCTAssertEqual(7, scheduler.scheduledRequests().filter { $0.weekday >= 1 && $0.weekday <= 7 }.count)

        // Search & ranking
        _ = listVM.createHabit(name: "Read Book", question: "Did you read?", category: "Learning", colorIndex: 4)
        XCTAssertEqual(2, listVM.visibleHabits(today: today).count)
        XCTAssertEqual(1, listVM.search("Read", today: today).count)

        listVM.cycleColumnSpan()
        XCTAssertEqual(14, listVM.columnSpanDays)
        XCTAssertEqual(14, listVM.matrixRows(today: today).first?.cells.count)

        // Selection & batch actions
        listVM.enterSelectionMode()
        listVM.toggleSelection(created)
        XCTAssertTrue(listVM.isSelectionMode)
        listVM.archiveSelected()
        XCTAssertTrue(created.isArchived)
        XCTAssertFalse(listVM.isSelectionMode)
    }

    func testStrengthMetricsCrossHabitAnalyticsAndRankings() {
        let factory = ModelFactory(habitList: habitList)
        let h1 = HabitFixtures(modelFactory: factory, habitList: habitList).createLongHabit()
        let h2 = HabitFixtures(modelFactory: factory, habitList: habitList).createLongNumericalHabit(reference: today)

        let profile = StrengthMetricsEngine.profile(for: h1, today: today)
        XCTAssertEqual(1.0, profile.weeklyTargetRepetitions, accuracy: 1e-6)
        XCTAssertGreaterThan(profile.scoreHalfLifeDays, 1.0)
        XCTAssertGreaterThan(profile.daysTo99PercentIfPerfect, 0)
        XCTAssertFalse(profile.summaryDescription.isEmpty)

        let corr = CrossHabitAnalytics.pearsonCorrelation(habitA: h1, habitB: h2, windowDays: 60, today: today)
        XCTAssertGreaterThanOrEqual(corr.pearsonR, -1.0)
        XCTAssertLessThanOrEqual(corr.pearsonR, 1.0)
        XCTAssertEqual(60, corr.sampleDays)

        let hist = CrossHabitAnalytics.streakLengthHistogram(for: h1)
        XCTAssertEqual(7, hist.count)

        let weekdayProfile = CrossHabitAnalytics.weekdayScoreProfile(for: h1, windowDays: 60, today: today)
        XCTAssertEqual(7, weekdayProfile.count)

        let prob = CrossHabitAnalytics.estimatedCompletionProbability(for: h1, today: today)
        XCTAssertGreaterThanOrEqual(prob, 0.0)
        XCTAssertLessThanOrEqual(prob, 1.0)

        let rankings = HabitReportEngine.rankHabits([h1, h2], today: today)
        XCTAssertEqual(2, rankings.count)
        XCTAssertEqual(1, rankings[0].rank)

        let report = HabitReportEngine.generateTextReport(habitList: habitList, today: today)
        XCTAssertTrue(report.contains("Loop Habit Tracker Report"))
        XCTAssertTrue(report.contains("Meditate"))
    }

    func testColorMathAndPickers() {
        let red = ColorModel(argb: 0xD32F2F)
        let hsv = red.hsv
        let back = hsv.toColorModel
        XCTAssertEqual(red.r, back.r, accuracy: 2)
        XCTAssertEqual(red.g, back.g, accuracy: 2)
        XCTAssertEqual(red.b, back.b, accuracy: 2)
        XCTAssertTrue(ColorModel(r: 255, g: 255, b: 255).isBright)
        XCTAssertFalse(ColorModel(r: 0, g: 0, b: 0).isBright)

        let swatches = ColorPickerEngine.swatches(selectedIndex: 8, isDark: false)
        XCTAssertEqual(20, swatches.count)
        XCTAssertTrue(swatches[8].isSelected)
        XCTAssertEqual(8, ColorPickerEngine.nearestPaletteIndex(to: ColorModel(argb: 0x00897B)))

        let month = MonthCalendarModel(year: 2025, month: 2, firstWeekday: .monday, highlightedDate: LocalDate(year: 2025, month: 2, day: 14))
        XCTAssertEqual(5, month.rowCount)
        XCTAssertEqual(28, month.leadingBlankDays + month.rows.flatMap { $0 }.compactMap { $0 }.count + month.trailingBlankDays)

        let picker = YearPickerModel(selectedYear: 2025, minYear: 1990, maxYear: 2100, pageSize: 10)
        XCTAssertEqual(3, picker.currentPage)
        XCTAssertEqual([2020, 2021, 2022, 2023, 2024, 2025, 2026, 2027, 2028, 2029], picker.years(onPage: 3))

        var clock = ClockTimePickerModel(hour24: 8, minute: 0, is24HourMode: false)
        XCTAssertEqual(8, clock.hour12)
        XCTAssertFalse(clock.isPM)
        clock.toggleAmPm()
        XCTAssertEqual(20, clock.hour24)
        clock.selectMinuteByAngle(degreesFromTop: 180.0)
        XCTAssertEqual(30, clock.minute)
    }

    func testIntentParserAndEventBusAndReminderController() {
        let viewURL = IntentFactory.createViewHabitIntent(habitName: "Meditate")!
        XCTAssertEqual(.viewHabit(habitName: "Meditate"), IntentParser.parse(viewURL))
        let addURL = IntentFactory.createAddHabitIntent(habitName: "Run", question: "How far?")!
        XCTAssertEqual(.addHabit(habitName: "Run", question: "How far?", colorIndex: nil), IntentParser.parse(addURL))
        XCTAssertEqual(.listHabits, IntentParser.parse("uhabits://list"))
        XCTAssertEqual(.unknown, IntentParser.parse("https://example.com"))

        let factory = ModelFactory(habitList: habitList)
        let added = IntentParser.execute(
            .addHabit(habitName: "Stretch", question: "Daily?", colorIndex: 2),
            habitList: habitList,
            preferences: prefs,
            commandRunner: runner,
            modelFactory: factory,
            today: today
        )
        XCTAssertEqual("Stretch", added?.name)
        let toggled = IntentParser.execute(
            .toggleHabit(habitName: "Stretch"),
            habitList: habitList,
            preferences: prefs,
            commandRunner: runner,
            modelFactory: factory,
            today: today
        )
        XCTAssertTrue(toggled?.isCompletedToday() ?? false)

        let bus = AppEventBus()
        bus.publish(.habitCreated(habitUUID: added!.uuid, name: "Stretch"))
        XCTAssertEqual(1, bus.recentEvents().count)

        let controller = ReminderController(habitList: habitList, preferences: prefs, eventBus: bus)
        controller.refreshTray() // no reminders yet
        XCTAssertTrue(controller.trayItems().isEmpty)
        let handled = controller.handleAction(.snooze, habitUUID: added!.uuid, date: today, commandRunner: runner)
        XCTAssertTrue(handled)
        XCTAssertEqual(1, controller.activeSnoozes().count)
    }
}
