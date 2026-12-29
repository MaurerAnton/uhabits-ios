// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `OverviewCardState` & `OverviewCardPresenter`.
public struct OverviewCardState: Equatable, Sendable {
    public let color: PaletteColor
    public let scoreMonthDiff: Double
    public let scoreYearDiff: Double
    public let scoreToday: Double
    public let totalCount: Int

    public init(
        color: PaletteColor,
        scoreMonthDiff: Double,
        scoreYearDiff: Double,
        scoreToday: Double,
        totalCount: Int
    ) {
        self.color = color
        self.scoreMonthDiff = scoreMonthDiff
        self.scoreYearDiff = scoreYearDiff
        self.scoreToday = scoreToday
        self.totalCount = totalCount
    }

    public static func buildState(habit: Habit, today: LocalDate = DateContext.getToday()) -> OverviewCardState {
        let lastMonth = today.minus(30)
        let lastYear = today.minus(365)
        let scoreToday = habit.scores[today].value
        let scoreLastMonth = habit.scores[lastMonth].value
        let scoreLastYear = habit.scores[lastYear].value
        let totalCount = habit.originalEntries.getKnown().filter { $0.value == Entry.yesManual }.count
        return OverviewCardState(
            color: habit.color,
            scoreMonthDiff: scoreToday - scoreLastMonth,
            scoreYearDiff: scoreToday - scoreLastYear,
            scoreToday: scoreToday,
            totalCount: totalCount
        )
    }
}

/// Port of `ScoreCardState` & `ScoreCardPresenter`.
public struct ScoreCardState: Equatable, Sendable {
    public let scores: [Score]
    public let bucketSize: Int
    public let spinnerPosition: Int
    public let color: PaletteColor

    public init(scores: [Score], bucketSize: Int, spinnerPosition: Int, color: PaletteColor) {
        self.scores = scores
        self.bucketSize = bucketSize
        self.spinnerPosition = spinnerPosition
        self.color = color
    }

    public static let bucketSizes = [1, 7, 31, 92, 365]
    public static let spinnerTitles = ["Day", "Week", "Month", "Quarter", "Year"]

    public static func truncateField(forBucketSize bucketSize: Int) -> TruncateField {
        switch bucketSize {
        case 1: return .day
        case 7: return .weekNumber
        case 31: return .month
        case 92: return .quarter
        case 365: return .year
        default: return .month
        }
    }

    public static func buildState(
        habit: Habit,
        firstWeekday: Int,
        spinnerPosition: Int,
        today: LocalDate = DateContext.getToday()
    ) -> ScoreCardState {
        let pos = min(max(0, spinnerPosition), bucketSizes.count - 1)
        let bucketSize = bucketSizes[pos]
        let oldest = habit.computedEntries.getKnown().last?.date ?? today
        let field = truncateField(forBucketSize: bucketSize)
        let firstWeekdayDow = DayOfWeek(oneBased: firstWeekday)

        let rawScores = habit.scores.getByInterval(from: oldest, to: today)
        var grouped: [LocalDate: [Double]] = [:]
        for score in rawScores {
            let truncated = score.date.truncated(to: field, firstWeekday: firstWeekdayDow)
            grouped[truncated, default: []].append(score.value)
        }
        let aggregated = grouped.map { (date, vals) -> Score in
            let avg = vals.isEmpty ? 0.0 : vals.reduce(0.0, +) / Double(vals.count)
            return Score(date: date, value: avg)
        }.sorted { $0.date > $1.date }

        return ScoreCardState(
            scores: aggregated,
            bucketSize: bucketSize,
            spinnerPosition: pos,
            color: habit.color
        )
    }
}

/// Port of `BarCardState` & `BarCardPresenter`.
public struct BarCardState: Equatable, Sendable {
    public let boolSpinnerPosition: Int
    public let numericalSpinnerPosition: Int
    public let bucketSize: Int
    public let color: PaletteColor
    public let entries: [Entry]
    public let isNumerical: Bool

    public init(
        boolSpinnerPosition: Int,
        numericalSpinnerPosition: Int,
        bucketSize: Int,
        color: PaletteColor,
        entries: [Entry],
        isNumerical: Bool
    ) {
        self.boolSpinnerPosition = boolSpinnerPosition
        self.numericalSpinnerPosition = numericalSpinnerPosition
        self.bucketSize = bucketSize
        self.color = color
        self.entries = entries
        self.isNumerical = isNumerical
    }

    public static let numericalBucketSizes = [1, 7, 31, 92, 365]
    public static let boolBucketSizes = [7, 31, 92, 365]
    public static let numericalTitles = ["Day", "Week", "Month", "Quarter", "Year"]
    public static let boolTitles = ["Week", "Month", "Quarter", "Year"]

    public static func buildState(
        habit: Habit,
        firstWeekday: Int,
        numericalSpinnerPosition: Int,
        boolSpinnerPosition: Int,
        today: LocalDate = DateContext.getToday()
    ) -> BarCardState {
        let numPos = min(max(0, numericalSpinnerPosition), numericalBucketSizes.count - 1)
        let boolPos = min(max(0, boolSpinnerPosition), boolBucketSizes.count - 1)
        let bucketSize = habit.isNumerical ? numericalBucketSizes[numPos] : boolBucketSizes[boolPos]
        let oldest = habit.computedEntries.getKnown().last?.date ?? today
        let interval = habit.computedEntries.getByInterval(from: oldest, to: today)
        let field = ScoreCardState.truncateField(forBucketSize: bucketSize)
        let entries = interval.groupedSum(truncateField: field, firstWeekday: firstWeekday, isNumerical: habit.isNumerical)

        return BarCardState(
            boolSpinnerPosition: boolPos,
            numericalSpinnerPosition: numPos,
            bucketSize: bucketSize,
            color: habit.color,
            entries: entries,
            isNumerical: habit.isNumerical
        )
    }
}

/// Port of `StreakCardState` & `StreakCartPresenter`.
public struct StreakCardState: Equatable, Sendable {
    public let color: PaletteColor
    public let bestStreaks: [Streak]

    public init(color: PaletteColor, bestStreaks: [Streak]) {
        self.color = color
        self.bestStreaks = bestStreaks
    }

    public static func buildState(habit: Habit) -> StreakCardState {
        StreakCardState(
            color: habit.color,
            bestStreaks: habit.streaks.getBest(10)
        )
    }
}

/// Port of `HistoryChart.Square` and `HistoryCardState`.
public enum HistorySquare: String, Equatable, Sendable {
    case on = "ON"
    case off = "OFF"
    case grey = "GREY"
    case dimmed = "DIMMED"
    case hatched = "HATCHED"
}

public struct HistoryCardState: Equatable, Sendable {
    public let color: PaletteColor
    public let firstWeekday: DayOfWeek
    public let series: [HistorySquare]
    public let defaultSquare: HistorySquare
    public let notesIndicators: [Bool]
    public let today: LocalDate

    public init(
        color: PaletteColor,
        firstWeekday: DayOfWeek,
        series: [HistorySquare],
        defaultSquare: HistorySquare,
        notesIndicators: [Bool],
        today: LocalDate
    ) {
        self.color = color
        self.firstWeekday = firstWeekday
        self.series = series
        self.defaultSquare = defaultSquare
        self.notesIndicators = notesIndicators
        self.today = today
    }

    public static func buildState(
        habit: Habit,
        firstWeekday: DayOfWeek,
        today: LocalDate = DateContext.getToday()
    ) -> HistoryCardState {
        let oldest = habit.computedEntries.getKnown().last?.date ?? today
        let entries = habit.computedEntries.getByInterval(from: oldest, to: today)
        let series: [HistorySquare]
        if habit.isNumerical {
            series = entries.map { entry in
                if entry.value == Entry.skip {
                    return .hatched
                } else if entry.completed && entry.value > 0 {
                    return .on
                } else if entry.completed {
                    return .dimmed
                } else if entry.value > 0 {
                    return .grey
                } else {
                    return .off
                }
            }
        } else {
            series = entries.map { entry in
                switch entry.value {
                case Entry.yesManual: return .on
                case Entry.yesAuto: return .dimmed
                case Entry.skip: return .hatched
                default: return .off
                }
            }
        }
        let notesIndicators = entries.map { !$0.notes.isEmpty }
        return HistoryCardState(
            color: habit.color,
            firstWeekday: firstWeekday,
            series: series,
            defaultSquare: .off,
            notesIndicators: notesIndicators,
            today: today
        )
    }
}

/// Port of `TargetCardState` & `TargetCardPresenter`.
public struct TargetCardState: Equatable, Sendable {
    public let color: PaletteColor
    public let values: [Double]
    public let targets: [Double]
    public let intervals: [Int]

    public init(color: PaletteColor, values: [Double], targets: [Double], intervals: [Int]) {
        self.color = color
        self.values = values
        self.targets = targets
        self.intervals = intervals
    }

    public static func buildState(
        habit: Habit,
        firstWeekday: Int,
        today: LocalDate = DateContext.getToday()
    ) -> TargetCardState {
        let oldest = habit.computedEntries.getKnown().last?.date ?? today
        let entries = habit.computedEntries.getByInterval(from: oldest, to: today)

        let valueToday = Double(entries.groupedSum(truncateField: .day, firstWeekday: firstWeekday, isNumerical: habit.isNumerical).first?.value ?? 0) / 1000.0
        let skippedToday = Double(entries.countSkippedDays(truncateField: .day, firstWeekday: firstWeekday).first?.value ?? 0)
        let valueWeek = Double(entries.groupedSum(truncateField: .weekNumber, firstWeekday: firstWeekday, isNumerical: habit.isNumerical).first?.value ?? 0) / 1000.0
        let skippedWeek = Double(entries.countSkippedDays(truncateField: .weekNumber, firstWeekday: firstWeekday).first?.value ?? 0)
        let valueMonth = Double(entries.groupedSum(truncateField: .month, firstWeekday: firstWeekday, isNumerical: habit.isNumerical).first?.value ?? 0) / 1000.0
        let skippedMonth = Double(entries.countSkippedDays(truncateField: .month, firstWeekday: firstWeekday).first?.value ?? 0)
        let valueQuarter = Double(entries.groupedSum(truncateField: .quarter, firstWeekday: firstWeekday, isNumerical: habit.isNumerical).first?.value ?? 0) / 1000.0
        let skippedQuarter = Double(entries.countSkippedDays(truncateField: .quarter, firstWeekday: firstWeekday).first?.value ?? 0)
        let valueYear = Double(entries.groupedSum(truncateField: .year, firstWeekday: firstWeekday, isNumerical: habit.isNumerical).first?.value ?? 0) / 1000.0
        let skippedYear = Double(entries.countSkippedDays(truncateField: .year, firstWeekday: firstWeekday).first?.value ?? 0)

        let daysInMonth = today.monthLength
        let daysInWeek = 7
        let daysInQuarter = 91
        let daysInYear = today.yearLength
        let weeksInMonth = daysInMonth / 7
        let weeksInQuarter = 13
        let weeksInYear = 52
        let monthsInQuarter = 3
        let monthsInYear = 12

        let denominator = habit.frequency.denominator
        let dailyTarget = habit.targetValue / Double(max(1, denominator))

        let tToday = dailyTarget
        let tWeek = denominator == 7 ? habit.targetValue : dailyTarget * Double(daysInWeek)
        let tMonth: Double
        switch denominator {
        case 30: tMonth = habit.targetValue
        case 7: tMonth = habit.targetValue * Double(weeksInMonth)
        default: tMonth = dailyTarget * Double(daysInMonth)
        }
        let tQuarter: Double
        switch denominator {
        case 30: tQuarter = habit.targetValue * Double(monthsInQuarter)
        case 7: tQuarter = habit.targetValue * Double(weeksInQuarter)
        default: tQuarter = dailyTarget * Double(daysInQuarter)
        }
        let tYear: Double
        switch denominator {
        case 30: tYear = habit.targetValue * Double(monthsInYear)
        case 7: tYear = habit.targetValue * Double(weeksInYear)
        default: tYear = dailyTarget * Double(daysInYear)
        }

        let values = [valueToday, valueWeek, valueMonth, valueQuarter, valueYear]
        let targets = [
            max(0.0, tToday - dailyTarget * skippedToday),
            max(0.0, tWeek - dailyTarget * skippedWeek),
            max(0.0, tMonth - dailyTarget * skippedMonth),
            max(0.0, tQuarter - dailyTarget * skippedQuarter),
            max(0.0, tYear - dailyTarget * skippedYear)
        ]
        let intervals = [1, 7, 30, 91, 365]

        return TargetCardState(
            color: habit.color,
            values: values,
            targets: targets,
            intervals: intervals
        )
    }
}

/// Port of `FrequencyCardState` & `FrequencyCardPresenter`.
public struct FrequencyCardState: Equatable, Sendable {
    public let color: PaletteColor
    public let firstWeekday: DayOfWeek
    public let frequency: [LocalDate: [Int]]
    public let isNumerical: Bool

    public init(
        color: PaletteColor,
        firstWeekday: DayOfWeek,
        frequency: [LocalDate: [Int]],
        isNumerical: Bool
    ) {
        self.color = color
        self.firstWeekday = firstWeekday
        self.frequency = frequency
        self.isNumerical = isNumerical
    }

    public static func buildState(
        habit: Habit,
        firstWeekday: DayOfWeek
    ) -> FrequencyCardState {
        FrequencyCardState(
            color: habit.color,
            firstWeekday: firstWeekday,
            frequency: habit.originalEntries.computeWeekdayFrequency(isNumerical: habit.isNumerical),
            isNumerical: habit.isNumerical
        )
    }
}

/// Port of `NotesCardState` & `NotesCardPresenter`.
public struct NotesCardState: Equatable, Sendable {
    public let notes: [Entry]
    public let isNumerical: Bool

    public init(notes: [Entry], isNumerical: Bool) {
        self.notes = notes
        self.isNumerical = isNumerical
    }

    public static func buildState(habit: Habit) -> NotesCardState {
        let entries = habit.originalEntries.getKnown().filter { !$0.notes.isEmpty }
        return NotesCardState(notes: entries, isNumerical: habit.isNumerical)
    }
}

/// Port of `SubtitleCardState` & `SubtitleCardPresenter`.
public struct SubtitleCardState: Equatable, Sendable {
    public let category: String
    public let question: String
    public let description: String
    public let unit: String
    public let isNumerical: Bool

    public init(category: String, question: String, description: String, unit: String, isNumerical: Bool) {
        self.category = category
        self.question = question
        self.description = description
        self.unit = unit
        self.isNumerical = isNumerical
    }

    public static func buildState(habit: Habit) -> SubtitleCardState {
        SubtitleCardState(
            category: habit.category,
            question: habit.question,
            description: habit.description,
            unit: habit.isNumerical ? habit.unit : "",
            isNumerical: habit.isNumerical
        )
    }
}

/// Aggregated state mirroring `ShowHabitState`.
public struct ShowHabitState: Equatable, Sendable {
    public let title: String
    public let isNumerical: Bool
    public let color: PaletteColor
    public let frequencyDescription: String
    public let subtitle: SubtitleCardState
    public let overview: OverviewCardState
    public let notes: NotesCardState
    public let target: TargetCardState
    public let streaks: StreakCardState
    public let scores: ScoreCardState
    public let frequency: FrequencyCardState
    public let history: HistoryCardState
    public let bar: BarCardState

    public static func build(
        habit: Habit,
        preferences: Preferences,
        today: LocalDate = DateContext.getToday()
    ) -> ShowHabitState {
        ShowHabitState(
            title: habit.name,
            isNumerical: habit.isNumerical,
            color: habit.color,
            frequencyDescription: habit.frequency.formattedDescription(),
            subtitle: SubtitleCardState.buildState(habit: habit),
            overview: OverviewCardState.buildState(habit: habit, today: today),
            notes: NotesCardState.buildState(habit: habit),
            target: TargetCardState.buildState(habit: habit, firstWeekday: preferences.firstWeekdayInt, today: today),
            streaks: StreakCardState.buildState(habit: habit),
            scores: ScoreCardState.buildState(
                habit: habit,
                firstWeekday: preferences.firstWeekdayInt,
                spinnerPosition: preferences.scoreCardSpinnerPosition,
                today: today
            ),
            frequency: FrequencyCardState.buildState(
                habit: habit,
                firstWeekday: preferences.firstWeekday
            ),
            history: HistoryCardState.buildState(
                habit: habit,
                firstWeekday: preferences.firstWeekday,
                today: today
            ),
            bar: BarCardState.buildState(
                habit: habit,
                firstWeekday: preferences.firstWeekdayInt,
                numericalSpinnerPosition: preferences.barCardNumericalSpinnerPosition,
                boolSpinnerPosition: preferences.barCardBoolSpinnerPosition,
                today: today
            )
        )
    }
}
