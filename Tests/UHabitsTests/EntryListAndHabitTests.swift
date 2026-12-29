// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class EntryListAndHabitTests: XCTestCase {
    private let today = LocalDate(year: 2015, month: 1, day: 25)
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private var fixtures: HabitFixtures!

    override func setUp() {
        super.setUp()
        DateContext.setToday(today)
        DateContext.setFirstWeekday(.sunday)
        habitList = MemoryHabitList()
        modelFactory = ModelFactory(habitList: habitList)
        fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
    }

    override func tearDown() {
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    private func day(_ offset: Int) -> LocalDate {
        today.minus(offset)
    }

    // Port of EntryListTest.testEmptyList
    func testEmptyList() {
        let entries = EntryList()
        XCTAssertEqual(Entry(date: day(0), value: Entry.unknown), entries.get(day(0)))
        XCTAssertEqual(Entry(date: day(2), value: Entry.unknown), entries.get(day(2)))
        XCTAssertEqual(Entry(date: day(5), value: Entry.unknown), entries.get(day(5)))

        entries.add(Entry(date: day(0), value: 10))
        entries.add(Entry(date: day(0), value: 15))
        entries.add(Entry(date: day(5), value: 20))
        entries.add(Entry(date: day(8), value: 30))

        XCTAssertEqual(Entry(date: day(0), value: 15), entries.get(day(0)))
        XCTAssertEqual(Entry(date: day(5), value: 20), entries.get(day(5)))
        XCTAssertEqual(Entry(date: day(8), value: 30), entries.get(day(8)))

        let known = entries.getKnown()
        XCTAssertEqual(3, known.count)
        XCTAssertEqual(Entry(date: day(0), value: 15), known[0])
        XCTAssertEqual(Entry(date: day(5), value: 20), known[1])
        XCTAssertEqual(Entry(date: day(8), value: 30), known[2])

        let actual = entries.getByInterval(from: day(5), to: today)
        XCTAssertEqual(6, actual.count)
        XCTAssertEqual(Entry(date: day(0), value: 15), actual[0])
        XCTAssertEqual(Entry(date: day(1), value: Entry.unknown), actual[1])
        XCTAssertEqual(Entry(date: day(5), value: 20), actual[5])
    }

    // Port of EntryListTest.testComputeBoolean
    func testComputeBoolean() {
        let original = EntryList()
        original.add(Entry(date: day(4), value: Entry.yesManual))
        original.add(Entry(date: day(9), value: Entry.yesManual))
        original.add(Entry(date: day(10), value: Entry.yesManual))

        let computed = EntryList()
        computed.recomputeFrom(originalEntries: original, frequency: Frequency(1, 3), isNumerical: false)

        let expected = [
            Entry(date: day(2), value: Entry.yesAuto),
            Entry(date: day(3), value: Entry.yesAuto),
            Entry(date: day(4), value: Entry.yesManual),
            Entry(date: day(7), value: Entry.yesAuto),
            Entry(date: day(8), value: Entry.yesAuto),
            Entry(date: day(9), value: Entry.yesManual),
            Entry(date: day(10), value: Entry.yesManual),
            Entry(date: day(11), value: Entry.yesAuto),
            Entry(date: day(12), value: Entry.yesAuto)
        ]
        XCTAssertEqual(expected, computed.getKnown())

        computed.recomputeFrom(originalEntries: EntryList(), frequency: Frequency(1, 3), isNumerical: false)
        XCTAssertEqual([], computed.getKnown())
    }

    // Port of EntryListTest.testComputeNumericalDaily
    func testComputeNumericalDaily() {
        let original = EntryList()
        original.add(Entry(date: day(4), value: 100))
        original.add(Entry(date: day(9), value: 200))
        original.add(Entry(date: day(10), value: 300))

        let computed = EntryList()
        computed.recomputeFrom(originalEntries: original, frequency: .daily, isNumerical: true)
        let expected = [
            Entry(date: day(0), value: Entry.unknown),
            Entry(date: day(1), value: Entry.unknown),
            Entry(date: day(2), value: Entry.unknown),
            Entry(date: day(3), value: Entry.unknown),
            Entry(date: day(4), value: 100),
            Entry(date: day(5), value: Entry.unknown),
            Entry(date: day(6), value: Entry.unknown),
            Entry(date: day(7), value: Entry.unknown),
            Entry(date: day(8), value: Entry.unknown),
            Entry(date: day(9), value: 200),
            Entry(date: day(10), value: 300)
        ]
        XCTAssertEqual(expected, computed.getKnown())
    }

    // Port of EntryListTest.testComputeNumericalWeekly
    func testComputeNumericalWeekly() {
        let original = EntryList()
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 12), value: 30_000))
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 15), value: 20_000))
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 19), value: 45_000))
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 20), value: Entry.skip))
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 21), value: 20_000))
        original.add(Entry(date: LocalDate(year: 2015, month: 1, day: 25), value: 70_000))

        let computed = EntryList()
        computed.recomputeFrom(originalEntries: original, frequency: .weekly, isNumerical: true)
        computed.recomputeCompletion(frequency: .weekly, isNumerical: true, targetType: .atLeast, targetValue: 70.0)

        let expected = [
            Entry(date: LocalDate(year: 2015, month: 1, day: 25), value: 70_000, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 24), value: Entry.unknown, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 23), value: Entry.unknown, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 22), value: Entry.unknown, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 21), value: 20_000, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 20), value: Entry.skip, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 19), value: 45_000, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 18), value: Entry.unknown, notes: "", completed: true),
            Entry(date: LocalDate(year: 2015, month: 1, day: 17), value: Entry.unknown, notes: "", completed: false),
            Entry(date: LocalDate(year: 2015, month: 1, day: 16), value: Entry.unknown, notes: "", completed: false),
            Entry(date: LocalDate(year: 2015, month: 1, day: 15), value: 20_000, notes: "", completed: false),
            Entry(date: LocalDate(year: 2015, month: 1, day: 14), value: Entry.unknown, notes: "", completed: false),
            Entry(date: LocalDate(year: 2015, month: 1, day: 13), value: Entry.unknown, notes: "", completed: false),
            Entry(date: LocalDate(year: 2015, month: 1, day: 12), value: 30_000, notes: "", completed: false)
        ]
        XCTAssertEqual(expected, computed.getKnown())
    }

    // Port of EntryListTest.testGroupByNumerical
    func testGroupByNumerical() {
        let habit = fixtures.createLongNumericalHabit(reference: LocalDate(year: 2014, month: 6, day: 1))
        let entries = habit.originalEntries.getKnown()

        let byMonth = entries.groupedSum(truncateField: .month, isNumerical: true)
        XCTAssertEqual(17, byMonth.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 6, day: 1), value: 230), byMonth[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 12, day: 1), value: 1988), byMonth[6])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 5, day: 1), value: 1271), byMonth[12])

        let byQuarter = entries.groupedSum(truncateField: .quarter, isNumerical: true)
        XCTAssertEqual(6, byQuarter.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 4, day: 1), value: 3263), byQuarter[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 7, day: 1), value: 3838), byQuarter[3])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 1, day: 1), value: 4975), byQuarter[5])

        let byYear = entries.groupedSum(truncateField: .year, isNumerical: true)
        XCTAssertEqual(2, byYear.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 1, day: 1), value: 8227), byYear[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 1, day: 1), value: 16172), byYear[1])
    }

    // Port of EntryListTest.testGroupByBoolean
    func testGroupByBoolean() {
        let offsets = [
            0, 5, 9, 15, 17, 21, 23, 27, 28, 35, 41, 45, 47, 53, 56, 62, 70, 73, 78,
            83, 86, 94, 101, 106, 113, 114, 120, 126, 130, 133, 141, 143, 148, 151, 157, 164,
            166, 171, 173, 176, 179, 183, 191, 259, 264, 268, 270, 275, 282, 284, 289, 295,
            302, 306, 310, 315, 323, 325, 328, 335, 343, 349, 351, 353, 357, 359, 360, 367,
            372, 376, 380, 385, 393, 400, 404, 412, 415, 418, 422, 425, 433, 437, 444, 449,
            455, 460, 462, 465, 470, 471, 479, 481, 485, 489, 494, 495, 500, 501, 503, 507
        ]
        let reference = LocalDate(year: 2014, month: 6, day: 1)
        let entries = EntryList()
        for offset in offsets {
            entries.add(Entry(date: reference.minus(offset), value: Entry.yesManual))
        }

        let byMonth = entries.getKnown().groupedSum(truncateField: .month, isNumerical: false)
        XCTAssertEqual(17, byMonth.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 6, day: 1), value: 1000), byMonth[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 12, day: 1), value: 7000), byMonth[6])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 5, day: 1), value: 6000), byMonth[12])

        let byQuarter = entries.getKnown().groupedSum(truncateField: .quarter, isNumerical: false)
        XCTAssertEqual(6, byQuarter.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 4, day: 1), value: 15_000), byQuarter[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 7, day: 1), value: 17_000), byQuarter[3])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 1, day: 1), value: 20_000), byQuarter[5])

        let byYear = entries.getKnown().groupedSum(truncateField: .year, isNumerical: false)
        XCTAssertEqual(2, byYear.count)
        XCTAssertEqual(Entry(date: LocalDate(year: 2014, month: 1, day: 1), value: 34_000), byYear[0])
        XCTAssertEqual(Entry(date: LocalDate(year: 2013, month: 1, day: 1), value: 66_000), byYear[1])
    }

    // Port of EntryListTest.testAddFromInterval & testSnapIntervalsTogether & testBuildIntervals
    func testIntervals() {
        let entries = [
            Entry(date: day(1), value: Entry.yesManual),
            Entry(date: day(2), value: Entry.no, notes: "Test"),
            Entry(date: day(4), value: Entry.no),
            Entry(date: day(5), value: Entry.yesManual),
            Entry(date: day(10), value: Entry.yesManual),
            Entry(date: day(11), value: Entry.no)
        ]
        let intervals = [
            EntryList.Interval(begin: day(2), center: day(2), end: day(1)),
            EntryList.Interval(begin: day(6), center: day(5), end: day(4)),
            EntryList.Interval(begin: day(10), center: day(8), end: day(8))
        ]
        let expected = [
            Entry(date: day(1), value: Entry.yesManual),
            Entry(date: day(2), value: Entry.yesAuto, notes: "Test"),
            Entry(date: day(3), value: Entry.unknown),
            Entry(date: day(4), value: Entry.yesAuto),
            Entry(date: day(5), value: Entry.yesManual),
            Entry(date: day(6), value: Entry.yesAuto),
            Entry(date: day(7), value: Entry.unknown),
            Entry(date: day(8), value: Entry.yesAuto, notes: "", completed: false),
            Entry(date: day(9), value: Entry.yesAuto),
            Entry(date: day(10), value: Entry.yesManual),
            Entry(date: day(11), value: Entry.no)
        ]
        XCTAssertEqual(expected, EntryList.buildEntriesFromInterval(original: entries, intervals: intervals))

        var snap1 = [
            EntryList.Interval(begin: day(8), center: day(8), end: day(2)),
            EntryList.Interval(begin: day(12), center: day(12), end: day(6)),
            EntryList.Interval(begin: day(20), center: day(20), end: day(14)),
            EntryList.Interval(begin: day(27), center: day(27), end: day(21))
        ]
        EntryList.snapIntervalsTogether(&snap1)
        XCTAssertEqual([
            EntryList.Interval(begin: day(8), center: day(8), end: day(2)),
            EntryList.Interval(begin: day(15), center: day(12), end: day(9)),
            EntryList.Interval(begin: day(22), center: day(20), end: day(16)),
            EntryList.Interval(begin: day(29), center: day(27), end: day(23))
        ], snap1)

        let bi = EntryList.buildIntervals(frequency: .twoTimesPerWeek, entries: [
            Entry(date: day(8), value: Entry.yesManual),
            Entry(date: day(15), value: Entry.yesManual),
            Entry(date: day(18), value: Entry.yesManual),
            Entry(date: day(22), value: Entry.yesManual),
            Entry(date: day(23), value: Entry.yesManual)
        ])
        XCTAssertEqual([
            EntryList.Interval(begin: day(18), center: day(15), end: day(12)),
            EntryList.Interval(begin: day(22), center: day(18), end: day(16)),
            EntryList.Interval(begin: day(23), center: day(22), end: day(17))
        ], bi)
    }

    // Port of HabitMatcherTest.testSearch
    func testHabitMatcherSearch() {
        let h1 = modelFactory.buildHabit(); h1.name = "Yoga practice"
        let h2 = modelFactory.buildHabit(); h2.name = "Running"; h2.question = "Did you run today?"; h2.description = "daily jog"
        let h3 = modelFactory.buildHabit(); h3.name = "Exercise"; h3.question = "Did you do yoga today?"
        let h4 = modelFactory.buildHabit(); h4.name = "M\u{00E9}diter"; h4.description = "mindfulness session"
        let h5 = modelFactory.buildHabit(); h5.name = "\u{1F9D8} Stretching"
        let h6 = modelFactory.buildHabit(); h6.name = "10k Run"
        let all = [h1, h2, h3, h4, h5, h6]

        func match(_ q: String) -> [String] {
            let m = HabitMatcher(isArchivedAllowed: true, searchQuery: q)
            return all.filter { m.matches($0) }.map { $0.name }
        }
        XCTAssertEqual(["Yoga practice", "Exercise"], match("yoga"))
        XCTAssertEqual(["Running", "10k Run"], match("run"))
        XCTAssertEqual(["Running"], match("jog"))
        XCTAssertEqual(["Yoga practice", "Exercise"], match("YOGA"))
        XCTAssertEqual(["Yoga practice", "Exercise"], match("  yoga  "))
        XCTAssertEqual(6, match("").count)
    }

    func testMemoryHabitListCRUDAndSorting() {
        let a = fixtures.createEmptyHabit(name: "Alpha", color: PaletteColor(2), category: "Health")
        let b = fixtures.createEmptyHabit(name: "Beta", color: PaletteColor(8), category: "Health")
        habitList.add(a)
        habitList.add(b)
        XCTAssertEqual(2, habitList.size())
        XCTAssertEqual("Alpha", habitList.getByPosition(0)?.name)
        XCTAssertEqual("Beta", habitList.getByPosition(1)?.name)
        XCTAssertNotNil(habitList.getById(a.id!))
        XCTAssertNotNil(habitList.getByUUID(a.uuid))

        habitList.primaryOrder = .byNameDesc
        XCTAssertEqual("Beta", habitList.getByPosition(0)?.name)

        habitList.primaryOrder = .byColorAsc
        XCTAssertEqual("Alpha", habitList.getByPosition(0)?.name)

        habitList.primaryOrder = .byPosition
        habitList.moveBefore(b, ref: a)
        XCTAssertEqual("Beta", habitList.getByPosition(0)?.name)

        let filtered = habitList.getFiltered(HabitMatcher(searchQuery: "Alp"))
        XCTAssertEqual(1, filtered.size())
        habitList.remove(b)
        XCTAssertEqual(1, habitList.size())
    }

    func testHabitFiltersAndSortingOrders() {
        let active1 = modelFactory.buildHabit()
        active1.name = "Zeta"; active1.color = PaletteColor(5); active1.category = "CatB"
        active1.originalEntries.add(Entry(date: today, value: Entry.yesManual)); active1.recompute()
        habitList.add(active1)

        let active2 = modelFactory.buildHabit()
        active2.name = "Alpha"; active2.color = PaletteColor(1); active2.category = "CatA"
        active2.originalEntries.add(Entry(date: today, value: Entry.no)); active2.recompute()
        habitList.add(active2)

        let archived = modelFactory.buildHabit()
        archived.name = "Old"; archived.isArchived = true
        habitList.add(archived)

        // Category sorts first (empty category first, then alphabetical)
        habitList.primaryOrder = .byScoreDesc
        XCTAssertEqual(["Old", "Alpha", "Zeta"], habitList.allHabits().map { $0.name })

        let withoutArchived = habitList.getFiltered(HabitMatcher(isArchivedAllowed: false, isCompletedAllowed: true))
        XCTAssertEqual(2, withoutArchived.size())

        let hideCompleted = habitList.getFiltered(HabitMatcher(isArchivedAllowed: true, isCompletedAllowed: false))
        XCTAssertEqual(2, hideCompleted.size()) // Old (empty) + Alpha (NO)
    }
}
