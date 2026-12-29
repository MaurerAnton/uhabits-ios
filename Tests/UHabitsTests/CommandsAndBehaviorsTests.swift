// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import UHabitsCore

final class CommandsAndBehaviorsTests: XCTestCase {
    private var habitList: MemoryHabitList!
    private var modelFactory: ModelFactory!
    private var runner: CommandRunner!
    private var fixtures: HabitFixtures!
    private var prefs: Preferences!
    private var screen: RecordingListHabitsScreen!

    override func setUp() {
        super.setUp()
        DateContext.setToday(LocalDate(year: 2025, month: 4, day: 10))
        DateContext.setFirstWeekday(.sunday)
        habitList = MemoryHabitList()
        modelFactory = ModelFactory(habitList: habitList)
        runner = CommandRunner()
        fixtures = HabitFixtures(modelFactory: modelFactory, habitList: habitList)
        prefs = Preferences(storage: MemoryPreferencesStorage())
        screen = RecordingListHabitsScreen()
    }

    override func tearDown() {
        DateContext.resetToday()
        DateContext.resetFirstWeekday()
        super.tearDown()
    }

    func testCreateEditDeleteAndArchiveCommands() {
        let habit = fixtures.createEmptyHabit(name: "Walk", color: PaletteColor(4))
        runner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: habit))
        XCTAssertEqual(1, habitList.size())
        XCTAssertNotNil(habit.id)

        // Edit habit
        let modified = habit.snapshot()
        modified.name = "Run"
        modified.frequency = Frequency(2, 7)
        modified.isArchived = false
        runner.run(EditHabitCommand(habitList: habitList, habitId: habit.id!, modified: modified))
        XCTAssertEqual("Run", habitList.getById(habit.id!)?.name)
        XCTAssertEqual(Frequency(2, 7), habitList.getById(habit.id!)?.frequency)

        // Color command
        runner.run(ChangeHabitColorCommand(habitList: habitList, selected: [habit], newColor: PaletteColor(12)))
        XCTAssertEqual(12, habit.color.paletteIndex)

        // Category & rename category
        runner.run(ChangeHabitCategoryCommand(habitList: habitList, selected: [habit], category: "Fitness"))
        XCTAssertEqual("Fitness", habit.category)
        runner.run(RenameCategoryCommand(habitList: habitList, oldCategory: "Fitness", newCategory: "Health"))
        XCTAssertEqual("Health", habit.category)

        // Archive & unarchive
        runner.run(ArchiveHabitsCommand(habitList: habitList, selected: [habit]))
        XCTAssertTrue(habit.isArchived)
        runner.run(UnarchiveHabitsCommand(habitList: habitList, selected: [habit]))
        XCTAssertFalse(habit.isArchived)

        // Repetition command
        let today = DateContext.getToday()
        runner.run(CreateRepetitionCommand(habitList: habitList, habit: habit, timestamp: today, value: Entry.yesManual, notes: "Great"))
        XCTAssertTrue(habit.isCompletedToday())
        XCTAssertGreaterThan(habit.scores[today].value, 0.05)

        // Reorder
        let second = fixtureWithAddedHabit("Pushups")
        runner.run(ReorderHabitCommand(habitList: habitList, habit: second, target: .before(habit), category: habit.category))
        XCTAssertEqual("Pushups", habitList.getByPosition(0)?.name)

        // Delete
        runner.run(DeleteHabitsCommand(habitList: habitList, selected: [habit]))
        XCTAssertEqual(1, habitList.size())
    }

    private func fixtureWithAddedHabit(_ name: String) -> Habit {
        let h = modelFactory.buildHabit()
        h.name = name
        habitList.add(h)
        return h
    }

    func testCommandRunnerListenerAndUndo() {
        var received: [String] = []
        let token = runner.addListener { cmd in
            received.append(cmd.name)
        }
        let h = fixtures.createEmptyHabit(name: "Test")
        runner.run(CreateHabitCommand(modelFactory: modelFactory, habitList: habitList, habit: h))
        XCTAssertEqual(1, received.count)
        runner.removeListener(token)
        runner.run(ArchiveHabitsCommand(habitList: habitList, selected: [h]))
        XCTAssertEqual(1, received.count)

        var undone = false
        runner.pushUndo { undone = true }
        XCTAssertTrue(runner.canUndo)
        runner.undo()
        XCTAssertTrue(undone)
        XCTAssertFalse(runner.canUndo)
    }

    // Port of HintListTest & HintPresenterTest
    func testHintListAndPresenter() {
        let hints = ["Hint A", "Hint B"]
        let list = HintList(prefs: prefs, hints: hints)
        XCTAssertFalse(list.shouldShow())
        XCTAssertNil(list.pop())

        let yesterday = DateContext.getToday().minus(1)
        prefs.updateLastHint(number: 0, date: yesterday)
        // lastHintNumber = 0 => next = 1 => returns hints[1]
        let presenter = HintPresenter(hintList: list)
        let state = presenter.initial()
        XCTAssertTrue(state.visible)
        XCTAssertEqual("Hint B", state.text)
        XCTAssertEqual(.hidden, presenter.dismissed())
        // Exhausted
        XCTAssertNil(list.pop())
    }

    // Port of ListHabitsBehaviorTest
    func testListHabitsBehavior() {
        let behavior = ListHabitsBehavior(
            habitList: habitList,
            preferences: prefs,
            screen: screen,
            commandRunner: runner,
            modelFactory: modelFactory,
            reminderScheduler: MemoryReminderScheduler()
        )
        let habit = fixtureWithAddedHabit("Meditate")
        let today = DateContext.getToday()

        behavior.onHabitTapped(habit)
        XCTAssertEqual("Meditate", screen.lastOpenedHabit?.name)

        behavior.onHabitLongPressed(habit)
        XCTAssertFalse(screen.lastEditWasNew)
        behavior.onAddHabitButton()
        XCTAssertTrue(screen.lastEditWasNew)

        // Direct toggle checkmark: UNKNOWN -> YES_MANUAL
        behavior.onCheckmarkToggled(habit, date: today)
        XCTAssertEqual(Entry.yesManual, habit.originalEntries.get(today).value)
        XCTAssertTrue(habit.isCompletedToday())

        // Edit range fill
        let from = today.minus(2)
        behavior.onHistoryEditorConfirmed(habit: habit, from: from, to: today, value: Entry.yesManual)
        XCTAssertTrue(habit.isCompletedOn(from))
        XCTAssertTrue(habit.isCompletedOn(today.minus(1)))
    }

    // Port of ListHabitsSelectionMenuBehaviorTest
    func testSelectionMenuBehavior() {
        let h1 = fixtureWithAddedHabit("One")
        let h2 = fixtureWithAddedHabit("Two")
        let menu = ListHabitsSelectionMenuBehavior(habitList: habitList, screen: screen, commandRunner: runner)
        XCTAssertFalse(menu.canArchive())
        menu.toggle(h1)
        menu.toggle(h2)
        XCTAssertTrue(menu.isSelected(h1))
        XCTAssertTrue(menu.canArchive())

        menu.onChangeColor() // Recording screen doesn't callback, selection remains; test archive:
        menu.onArchiveHabits()
        XCTAssertTrue(h1.isArchived)
        XCTAssertTrue(h2.isArchived)
        XCTAssertTrue(menu.selection.isEmpty)

        menu.toggle(h1)
        XCTAssertTrue(menu.canUnarchive())
        menu.onUnarchiveHabits()
        XCTAssertFalse(h1.isArchived)

        menu.toggle(h1)
        menu.onDeleteHabits()
        XCTAssertEqual(1, habitList.size())
    }

    // Port of ShowHabitMenuPresenterTest
    func testShowHabitMenuPresenterAndRandomize() {
        let habit = fixtureWithAddedHabit("Random Habit")
        let presenter = ShowHabitMenuPresenter(
            commandRunner: runner,
            habit: habit,
            habitList: habitList,
            screen: screen,
            preferences: prefs
        )
        XCTAssertTrue(presenter.canArchive())
        XCTAssertFalse(presenter.canUnarchive())
        presenter.onArchiveHabits()
        XCTAssertTrue(habit.isArchived)
        XCTAssertTrue(presenter.canUnarchive())
        presenter.onUnarchiveHabits()
        XCTAssertFalse(habit.isArchived)

        presenter.onRandomize(seed: 42)
        XCTAssertGreaterThan(habit.originalEntries.count, 100)
        XCTAssertGreaterThan(habit.scores[DateContext.getToday()].value, 0.0)

        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits-exp-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: outDir) }
        presenter.onExportCSV(outputDirectory: outDir)
        XCTAssertEqual(1, screen.sentFiles.count)
    }

    func testHistoryCardBehaviorTapRules() {
        let habit = fixtureWithAddedHabit("Read")
        let behavior = HistoryCardBehavior(habit: habit, preferences: prefs)
        let today = DateContext.getToday()

        prefs.isShortToggleEnabled = true
        XCTAssertEqual(.toggleDirectly(today), behavior.resolveTap(date: today, kind: .shortPress))
        XCTAssertEqual(.showCheckmarkPopup(today), behavior.resolveTap(date: today, kind: .longPress))

        prefs.isShortToggleEnabled = false
        XCTAssertEqual(.showCheckmarkPopup(today), behavior.resolveTap(date: today, kind: .shortPress))
        XCTAssertEqual(.toggleDirectly(today), behavior.resolveTap(date: today, kind: .longPress))

        let numHabit = fixtures.createEmptyNumericalHabit(targetType: .atLeast)
        behavior.applyNumberInput(date: today, value: 3.5, notes: "Good", commandRunner: runner, habitList: habitList)
        XCTAssertEqual(3500, numHabit.originalEntries.get(today).value)
        XCTAssertEqual("Good", numHabit.originalEntries.get(today).notes)
    }
}
