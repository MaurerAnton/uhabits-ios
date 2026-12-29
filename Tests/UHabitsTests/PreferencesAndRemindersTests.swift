// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class PreferencesAndRemindersTests: XCTestCase {
    private var storage: MemoryPreferencesStorage!
    private var prefs: Preferences!

    override func setUp() {
        super.setUp()
        storage = MemoryPreferencesStorage()
        prefs = Preferences(storage: storage)
    }

    // Port of PreferencesTest
    func testPreferencesDefaultsAndRoundTrip() {
        XCTAssertEqual(8, prefs.getDefaultHabitColor(fallback: 8))
        prefs.setDefaultHabitColor(12)
        XCTAssertEqual(12, prefs.getDefaultHabitColor(fallback: 8))

        XCTAssertEqual(.byPosition, prefs.defaultPrimaryOrder)
        prefs.defaultPrimaryOrder = .byScoreDesc
        XCTAssertEqual(.byScoreDesc, prefs.defaultPrimaryOrder)

        XCTAssertEqual(.byNameAsc, prefs.defaultSecondaryOrder)
        prefs.defaultSecondaryOrder = .byColorAsc
        XCTAssertEqual(.byColorAsc, prefs.defaultSecondaryOrder)

        prefs.scoreCardSpinnerPosition = 99
        XCTAssertEqual(4, prefs.scoreCardSpinnerPosition)
        prefs.scoreCardSpinnerPosition = -5
        XCTAssertEqual(0, prefs.scoreCardSpinnerPosition)

        prefs.barCardBoolSpinnerPosition = 9
        XCTAssertEqual(3, prefs.barCardBoolSpinnerPosition)
        prefs.barCardNumericalSpinnerPosition = 9
        XCTAssertEqual(4, prefs.barCardNumericalSpinnerPosition)

        XCTAssertFalse(prefs.showArchived)
        prefs.showArchived = true
        XCTAssertTrue(prefs.showArchived)

        XCTAssertTrue(prefs.showCompleted)
        prefs.showCompleted = false
        XCTAssertFalse(prefs.showCompleted)

        XCTAssertEqual(AppTheme.automatic, prefs.appTheme)
        prefs.appTheme = .pureBlack
        XCTAssertEqual(.pureBlack, prefs.appTheme)
        XCTAssertTrue(prefs.isPureBlackEnabled == false)
        prefs.isPureBlackEnabled = true
        XCTAssertTrue(prefs.isPureBlackEnabled)

        XCTAssertEqual(0, prefs.launchCount)
        prefs.incrementLaunchCount()
        prefs.incrementLaunchCount()
        XCTAssertEqual(2, prefs.launchCount)

        XCTAssertTrue(prefs.isFirstRun)
        prefs.isFirstRun = false
        XCTAssertFalse(prefs.isFirstRun)

        XCTAssertFalse(prefs.isShortToggleEnabled)
        prefs.isShortToggleEnabled = true
        XCTAssertTrue(prefs.isShortToggleEnabled)

        XCTAssertFalse(prefs.isSkipEnabled)
        prefs.isSkipEnabled = true
        XCTAssertTrue(prefs.isSkipEnabled)

        XCTAssertFalse(prefs.areQuestionMarksEnabled)
        prefs.areQuestionMarksEnabled = true
        XCTAssertTrue(prefs.areQuestionMarksEnabled)

        XCTAssertFalse(prefs.isMidnightDelayEnabled)
        XCTAssertEqual(0, prefs.midnightDelayHours)
        prefs.isMidnightDelayEnabled = true
        XCTAssertEqual(3, prefs.midnightDelayHours)

        prefs.widgetOpacity = 180
        XCTAssertEqual(180, prefs.widgetOpacity)

        let today = LocalDate(year: 2025, month: 1, day: 20)
        prefs.updateLastHint(number: 2, date: today)
        XCTAssertEqual(2, prefs.lastHintNumber)
        XCTAssertEqual(today, prefs.lastHintDate)
    }

    func testPreferencesNotificationsAndListeners() {
        var events: [Preferences.ListenerEvent] = []
        prefs.addListener { events.append($0) }
        prefs.isCheckmarkSequenceReversed = true
        XCTAssertTrue(prefs.isCheckmarkSequenceReversed)
        prefs.isMidnightDelayEnabled = true
        prefs.isNotificationsSticky = true
        prefs.areQuestionMarksEnabled = true
        XCTAssertEqual(4, events.count)

        prefs.setFirstWeekday(.monday)
        XCTAssertEqual(.monday, prefs.firstWeekday)
        XCTAssertEqual(2, prefs.firstWeekdayInt)

        prefs.clear()
        XCTAssertEqual(0, prefs.launchCount)
    }

    // Port of ReminderSchedulerTest
    func testReminderScheduler() {
        let list = MemoryHabitList()
        let factory = ModelFactory(habitList: list)
        let scheduler = MemoryReminderScheduler()

        let h = factory.buildHabit()
        h.name = "Meditate"
        h.question = "Ready?"
        h.reminder = Reminder(
            hour: 8,
            minute: 30,
            days: WeekdayList([false, true, true, true, true, true, false]) // Mon-Fri
        )
        list.add(h)
        scheduler.scheduleReminder(for: h)
        let reqs = scheduler.scheduledRequests()
        XCTAssertEqual(5, reqs.count)
        XCTAssertEqual(Set([2, 3, 4, 5, 6]), Set(reqs.map { $0.weekday }))
        XCTAssertTrue(reqs.allSatisfy { $0.hour == 8 && $0.minute == 30 && $0.bodyText == "Ready?" })

        scheduler.unScheduleReminder(for: h)
        XCTAssertTrue(scheduler.scheduledRequests().isEmpty)

        scheduler.rescheduleAllReminders(list)
        XCTAssertEqual(5, scheduler.scheduledRequests().count)
    }

    func testReminderRecurrenceEngineAndSyncManager() {
        let list = MemoryHabitList()
        let factory = ModelFactory(habitList: list)
        let today = LocalDate(year: 2025, month: 5, day: 12) // Monday
        let h = factory.buildHabit()
        h.name = "Journal"
        h.reminder = Reminder(hour: 21, minute: 15, days: WeekdayList([true, false, false, false, false, false, true])) // Sun & Sat
        list.add(h)

        let occ = ReminderRecurrenceEngine.occurrences(for: h, from: today, to: today.plus(13))
        XCTAssertEqual(4, occ.count) // 2 weekends in 14 days
        let next = ReminderRecurrenceEngine.nextOccurrence(for: h, today: today)
        XCTAssertEqual(LocalDate(year: 2025, month: 5, day: 17), next?.localDate) // Saturday
        XCTAssertEqual("21:15", next?.timeLabel)

        let summary = ReminderRecurrenceEngine.summarize(for: h, today: today)
        XCTAssertEqual(4, summary.occurrencesInNext30Days)
        XCTAssertEqual([.sunday, .saturday], summary.coveredDays)

        XCTAssertTrue(ReminderRecurrenceEngine.isWithinQuietHours(hour: 23, minute: 0))
        XCTAssertTrue(ReminderRecurrenceEngine.isWithinQuietHours(hour: 3, minute: 0))
        XCTAssertFalse(ReminderRecurrenceEngine.isWithinQuietHours(hour: 12, minute: 0))

        let scheduler = MemoryReminderScheduler()
        let sync = ReminderSyncManager(habitList: list, scheduler: scheduler)
        sync.shiftReminder(for: h, byMinutes: 150) // 21:15 + 2:30 => 23:45
        XCTAssertEqual(23, h.reminder?.hour)
        XCTAssertEqual(45, h.reminder?.minute)
        XCTAssertEqual(2, scheduler.scheduledRequests().count)

        sync.setReminderEnabled(false, for: h)
        XCTAssertNil(h.reminder)
        XCTAssertTrue(scheduler.scheduledRequests().isEmpty)

        // MidnightTimer
        let timer = MidnightTimer(hourOffset: 3, minuteOffset: 0, initialDay: today)
        let resSame = timer.evaluate(currentDay: today)
        XCTAssertEqual(.noDayChange(previous: today, current: today), resSame)
        let resNext = timer.evaluate(currentDay: today.plus(1))
        XCTAssertEqual(.dayChanged(previous: today, current: today.plus(1)), resNext)
    }
}

private extension ReminderRecurrenceEngine.RecurrenceSummary {
    var coveredDays: [DayOfWeek] {
        includedDays.sorted { $0.daysSinceSunday < $1.daysSinceSunday }
    }
}
