// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class ScoreAndStreakTests: XCTestCase {
    private let epsilon = 1e-6
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private var fixtures: HabitFixtures!
    private var today: LocalDate!

    override func setUp() {
        super.setUp()
        today = LocalDate(year: 2015, month: 1, day: 25)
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

    private func assertCloseTo(_ expected: Double, _ actual: Double, _ eps: Double = 1e-6, file: StaticString = #filePath, line: UInt = #line) {
        let diff = abs(expected - actual)
        XCTAssertTrue(diff <= eps, "Expected \(expected) +/- \(eps), got \(actual) (diff=\(diff))", file: file, line: line)
    }

    private func checkScoreValues(_ habit: Habit, _ expectedValues: [Double], file: StaticString = #filePath, line: UInt = #line) {
        var current = today!
        for expected in expectedValues {
            assertCloseTo(expected, habit.scores[current].value, epsilon, file: file, line: line)
            current = current.minus(1)
        }
    }

    // Port of ScoreTest.test_compute_withDailyHabit
    func testComputeWithDailyHabit() {
        let freq = 1.0
        assertCloseTo(0.051922, Score.compute(frequency: freq, previousScore: 0.0, checkmarkValue: 1.0))
        assertCloseTo(0.525961, Score.compute(frequency: freq, previousScore: 0.5, checkmarkValue: 1.0))
        assertCloseTo(0.762981, Score.compute(frequency: freq, previousScore: 0.75, checkmarkValue: 1.0))
        assertCloseTo(0.0, Score.compute(frequency: freq, previousScore: 0.0, checkmarkValue: 0.0))
        assertCloseTo(0.474039, Score.compute(frequency: freq, previousScore: 0.5, checkmarkValue: 0.0))
        assertCloseTo(0.711058, Score.compute(frequency: freq, previousScore: 0.75, checkmarkValue: 0.0))
    }

    // Port of ScoreTest.test_compute_withNonDailyHabit
    func testComputeWithNonDailyHabit() {
        let freq = 1.0 / 3.0
        assertCloseTo(0.030314, Score.compute(frequency: freq, previousScore: 0.0, checkmarkValue: 1.0))
        assertCloseTo(0.515157, Score.compute(frequency: freq, previousScore: 0.5, checkmarkValue: 1.0))
        assertCloseTo(0.757578, Score.compute(frequency: freq, previousScore: 0.75, checkmarkValue: 1.0))
        assertCloseTo(0.0, Score.compute(frequency: freq, previousScore: 0.0, checkmarkValue: 0.0))
        assertCloseTo(0.484842, Score.compute(frequency: freq, previousScore: 0.5, checkmarkValue: 0.0))
        assertCloseTo(0.727263, Score.compute(frequency: freq, previousScore: 0.75, checkmarkValue: 0.0))
    }

    // Port of YesNoScoreListTest.test_getValue
    func testYesNoScoreListGetValue() {
        let habit = fixtures.createEmptyHabit()
        for i in 0..<20 {
            habit.originalEntries.add(Entry(date: today.minus(i), value: Entry.yesManual))
        }
        habit.recompute()
        let expected = [
            0.655747, 0.636894, 0.617008, 0.596033, 0.573910,
            0.550574, 0.525961, 0.500000, 0.472617, 0.443734,
            0.413270, 0.381137, 0.347244, 0.311495, 0.273788,
            0.234017, 0.192067, 0.147820, 0.101149, 0.051922,
            0.000000, 0.000000, 0.000000
        ]
        checkScoreValues(habit, expected)
    }

    // Port of YesNoScoreListTest.test_getValueWithSkip
    func testYesNoScoreListGetValueWithSkip() {
        let habit = fixtures.createEmptyHabit()
        for i in 0..<20 {
            habit.originalEntries.add(Entry(date: today.minus(i), value: Entry.yesManual))
        }
        habit.originalEntries.add(Entry(date: today.minus(5), value: Entry.skip))
        habit.originalEntries.add(Entry(date: today.minus(10), value: Entry.skip))
        habit.originalEntries.add(Entry(date: today.minus(11), value: Entry.skip))
        habit.recompute()
        let expected = [
            0.596033, 0.573910, 0.550574, 0.525961, 0.500000,
            0.472617, 0.472617, 0.443734, 0.413270, 0.381137,
            0.347244, 0.347244, 0.347244, 0.311495, 0.273788,
            0.234017, 0.192067, 0.147820, 0.101149, 0.051922,
            0.000000, 0.000000, 0.000000
        ]
        checkScoreValues(habit, expected)
    }

    // Port of YesNoScoreListTest.test_getValueWithSkip2
    func testYesNoScoreListGetValueWithSkip2() {
        let habit = fixtures.createEmptyHabit()
        habit.originalEntries.add(Entry(date: today.minus(5), value: Entry.yesManual))
        habit.originalEntries.add(Entry(date: today.minus(4), value: Entry.skip))
        habit.recompute()
        let expected = [
            0.041949, 0.044247, 0.046670, 0.049226, 0.051922, 0.051922, 0.0
        ]
        checkScoreValues(habit, expected)
    }

    // Port of YesNoScoreListTest.test_imperfectNonDaily
    func testImperfectNonDaily() {
        let habit = fixtures.createEmptyHabit()
        habit.frequency = Frequency(3, 7)
        var idx = 0
        for _ in 0..<100 {
            for offsetInWeek in 0..<7 {
                if offsetInWeek < 2 {
                    habit.originalEntries.add(Entry(date: today.minus(idx), value: Entry.yesManual))
                }
                idx += 1
            }
        }
        habit.recompute()
        assertCloseTo(2.0 / 3.0, habit.scores[today].value)

        habit.frequency = Frequency(4, 7)
        habit.recompute()
        assertCloseTo(0.5, habit.scores[today].value)
    }

    // Port of YesNoScoreListTest.test_irregularNonDaily
    func testIrregularNonDaily() {
        let habit = fixtures.createEmptyHabit()
        habit.frequency = Frequency(1, 7)
        var idx = 0
        for k in 0..<100 {
            if k % 2 == 0 {
                habit.originalEntries.add(Entry(date: today.minus(idx), value: Entry.yesManual))
            }
            idx += 7
        }
        habit.recompute()
        assertCloseTo(1.0, habit.scores[today].value, 1e-3)
    }

    // Port of YesNoScoreListTest.shouldAchieveHighScoreInReasonableTime
    func testShouldAchieveHighScoreInReasonableTime() {
        let daily = fixtures.createEmptyHabit()
        daily.frequency = .daily
        for i in 0..<90 {
            daily.originalEntries.add(Entry(date: today.minus(i), value: Entry.yesManual))
        }
        daily.recompute()
        XCTAssertGreaterThan(daily.scores[today].value, 0.99)

        let weekly = fixtures.createEmptyHabit()
        weekly.frequency = .weekly
        for i in 0..<39 {
            weekly.originalEntries.add(Entry(date: today.minus(7 * i), value: Entry.yesManual))
        }
        weekly.recompute()
        XCTAssertGreaterThan(weekly.scores[today].value, 0.99)

        let monthly = fixtures.createEmptyHabit()
        monthly.frequency = Frequency(1, 30)
        for i in 0..<18 {
            monthly.originalEntries.add(Entry(date: today.minus(30 * i), value: Entry.yesManual))
        }
        monthly.recompute()
        XCTAssertGreaterThan(monthly.scores[today].value, 0.99)
    }

    // Port of NumericalAtLeastScoreListTest
    func testNumericalAtLeastScoreList() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        for i in 0..<20 {
            habit.originalEntries.add(Entry(date: today.minus(i), value: 2000))
        }
        habit.recompute()
        let expected = [
            0.655747, 0.636894, 0.617008, 0.596033, 0.573910,
            0.550574, 0.525961, 0.500000, 0.472617, 0.443734,
            0.413270, 0.381137, 0.347244, 0.311495, 0.273788,
            0.234017, 0.192067, 0.147820, 0.101149, 0.051922,
            0.000000, 0.000000, 0.000000
        ]
        checkScoreValues(habit, expected)
    }

    func testNumericalAtLeastRecomputeAndOverachieving() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        habit.recompute()
        assertCloseTo(0.0, habit.scores[today].value)
        habit.originalEntries.add(Entry(date: today, value: 2000))
        habit.originalEntries.add(Entry(date: today.minus(1), value: 2000))
        habit.recompute()
        assertCloseTo(0.101149, habit.scores[today].value)
        habit.frequency = Frequency(1, 2)
        habit.recompute()
        assertCloseTo(0.072631, habit.scores[today].value)

        let over = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        over.originalEntries.add(Entry(date: today, value: 10_000_000))
        over.recompute()
        assertCloseTo(0.051922, over.scores[today].value)
    }

    func testNumericalAtLeastWithSkip() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        for i in 0..<10 { habit.originalEntries.add(Entry(date: today.minus(i), value: 2000)) }
        habit.originalEntries.add(Entry(date: today.minus(10), value: Entry.skip))
        for i in 11..<15 { habit.originalEntries.add(Entry(date: today.minus(i), value: 2000)) }
        habit.originalEntries.add(Entry(date: today.minus(15), value: Entry.skip))
        for i in 16..<20 { habit.originalEntries.add(Entry(date: today.minus(i), value: 2000)) }
        habit.recompute()
        let expected = [
            0.617008, 0.596033, 0.573910, 0.550574, 0.525961,
            0.500000, 0.472617, 0.443734, 0.413270, 0.381137,
            0.347244, 0.347244, 0.311495, 0.273788, 0.234017,
            0.192067, 0.192067, 0.147820, 0.101149, 0.051922,
            0.000000, 0.000000, 0.000000
        ]
        checkScoreValues(habit, expected)
    }

    // Port of NumericalAtMostScoreListTest
    func testNumericalAtMostScoreList() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atMost)
        habit.recompute()
        assertCloseTo(1.0, habit.scores[today].value)
        habit.originalEntries.add(Entry(date: today.minus(20), value: 1000))
        for i in 0..<20 {
            habit.originalEntries.add(Entry(date: today.minus(i), value: 5000))
        }
        habit.recompute()
        let expected = [
            0.344253, 0.363106, 0.382992, 0.403967, 0.426090,
            0.449426, 0.474039, 0.500000, 0.527383, 0.556266,
            0.586730, 0.618863, 0.652756, 0.688505, 0.726212,
            0.765983, 0.807933, 0.852180, 0.898851, 0.948078,
            1.0, 0.0, 0.0
        ]
        checkScoreValues(habit, expected)
    }

    func testNumericalAtMostZeroTargetAndProgress() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atMost)
        habit.targetValue = 0.0
        habit.recompute()
        XCTAssertTrue(habit.scores[today].value.isFinite)

        let prog = fixtures.createEmptyNumericalHabit(targetType: .atMost)
        prog.recompute()
        assertCloseTo(1.0, prog.scores[today].value)
        prog.originalEntries.add(Entry(date: today, value: 5000))
        prog.originalEntries.add(Entry(date: today.minus(1), value: 5000))
        prog.recompute()
        assertCloseTo(0.898850, prog.scores[today].value)
        prog.frequency = Frequency(1, 2)
        prog.recompute()
        assertCloseTo(0.927369, prog.scores[today].value)
    }

    // Port of StreakListTest
    func testStreakList() {
        let habit = fixtures.createLongHabit()
        habit.frequency = .daily
        habit.recompute()
        var best = habit.streaks.getBest(4)
        XCTAssertEqual(4, best.count)
        XCTAssertEqual(4, best[0].length)
        XCTAssertEqual(3, best[1].length)
        XCTAssertEqual(5, best[2].length)
        XCTAssertEqual(6, best[3].length)
        best = habit.streaks.getBest(2)
        XCTAssertEqual(2, best.count)
        XCTAssertEqual(5, best[0].length)
        XCTAssertEqual(6, best[1].length)
    }

    func testStreakWithUnknowns() {
        let habit = fixtures.createEmptyHabit()
        habit.originalEntries.clear()
        habit.originalEntries.add(Entry(date: today, value: Entry.yesManual))
        habit.originalEntries.add(Entry(date: today.minus(5), value: Entry.no))
        habit.recompute()
        let best = habit.streaks.getBest(5)
        XCTAssertEqual(1, best.count)
        XCTAssertEqual(1, best[0].length)
    }

    func testStreakSkipDoesNotBreakNumericalAtLeastStreak() {
        let habit = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        habit.originalEntries.add(Entry(date: today, value: 2000))
        habit.originalEntries.add(Entry(date: today.minus(1), value: Entry.skip))
        habit.originalEntries.add(Entry(date: today.minus(2), value: 2000))
        habit.recompute()
        let best = habit.streaks.getBest(10)
        XCTAssertEqual(1, best.count)
        XCTAssertEqual(3, best[0].length)
    }
}
