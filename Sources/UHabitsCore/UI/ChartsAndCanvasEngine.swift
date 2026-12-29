// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of `org.isoron.platform.gui.DataView` and `ScrollableChart` panning/zooming state.
public struct ScrollableChartController: Equatable, Sendable {
    public let dataCount: Int
    public let visibleColumns: Int
    public var dataOffset: Int
    public var minScale: Double
    public var maxScale: Double
    public private(set) var scale: Double = 1.0
    public var velocity: Double = 0.0
    public var isScrolling: Bool = false

    public init(dataCount: Int, visibleColumns: Int, initialOffset: Int = 0) {
        self.dataCount = dataCount
        self.visibleColumns = max(1, visibleColumns)
        self.minScale = 0.5
        self.maxScale = 4.0
        let maxOff = max(0, dataCount - max(1, visibleColumns))
        self.dataOffset = min(maxOff, max(0, initialOffset))
    }

    public var maxOffset: Int {
        max(0, dataCount - Int((Double(visibleColumns) / max(0.1, minScale)).rounded()))
    }

    public var dataColumnWidth: Double {
        24.0 * scale
    }

    public var canScrollLeft: Bool {
        dataOffset < maxOffset
    }

    public var canScrollRight: Bool {
        dataOffset > 0
    }

    public mutating func scroll(deltaColumns: Int) {
        if deltaColumns > 0 {
            scrollLeft(by: deltaColumns)
        } else if deltaColumns < 0 {
            scrollRight(by: -deltaColumns)
        }
    }

    public mutating func scrollLeft(by delta: Int) {
        dataOffset = min(maxOffset, dataOffset + max(0, delta))
    }

    public mutating func scrollRight(by delta: Int) {
        dataOffset = max(0, dataOffset - max(0, delta))
    }

    public mutating func setScale(_ newScale: Double) {
        let clamped = min(maxScale, max(minScale, newScale))
        scale = clamped
        dataOffset = min(maxOffset, max(0, dataOffset))
    }

    public mutating func beginScroll() {
        isScrolling = true
        velocity = 0.0
    }

    public mutating func drag(horizontalDeltaPoints: Double) {
        let colWidth = max(1.0, dataColumnWidth)
        let deltaCols = Int((horizontalDeltaPoints / colWidth).rounded())
        if deltaCols != 0 {
            scroll(deltaColumns: deltaCols)
            velocity = Double(deltaCols)
        }
    }

    public mutating func endScroll() {
        isScrolling = false
    }

    /// Advances inertial fling by one tick using exponential decay.
    public mutating func stepFling(dt: Double = 0.05) {
        guard abs(velocity) >= 0.15 else {
            velocity = 0.0
            return
        }
        let delta = Int(velocity.rounded())
        if delta != 0 {
            scroll(deltaColumns: delta)
        }
        velocity *= exp(-6.0 * dt)
    }

    /// Returns visible range in oldest-first coordinate space.
    public var visibleRange: Range<Int> {
        if dataCount == 0 { return 0..<0 }
        let end = min(dataCount, dataOffset + visibleColumns)
        let start = max(0, end - visibleColumns)
        return start..<end
    }

    /// Converts a touch X coordinate to the corresponding dataset index (oldest-first).
    public func dataIndex(atCanvasX x: Double, canvasWidth: Double, paddingLeft: Double = 0.0) -> Int? {
        guard dataCount > 0, canvasWidth > paddingLeft else { return nil }
        let safeW = canvasWidth - paddingLeft
        let step = safeW / Double(visibleColumns)
        guard step > 0 else { return nil }
        let visibleColFromLeft = Int(floor((x - paddingLeft) / step))
        guard visibleColFromLeft >= 0 && visibleColFromLeft < visibleColumns else { return nil }
        let visibleColFromRight = visibleColumns - 1 - visibleColFromLeft
        let dataCol = visibleColFromRight + dataOffset
        if dataCol < 0 || dataCol >= dataCount { return nil }
        return dataCol
    }
}

/// Port of `org.isoron.uhabits.android.activities.common.views.TargetChart` layout algorithm.
/// Computes target lines and actual performance bars across Day / Week / Month / Quarter / Year.
public struct TargetChartLayout: Equatable, Sendable {
    public enum Timeframe: Int, CaseIterable, Sendable {
        case day = 0
        case week = 1
        case month = 2
        case quarter = 3
        case year = 4

        public var title: String {
            switch self {
            case .day: return "Day"
            case .week: return "Week"
            case .month: return "Month"
            case .quarter: return "Quarter"
            case .year: return "Year"
            }
        }
    }

    public struct Segment: Equatable, Sendable {
        public let timeframe: Timeframe
        public let actualValue: Double
        public let targetValue: Double
        public let skippedDays: Int
        public let intervalDays: Int

        public var completionRatio: Double {
            if targetValue <= 0 { return actualValue > 0 ? 1.0 : 0.0 }
            return min(1.0, max(0.0, actualValue / targetValue))
        }

        public var isMet: Bool {
            if targetValue <= 0 { return actualValue >= 0 }
            return actualValue >= targetValue
        }
    }

    public let segments: [Segment]
    public let maxTarget: Double

    public static func build(
        habit: Habit,
        firstWeekday: Int,
        today: LocalDate = DateContext.getToday()
    ) -> TargetChartLayout {
        let targetState = TargetCardState.buildState(habit: habit, firstWeekday: firstWeekday, today: today)
        let timeframes = Timeframe.allCases
        var segments: [Segment] = []
        for (idx, tf) in timeframes.enumerated() {
            let actual = idx < targetState.values.count ? targetState.values[idx] : 0.0
            let target = idx < targetState.targets.count ? targetState.targets[idx] : 0.0
            let days = idx < targetState.intervals.count ? targetState.intervals[idx] : 1
            let oldest = habit.computedEntries.getKnown().last?.date ?? today
            let intervalEntries = habit.computedEntries.getByInterval(from: oldest, to: today)
            let field = TargetChartLayout.truncateField(for: tf)
            let skipped = intervalEntries.countSkippedDays(truncateField: field, firstWeekday: firstWeekday).first?.value ?? 0
            segments.append(Segment(
                timeframe: tf,
                actualValue: actual,
                targetValue: target,
                skippedDays: skipped,
                intervalDays: days
            ))
        }
        let maxT = max(1.0, segments.map { max($0.actualValue, $0.targetValue) }.max() ?? 1.0)
        return TargetChartLayout(segments: segments, maxTarget: maxT)
    }

    public static func truncateField(for timeframe: Timeframe) -> TruncateField {
        switch timeframe {
        case .day: return .day
        case .week: return .weekNumber
        case .month: return .month
        case .quarter: return .quarter
        case .year: return .year
        }
    }
}

/// Port of `org.isoron.uhabits.android.activities.common.views.ScrollableChart` hit testing
/// and `RingView` rendering metrics.
public struct RingViewModel: Equatable, Sendable {
    public let width: Double
    public let height: Double
    public let strokeWidth: Double
    public let percentage: Double
    public let paletteIndex: Int

    public init(width: Double, height: Double, strokeWidth: Double, percentage: Double, paletteIndex: Int) {
        self.width = width
        self.height = height
        self.strokeWidth = strokeWidth
        self.percentage = min(1.0, max(0.0, percentage))
        self.paletteIndex = paletteIndex
    }

    public var centerX: Double { width / 2.0 }
    public var centerY: Double { height / 2.0 }

    public var outerRadius: Double {
        max(1.0, min(width, height) / 2.0 - 1.0)
    }

    public var innerRadius: Double {
        max(0.0, outerRadius - strokeWidth)
    }

    public var midRadius: Double {
        (outerRadius + innerRadius) / 2.0
    }

    /// Returns the four outer bounding points of the progress arc for canvas strokes.
    public func arcEndpoint(angleDegreesFromTop: Double) -> (x: Double, y: Double) {
        let rad = (angleDegreesFromTop - 90.0) * Double.pi / 180.0
        return (
            centerX + midRadius * cos(rad),
            centerY + midRadius * sin(rad)
        )
    }

    /// Generates a closed annular sector path (donut slice) between `startDeg` and `endDeg` from top (-90°).
    public func annularSectorPoints(startFraction: Double, endFraction: Double, steps: Int = 32) -> [(x: Double, y: Double)] {
        let s = min(1.0, max(0.0, startFraction))
        let e = min(1.0, max(0.0, endFraction))
        guard e > s && steps >= 2 else { return [] }
        var pts: [(Double, Double)] = []
        // Outer arc clockwise
        for i in 0...steps {
            let t = s + (e - s) * Double(i) / Double(steps)
            let angle = -Double.pi / 2.0 + t * 2.0 * Double.pi
            pts.append((centerX + outerRadius * cos(angle), centerY + outerRadius * sin(angle)))
        }
        // Inner arc counter-clockwise
        for i in stride(from: steps, through: 0, by: -1) {
            let t = s + (e - s) * Double(i) / Double(steps)
            let angle = -Double.pi / 2.0 + t * 2.0 * Double.pi
            pts.append((centerX + innerRadius * cos(angle), centerY + innerRadius * sin(angle)))
        }
        return pts
    }
}

/// Port of `CheckmarkPanel.kt` / `NumberPanel.kt` column layout & hit-testing.
public struct CheckmarkPanelModel: Equatable, Sendable {
    public let width: Double
    public let buttonWidth: Double
    public let buttonHeight: Double
    public let nColumns: Int
    public let checkmarkOffset: Int

    public init(width: Double, buttonWidth: Double, buttonHeight: Double, nColumns: Int, reversed: Bool) {
        self.width = width
        self.buttonWidth = max(24.0, buttonWidth)
        self.buttonHeight = max(24.0, buttonHeight)
        self.nColumns = max(1, nColumns)
        self.checkmarkOffset = reversed ? self.nColumns - 1 : 0
    }

    public func buttonX(column: Int) -> Double {
        Double(column) * buttonWidth
    }

    /// Maps touch X coordinate to column index `0..<nColumns`, or nil if out of bounds.
    public func column(atX x: Double) -> Int? {
        guard buttonWidth > 0, x >= 0, x < Double(nColumns) * buttonWidth else { return nil }
        return Int(x / buttonWidth)
    }

    /// Maps column index to day offset from today (column 0 = today by default, or oldest when reversed).
    public func dayOffset(forColumn column: Int) -> Int {
        if checkmarkOffset == 0 {
            return column
        }
        return (nColumns - 1) - column
    }
}

/// Port of `NumberPanel.kt` formatting for numerical habit cells.
public struct NumericalCellFormatter: Sendable {
    public static func displayText(rawValue: Int, unit: String, compact: Bool = true) -> String {
        if rawValue == Entry.skip { return "—" }
        if rawValue == Entry.unknown { return "?" }
        if rawValue <= 0 { return "" }
        let val = Double(rawValue) / 1000.0
        if compact {
            return QuantityFormatter.toShortString(val)
        }
        return QuantityFormatter.format(rawValue: rawValue, unit: unit)
    }

    public static func accessibilityLabel(date: LocalDate, rawValue: Int, unit: String, isNumerical: Bool) -> String {
        HabitAccessibility.checkmarkDescription(date: date, value: rawValue, isNumerical: isNumerical, unit: unit)
    }
}

/// Port of `org.isoron.uhabits.android.activities.common.views.FrequencyChart` data extraction
/// and matrix lookup helpers.
public struct FrequencyMatrixModel: Equatable, Sendable {
    public let monthsSorted: [LocalDate]
    public let cells: [[Int]] // [monthIndex][weekdayIndex]
    public let maxValue: Int
    public let firstWeekday: DayOfWeek

    public init(frequency: [LocalDate: [Int]], firstWeekday: DayOfWeek) {
        let months = frequency.keys.sorted()
        self.monthsSorted = months
        self.firstWeekday = firstWeekday
        var matrix: [[Int]] = []
        var maxV = 0
        for m in months {
            let row = frequency[m] ?? Array(repeating: 0, count: 7)
            matrix.append(row)
            for v in row where v > maxV { maxV = v }
        }
        self.cells = matrix
        self.maxValue = max(1, maxV)
    }

    public var monthCount: Int { monthsSorted.count }

    public func value(monthIndex: Int, weekdayRow: Int) -> Int {
        guard monthIndex >= 0 && monthIndex < cells.count else { return 0 }
        let weekdayOrder = DateContext.weekdaySequence(firstWeekday: firstWeekday)
        guard weekdayRow >= 0 && weekdayRow < weekdayOrder.count else { return 0 }
        let weekdayIdx = (weekdayOrder[weekdayRow].daysSinceSunday + 1) % 7
        let row = cells[monthIndex]
        guard weekdayIdx >= 0 && weekdayIdx < row.count else { return 0 }
        return row[weekdayIdx]
    }

    public func normalizedRadius(monthIndex: Int, weekdayRow: Int, maxRadius: Double) -> Double {
        let v = value(monthIndex: monthIndex, weekdayRow: weekdayRow)
        guard v > 0 else { return 0.0 }
        let ratio = Double(v) / Double(maxValue)
        return max(1.5, maxRadius * sqrt(ratio))
    }

    public func monthTotal(monthIndex: Int) -> Int {
        guard monthIndex >= 0 && monthIndex < cells.count else { return 0 }
        return cells[monthIndex].reduce(0, +)
    }

    public func weekdayTotal(weekdayRow: Int) -> Int {
        var sum = 0
        for m in 0..<monthCount {
            sum += value(monthIndex: m, weekdayRow: weekdayRow)
        }
        return sum
    }
}

/// Port of `org.isoron.uhabits.core.ui.views.HabitListHeader` & `Header.kt`.
public struct ListHeaderColumnModel: Equatable, Sendable {
    public let date: LocalDate
    public let dayText: String
    public let weekdayText: String
    public let monthText: String
    public let showMonthHeader: Bool
    public let showYearHeader: Bool
    public let isToday: Bool

    public static func columns(
        today: LocalDate,
        count: Int,
        reversed: Bool
    ) -> [ListHeaderColumnModel] {
        let fmt = LocalDateFormatter()
        var result: [ListHeaderColumnModel] = []
        var previousMonth = -1
        var previousYear = -1
        for i in 0..<max(1, count) {
            let date = today.minus(i)
            let monthText = fmt.shortMonthName(date)
            let showMonth = date.month != previousMonth
            let showYear = date.year != previousYear
            result.append(ListHeaderColumnModel(
                date: date,
                dayText: "\(date.day)",
                weekdayText: date.dayOfWeek.narrowName,
                monthText: monthText,
                showMonthHeader: showMonth,
                showYearHeader: showYear,
                isToday: i == 0
            ))
            previousMonth = date.month
            previousYear = date.year
        }
        return reversed ? result.reversed() : result
    }
}
