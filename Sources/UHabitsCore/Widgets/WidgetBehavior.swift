// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Geometry calculator mirroring `org.isoron.uhabits.core.ui.views.HistoryChart`, used both
/// for unit-testing click coordinate math and for SwiftUI Canvas rendering.
public struct HistoryChartLayout: Sendable {
    public let width: Double
    public let height: Double
    public let padding: Double
    public let squareSize: Double
    public let squareSpacing: Double
    public let nColumns: Int
    public let topLeftOffset: Int
    public let topLeftDate: LocalDate
    public let today: LocalDate
    public let firstWeekday: DayOfWeek
    public let dataOffset: Int

    public init(
        width: Double,
        height: Double,
        padding: Double = 0.0,
        firstWeekday: DayOfWeek = .sunday,
        today: LocalDate,
        dataOffset: Int = 0,
        weekdayColumnWidth: Double = 0.0
    ) {
        self.width = width
        self.height = height
        self.padding = padding
        self.today = today
        self.firstWeekday = firstWeekday
        self.dataOffset = dataOffset
        self.squareSpacing = 1.0
        let sq = ((height - 2.0 * padding) / 8.0).rounded()
        self.squareSize = sq
        let cols = Int(floor((width - 2.0 * padding - weekdayColumnWidth) / sq))
        self.nColumns = cols
        let firstWeekdayOffset = (
            today.dayOfWeek.daysSinceSunday - firstWeekday.daysSinceSunday + 7
        ) % 7
        let tlOffset = (cols - 1 + dataOffset) * 7 + firstWeekdayOffset
        self.topLeftOffset = tlOffset
        self.topLeftDate = today.minus(tlOffset)
    }

    /// Returns the date clicked at canvas coordinates `(x, y)`, or nil if header/axis/out-of-bounds/future.
    public func date(atX x: Double, y: Double) -> LocalDate? {
        guard squareSize > 0 else { return nil }
        let col = Int((x - padding) / squareSize)
        let row = Int((y - padding) / squareSize)
        let offset = col * 7 + (row - 1)
        if x - padding < 0 || row == 0 || row > 7 || col == nColumns || col < 0 {
            return nil
        }
        // Matches upstream offset check (only dates <= today)
        // Upstream checks clickedDate > today -> ignore; note upstream formula uses col*7+(row-1) relative to topLeftOffset
        let gridOffset = topLeftOffset - 7 * col - row
        if gridOffset < 0 { return nil }
        let clickedDate = topLeftDate.plus(7 * col + row)
        if clickedDate.isNewerThan(today) { return nil }
        _ = offset
        return clickedDate
    }

    /// Returns dates and offsets for every visible grid cell (newest-first series indexed by offset from today).
    public func visibleCells() -> [(col: Int, row: Int, date: LocalDate, offset: Int)] {
        var cells: [(Int, Int, LocalDate, Int)] = []
        guard nColumns > 0 && squareSize > 0 else { return cells }
        for col in 0..<nColumns {
            let topOffset = topLeftOffset - 7 * col
            let topDate = topLeftDate.plus(7 * col)
            for row in 0..<7 {
                let offset = topOffset - row
                if offset < 0 { continue }
                let date = topDate.plus(row)
                cells.append((col, row, date, offset))
            }
        }
        return cells
    }
}

/// Port of `org.isoron.uhabits.core.ui.widgets.WidgetBehavior`
/// Computes habit completion summaries and today's status for widgets.
public struct WidgetBehavior {
    public struct TodayStatus: Equatable, Sendable {
        public let totalCount: Int
        public let completedCount: Int
        public let scoreSum: Double

        public var averageScore: Double {
            totalCount > 0 ? scoreSum / Double(totalCount) : 0.0
        }
    }

    public static func computeTodayStatus(
        habitList: HabitList,
        today: LocalDate = DateContext.getToday()
    ) -> TodayStatus {
        let habits = habitList.getFiltered(HabitMatcher(isArchivedAllowed: false)).allHabits()
        var completed = 0
        var scoreSum = 0.0
        for h in habits {
            if h.isCompletedOn(today) { completed += 1 }
            scoreSum += h.scores[today].value
        }
        return TodayStatus(totalCount: habits.count, completedCount: completed, scoreSum: scoreSum)
    }

    /// Returns sorted checkmark values for recent days for a habit widget.
    public static func recentCheckmarks(
        habit: Habit,
        count: Int = 7,
        skipEnabled: Bool = false,
        questionMarksEnabled: Bool = false,
        today: LocalDate = DateContext.getToday()
    ) -> [Int] {
        (0..<count).map { offset in
            let entry = habit.computedEntries.get(today.minus(offset))
            // If SKIP is disabled, treat SKIP as NO for widget display
            if entry.value == Entry.skip && !skipEnabled {
                return Entry.no
            }
            if entry.value == Entry.unknown && !questionMarksEnabled {
                return Entry.no
            }
            return entry.value
        }
    }
}
