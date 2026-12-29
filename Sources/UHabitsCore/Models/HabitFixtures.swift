// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.uhabits.core.test.HabitFixtures` plus rich preset sample habits.
public struct HabitFixtures {
    private let modelFactory: ModelFactory
    private let habitList: HabitList

    private static let nonDailyHabitChecks: [Bool] = [
        true, false, false, true, true, true, false, false, true, true
    ]

    private static let nonDailyHabitNotes: [String] = [
        "", "Sick", "Forgot to do it, really", "", "", "", "\"Vacation\"", "", "", ""
    ]

    public init(modelFactory: ModelFactory, habitList: HabitList) {
        self.modelFactory = modelFactory
        self.habitList = habitList
    }

    public func createEmptyHabit(
        name: String = "Meditate",
        color: PaletteColor = PaletteColor(3),
        position: Int = 0,
        category: String = ""
    ) -> Habit {
        let habit = modelFactory.buildHabit()
        habit.name = name
        habit.category = category
        habit.question = "Did you meditate this morning?"
        habit.color = color
        habit.position = position
        habit.frequency = .daily
        saveIfSQLite(habit)
        return habit
    }

    public func createEmptyNumericalHabit(targetType: NumericalHabitType) -> Habit {
        let habit = modelFactory.buildHabit()
        habit.type = .numerical
        habit.name = "Run"
        habit.question = "How many miles did you run today?"
        habit.unit = "miles"
        habit.targetType = targetType
        habit.targetValue = 2.0
        habit.color = PaletteColor(1)
        saveIfSQLite(habit)
        return habit
    }

    public func createLongHabit() -> Habit {
        let habit = createEmptyHabit()
        habit.frequency = Frequency(3, 7)
        habit.color = PaletteColor(4)
        let today = DateContext.getToday()
        let marks: [Int] = [
            0, 1, 3, 5, 7, 8, 9, 10, 12, 14, 15, 17, 19, 20, 26, 27,
            28, 50, 51, 52, 53, 54, 58, 60, 63, 65, 70, 71, 72, 73, 74, 75, 80,
            81, 83, 89, 90, 91, 95, 102, 103, 108, 109, 120
        ]
        for mark in marks {
            habit.originalEntries.add(Entry(date: today.minus(mark), value: Entry.yesManual))
        }
        habit.recompute()
        return habit
    }

    public func createNumericalHabit() -> Habit {
        let habit = modelFactory.buildHabit()
        habit.type = .numerical
        habit.name = "Run"
        habit.question = "How many miles did you run today?"
        habit.unit = "miles"
        habit.targetType = .atLeast
        habit.targetValue = 2.0
        habit.color = PaletteColor(1)
        saveIfSQLite(habit)
        let today = DateContext.getToday()
        let times = [0, 1, 3, 5, 7, 8, 9, 10]
        let values = [100, 200, 300, 400, 500, 600, 700, 800]
        for i in times.indices {
            habit.originalEntries.add(Entry(date: today.minus(times[i]), value: values[i]))
        }
        habit.recompute()
        return habit
    }

    public func createLongNumericalHabit(reference: LocalDate) -> Habit {
        let habit = modelFactory.buildHabit()
        habit.type = .numerical
        habit.name = "Walk"
        habit.question = "How many steps did you walk today?"
        habit.unit = "steps"
        habit.targetType = .atLeast
        habit.targetValue = 100.0
        habit.color = PaletteColor(1)
        saveIfSQLite(habit)
        let times: [Int] = [
            0, 5, 9, 15, 17, 21, 23, 27, 28, 35, 41, 45, 47, 53, 56, 62, 70, 73, 78,
            83, 86, 94, 101, 106, 113, 114, 120, 126, 130, 133, 141, 143, 148, 151, 157, 164,
            166, 171, 173, 176, 179, 183, 191, 259, 264, 268, 270, 275, 282, 284, 289, 295,
            302, 306, 310, 315, 323, 325, 328, 335, 343, 349, 351, 353, 357, 359, 360, 367,
            372, 376, 380, 385, 393, 400, 404, 412, 415, 418, 422, 425, 433, 437, 444, 449,
            455, 460, 462, 465, 470, 471, 479, 481, 485, 489, 494, 495, 500, 501, 503, 507
        ]
        let values: [Int] = [
            230, 306, 148, 281, 134, 285, 104, 158, 325, 236, 303, 210, 118, 124,
            301, 201, 156, 376, 347, 367, 396, 134, 160, 381, 155, 354, 231, 134, 164, 354,
            236, 398, 199, 221, 208, 397, 253, 276, 214, 341, 299, 221, 353, 250, 341, 168,
            374, 205, 182, 217, 297, 321, 104, 237, 294, 110, 136, 229, 102, 271, 250, 294,
            158, 319, 379, 126, 282, 155, 288, 159, 215, 247, 207, 226, 244, 158, 371, 219,
            272, 228, 350, 153, 356, 279, 394, 202, 213, 214, 112, 248, 139, 245, 165, 256,
            370, 187, 208, 231, 341, 312
        ]
        for i in times.indices {
            habit.originalEntries.add(Entry(date: reference.minus(times[i]), value: values[i]))
        }
        habit.recompute()
        return habit
    }

    public func createShortHabit() -> Habit {
        let habit = modelFactory.buildHabit()
        habit.name = "Wake up early"
        habit.question = "Did you wake up before 6am?"
        habit.frequency = Frequency(2, 3)
        saveIfSQLite(habit)
        var timestamp = DateContext.getToday()
        for i in Self.nonDailyHabitChecks.indices {
            let value = Self.nonDailyHabitChecks[i] ? Entry.yesManual : Entry.no
            habit.originalEntries.add(Entry(date: timestamp, value: value, notes: Self.nonDailyHabitNotes[i]))
            timestamp = timestamp.minus(1)
        }
        habit.recompute()
        return habit
    }

    private func saveIfSQLite(_ habit: Habit) {
        if habit.originalEntries is SQLiteEntryList {
            habitList.add(habit)
        }
    }

    /// Populates rich demo habits for fresh installs so charts and lists are immediately informative.
    @discardableResult
    public func seedDefaultSamples() -> [Habit] {
        let today = DateContext.getToday()
        let calendar = DateContext.getFirstWeekday()

        // 1. Daily boolean habit: Meditate
        let meditate = modelFactory.buildHabit()
        meditate.name = "Meditate"
        meditate.question = "Did you meditate this morning?"
        meditate.color = PaletteColor(8)
        meditate.frequency = .daily
        habitList.add(meditate)
        for offset in 0..<45 {
            if offset % 7 == 6 && offset > 10 { continue }
            let notes = offset == 0 ? "Felt calm and focused" : (offset == 15 ? "20 min breath focus" : "")
            meditate.originalEntries.add(Entry(date: today.minus(offset), value: Entry.yesManual, notes: notes))
        }
        meditate.recompute()

        // 2. Weekly boolean habit: Read 3 times per week
        let read = modelFactory.buildHabit()
        read.name = "Read a book"
        read.question = "Did you read 20 pages today?"
        read.color = PaletteColor(11)
        read.frequency = .threeTimesPerWeek
        read.category = "Learning"
        habitList.add(read)
        for offset in 0..<60 {
            if offset % 7 == 0 || offset % 7 == 2 || offset % 7 == 4 {
                let notes = offset == 4 ? "Finished chapter 3" : ""
                read.originalEntries.add(Entry(date: today.minus(offset), value: Entry.yesManual, notes: notes))
            }
        }
        read.recompute()

        // 3. Numerical AT_LEAST habit: Drink water (liters)
        let water = modelFactory.buildHabit()
        water.type = .numerical
        water.name = "Drink water"
        water.question = "How many liters of water did you drink?"
        water.unit = "L"
        water.targetType = .atLeast
        water.targetValue = 2.0
        water.color = PaletteColor(9)
        water.category = "Health"
        habitList.add(water)
        for offset in 0..<45 {
            let liters = 1.5 + Double((offset * 7) % 5) * 0.25
            let raw = Int((liters * 1000.0).rounded())
            let notes = offset == 1 ? "Stayed hydrated during workout" : ""
            water.originalEntries.add(Entry(date: today.minus(offset), value: raw, notes: notes))
        }
        water.recompute()
        _ = calendar

        habitList.resort()
        return [meditate, read, water]
    }
}
