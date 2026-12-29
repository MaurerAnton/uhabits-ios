// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class LocalDateAndCoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
    }

    override func tearDown() {
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    // Port of DatesTest.testDatesBefore2000
    func testDatesBefore2000() {
        let date = LocalDate(daysSince2000: -1)
        XCTAssertEqual(31, date.day)
        XCTAssertEqual(12, date.month)
        XCTAssertEqual(1999, date.year)
    }

    // Port of DatesTest.testDayOfWeekBefore2000
    func testDayOfWeekBefore2000() {
        XCTAssertEqual(.friday, LocalDate(year: 1999, month: 12, day: 31).dayOfWeek)
        XCTAssertEqual(.thursday, LocalDate(year: 1999, month: 12, day: 30).dayOfWeek)
        XCTAssertEqual(.saturday, LocalDate(year: 1999, month: 12, day: 25).dayOfWeek)
        XCTAssertEqual(.sunday, LocalDate(year: 1999, month: 12, day: 26).dayOfWeek)
    }

    // Port of DatesTest.testFromUnixTimeBefore2000
    func testFromUnixTimeBefore2000() {
        let epoch2000: Int64 = 946_684_800_000
        let msPerDay: Int64 = 86_400_000
        XCTAssertEqual(LocalDate(year: 1999, month: 12, day: 31), LocalDate.fromUnixTime(epoch2000 - 1))
        XCTAssertEqual(LocalDate(year: 1999, month: 12, day: 31), LocalDate.fromUnixTime(epoch2000 - msPerDay))
        XCTAssertEqual(LocalDate(year: 1999, month: 12, day: 30), LocalDate.fromUnixTime(epoch2000 - msPerDay - 1))
    }

    // Port of DatesTest.testGetWeekdaySequence
    func testWeekdaySequence() {
        let seq = DateContext.weekdaySequence(firstWeekday: .tuesday)
        XCTAssertEqual([.tuesday, .wednesday, .thursday, .friday, .saturday, .sunday, .monday], seq)
        let seqSun = DateContext.weekdaySequence(firstWeekday: .sunday)
        XCTAssertEqual([.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday], seqSun)
    }

    // Port of DatesTest.testCountWeekdayOccurrencesInMonth
    func testCountWeekdayOccurrencesInMonth() {
        XCTAssertEqual([4, 4, 4, 4, 4, 4, 4], DateContext.countWeekdayOccurrencesInMonth(startOfMonth: LocalDate(year: 2018, month: 2, day: 1)))
        XCTAssertEqual([5, 4, 4, 4, 4, 4, 4], DateContext.countWeekdayOccurrencesInMonth(startOfMonth: LocalDate(year: 2020, month: 2, day: 1)))
        XCTAssertEqual([4, 4, 4, 4, 5, 5, 4], DateContext.countWeekdayOccurrencesInMonth(startOfMonth: LocalDate(year: 2020, month: 4, day: 1)))
        XCTAssertEqual([5, 5, 5, 4, 4, 4, 4], DateContext.countWeekdayOccurrencesInMonth(startOfMonth: LocalDate(year: 2020, month: 8, day: 1)))
    }

    // Port of DatesTest.testStartOfWeek
    func testStartOfWeek() {
        let wed = LocalDate(year: 2015, month: 1, day: 28)
        XCTAssertEqual(LocalDate(year: 2015, month: 1, day: 25), wed.startOfWeek(firstWeekday: .sunday))
        XCTAssertEqual(LocalDate(year: 2015, month: 1, day: 26), wed.startOfWeek(firstWeekday: .monday))
        XCTAssertEqual(LocalDate(year: 2015, month: 1, day: 24), wed.startOfWeek(firstWeekday: .saturday))
    }

    func testStartOfMonthQuarterYearAndLeapYears() {
        let d = LocalDate(year: 2024, month: 8, day: 19)
        XCTAssertEqual(LocalDate(year: 2024, month: 8, day: 1), d.startOfMonth())
        XCTAssertEqual(LocalDate(year: 2024, month: 7, day: 1), d.startOfQuarter())
        XCTAssertEqual(LocalDate(year: 2024, month: 1, day: 1), d.startOfYear())
        XCTAssertEqual(29, LocalDate(year: 2024, month: 2, day: 1).monthLength)
        XCTAssertEqual(28, LocalDate(year: 2023, month: 2, day: 1).monthLength)
        XCTAssertEqual(366, LocalDate(year: 2024, month: 1, day: 1).yearLength)
        XCTAssertEqual(365, LocalDate(year: 2025, month: 1, day: 1).yearLength)
        XCTAssertTrue(LocalDate.isLeapYear(2000))
        XCTAssertFalse(LocalDate.isLeapYear(1900))
        XCTAssertTrue(LocalDate.isLeapYear(2024))
    }

    func testDateFormatting() {
        let d = LocalDate(year: 2025, month: 3, day: 7)
        XCTAssertEqual("2025-03-07", d.toCSVString())
        XCTAssertEqual(d.unixTime, LocalDate.fromUnixTime(d.unixTime).unixTime)
        XCTAssertEqual(0, d.daysUntil(d))
        XCTAssertEqual(5, d.daysUntil(d.plus(5)))
        XCTAssertTrue(d.minus(1).isOlderThan(d))
        XCTAssertTrue(d.plus(1).isNewerThan(d))
    }

    // Port of WeekdayListTest
    func testWeekdayList() {
        let daysInt = 124
        let daysArray = [false, false, true, true, true, true, true]
        var list = WeekdayList(daysArray)
        XCTAssertEqual(daysArray, list.toArray())
        XCTAssertEqual(daysInt, list.toInteger())
        list = WeekdayList(packedList: daysInt)
        XCTAssertEqual(daysArray, list.toArray())
        XCTAssertEqual(daysInt, list.toInteger())
    }

    func testWeekdayListEmptyAndToString() {
        let list = WeekdayList(packedList: 0)
        XCTAssertTrue(list.isEmpty)
        XCTAssertFalse(WeekdayList.everyDay.isEmpty)
        XCTAssertEqual("{weekdays: [false,false,false,false,false,false,false]}", list.description)
        let other = WeekdayList([false, false, true, true, true, true, true])
        XCTAssertEqual("{weekdays: [false,false,true,true,true,true,true]}", other.description)
    }

    func testFrequencyNormalizationAndFormatting() {
        let same = Frequency(3, 3)
        XCTAssertEqual(1, same.numerator)
        XCTAssertEqual(1, same.denominator)
        XCTAssertEqual(1.0, same.toDouble, accuracy: 1e-9)
        XCTAssertEqual("Every day", Frequency.daily.formattedDescription())
        XCTAssertEqual("Every 3 days", Frequency(1, 3).formattedDescription())
        XCTAssertEqual("3 times per week", Frequency.threeTimesPerWeek.formattedDescription())
        XCTAssertEqual("2 times per month", Frequency(2, 30).formattedDescription())
        XCTAssertEqual("2 times every 9 days", Frequency(2, 9).formattedDescription())
    }

    func testEntryConstantsAndToggleCycle() {
        XCTAssertEqual(3, Entry.skip)
        XCTAssertEqual(2, Entry.yesManual)
        XCTAssertEqual(1, Entry.yesAuto)
        XCTAssertEqual(0, Entry.no)
        XCTAssertEqual(-1, Entry.unknown)

        XCTAssertEqual(Entry.yesManual, Entry.nextToggleValue(value: Entry.yesAuto, isSkipEnabled: false, areQuestionMarksEnabled: false))
        XCTAssertEqual(Entry.no, Entry.nextToggleValue(value: Entry.yesManual, isSkipEnabled: false, areQuestionMarksEnabled: false))
        XCTAssertEqual(Entry.skip, Entry.nextToggleValue(value: Entry.yesManual, isSkipEnabled: true, areQuestionMarksEnabled: false))
        XCTAssertEqual(Entry.no, Entry.nextToggleValue(value: Entry.skip, isSkipEnabled: true, areQuestionMarksEnabled: false))
        XCTAssertEqual(Entry.yesManual, Entry.nextToggleValue(value: Entry.no, isSkipEnabled: false, areQuestionMarksEnabled: false))
        XCTAssertEqual(Entry.unknown, Entry.nextToggleValue(value: Entry.no, isSkipEnabled: false, areQuestionMarksEnabled: true))
        XCTAssertEqual(Entry.yesManual, Entry.nextToggleValue(value: Entry.unknown, isSkipEnabled: true, areQuestionMarksEnabled: true))
    }

    func testPaletteColorAllTwentyColors() {
        XCTAssertEqual(20, PaletteColor.count)
        XCTAssertEqual(20, PaletteColor.csvColors.count)
        XCTAssertEqual(20, PaletteColor.lightHex.count)
        XCTAssertEqual(20, PaletteColor.darkHex.count)
        XCTAssertEqual("#D32F2F", PaletteColor(0).toCsvColor())
        XCTAssertEqual("#00897B", PaletteColor(8).toCsvColor())
        XCTAssertEqual("#aaaaaa", PaletteColor(19).toCsvColor())
        // Out of range clamps to 0
        XCTAssertEqual(0, PaletteColor(-5).paletteIndex)
        XCTAssertEqual(0, PaletteColor(99).paletteIndex)
        XCTAssertLessThan(PaletteColor(2), PaletteColor(10))
    }
}
