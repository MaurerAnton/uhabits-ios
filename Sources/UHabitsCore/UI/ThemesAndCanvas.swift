// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// RGBA color value mirroring `org.isoron.platform.gui.Color`.
public struct RGBA: Hashable, Codable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = min(1.0, max(0.0, r))
        self.g = min(1.0, max(0.0, g))
        self.b = min(1.0, max(0.0, b))
        self.a = min(1.0, max(0.0, a))
    }

    public init(argbHex: UInt32, alpha: Double = 1.0) {
        let r = Double((argbHex >> 16) & 0xFF) / 255.0
        let g = Double((argbHex >> 8) & 0xFF) / 255.0
        let b = Double(argbHex & 0xFF) / 255.0
        self.init(r: r, g: g, b: b, a: alpha)
    }

    public init(rgbHex: UInt32, alpha: Double = 1.0) {
        self.init(argbHex: rgbHex, alpha: alpha)
    }

    public static let transparent = RGBA(r: 0, g: 0, b: 0, a: 0)
    public static let black = RGBA(r: 0, g: 0, b: 0, a: 1)
    public static let white = RGBA(r: 1, g: 1, b: 1, a: 1)

    public func withAlpha(_ alpha: Double) -> RGBA {
        RGBA(r: r, g: g, b: b, a: alpha)
    }

    /// Linear blend towards `other` by fraction `t` in `[0, 1]`, matching `Color.blendWith`.
    public func blendWith(_ other: RGBA, _ t: Double) -> RGBA {
        let ratio = min(1.0, max(0.0, t))
        let inv = 1.0 - ratio
        return RGBA(
            r: r * inv + other.r * ratio,
            g: g * inv + other.g * ratio,
            b: b * inv + other.b * ratio,
            a: a * inv + other.a * ratio
        )
    }

    /// Perceptual luminance in `[0, 1]` for contrast calculations.
    public var relativeLuminance: Double {
        func lin(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// WCAG contrast ratio between two colors in `[1.0, 21.0]`.
    public func contrastWith(_ other: RGBA) -> Double {
        let l1 = relativeLuminance
        let l2 = other.relativeLuminance
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    public func toHexString() -> String {
        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public static func fromHexString(_ hex: String) -> RGBA? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else {
            return nil
        }
        return RGBA(argbHex: val)
    }
}

/// Port of `org.isoron.uhabits.core.ui.views.Theme` hierarchy.
public struct ThemePalette: Equatable, Sendable {
    public let name: String
    public let appBackgroundColor: RGBA
    public let cardBackgroundColor: RGBA
    public let headerBackgroundColor: RGBA
    public let headerBorderColor: RGBA
    public let headerTextColor: RGBA
    public let highContrastTextColor: RGBA
    public let itemBackgroundColor: RGBA
    public let lowContrastTextColor: RGBA
    public let mediumContrastTextColor: RGBA
    public let statusBarBackgroundColor: RGBA
    public let toolbarBackgroundColor: RGBA
    public let toolbarColor: RGBA
    public let paletteColors: [RGBA]

    public static let checkmarkButtonSize: Double = 48.0
    public static let smallTextSize: Double = 10.0
    public static let regularTextSize: Double = 17.0

    public func color(_ paletteColor: PaletteColor) -> RGBA {
        color(paletteColor.paletteIndex)
    }

    public func color(_ paletteIndex: Int) -> RGBA {
        guard paletteIndex >= 0 && paletteIndex < paletteColors.count else {
            return .black
        }
        return paletteColors[paletteIndex]
    }

    public static let lightPaletteHex: [UInt32] = [
        0xD32F2F, 0xE64A19, 0xF57C00, 0xFF8F00, 0xF9A825,
        0xAFB42B, 0x7CB342, 0x388E3C, 0x00897B, 0x00ACC1,
        0x039BE5, 0x1976D2, 0x303F9F, 0x5E35B1, 0x8E24AA,
        0xD81B60, 0x5D4037, 0x424242, 0x757575, 0x9E9E9E
    ]

    public static let darkPaletteHex: [UInt32] = [
        0xEF9A9A, 0xFFAB91, 0xFFCC80, 0xFFECB3, 0xFFF59D,
        0xE6EE9C, 0xC5E1A5, 0x69F0AE, 0x80CBC4, 0x80DEEA,
        0x81D4FA, 0x64B5F6, 0x9FA8DA, 0xB39DDB, 0xCE93D8,
        0xF48FB1, 0xBCAAA4, 0xF5F5F5, 0xE0E0E0, 0x9E9E9E
    ]

    public static let widgetPaletteHex: [UInt32] = [
        0xD32F2F, 0xE64A19, 0xF57C00, 0xFF8F00, 0xF9A825,
        0xAFB42B, 0x7CB342, 0x388E3C, 0x00897B, 0x00ACC1,
        0x039BE5, 0x1976D2, 0x6275F0, 0x5E35B1, 0x8E24AA,
        0xD81B60, 0x5D4037, 0x757575, 0x757575, 0x9E9E9E
    ]

    public static let light = ThemePalette(
        name: "Light",
        appBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        cardBackgroundColor: RGBA(argbHex: 0xFAFAFA),
        headerBackgroundColor: RGBA(argbHex: 0xEEEEEE),
        headerBorderColor: RGBA(argbHex: 0xCCCCCC),
        headerTextColor: RGBA(argbHex: 0x9E9E9E),
        highContrastTextColor: RGBA(argbHex: 0x202020),
        itemBackgroundColor: RGBA(argbHex: 0xFFFFFF),
        lowContrastTextColor: RGBA(argbHex: 0xE0E0E0),
        mediumContrastTextColor: RGBA(argbHex: 0x9E9E9E),
        statusBarBackgroundColor: RGBA(argbHex: 0x333333),
        toolbarBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        toolbarColor: RGBA(argbHex: 0xFFFFFF),
        paletteColors: lightPaletteHex.map { RGBA(argbHex: $0) }
    )

    public static let dark = ThemePalette(
        name: "Dark",
        appBackgroundColor: RGBA(argbHex: 0x212121),
        cardBackgroundColor: RGBA(argbHex: 0x303030),
        headerBackgroundColor: RGBA(argbHex: 0x212121),
        headerBorderColor: RGBA(argbHex: 0xCCCCCC),
        headerTextColor: RGBA(argbHex: 0x9E9E9E),
        highContrastTextColor: RGBA(argbHex: 0xF5F5F5),
        itemBackgroundColor: RGBA(argbHex: 0xFFFFFF),
        lowContrastTextColor: RGBA(argbHex: 0x424242),
        mediumContrastTextColor: RGBA(argbHex: 0x9E9E9E),
        statusBarBackgroundColor: RGBA(argbHex: 0x333333),
        toolbarBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        toolbarColor: RGBA(argbHex: 0xFFFFFF),
        paletteColors: darkPaletteHex.map { RGBA(argbHex: $0) }
    )

    public static let pureBlack = ThemePalette(
        name: "PureBlack",
        appBackgroundColor: RGBA(argbHex: 0x000000),
        cardBackgroundColor: RGBA(argbHex: 0x000000),
        headerBackgroundColor: RGBA(argbHex: 0x212121),
        headerBorderColor: RGBA(argbHex: 0xCCCCCC),
        headerTextColor: RGBA(argbHex: 0x9E9E9E),
        highContrastTextColor: RGBA(argbHex: 0xF5F5F5),
        itemBackgroundColor: RGBA(argbHex: 0xFFFFFF),
        lowContrastTextColor: RGBA(argbHex: 0x212121),
        mediumContrastTextColor: RGBA(argbHex: 0x9E9E9E),
        statusBarBackgroundColor: RGBA(argbHex: 0x333333),
        toolbarBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        toolbarColor: RGBA(argbHex: 0xFFFFFF),
        paletteColors: darkPaletteHex.map { RGBA(argbHex: $0) }
    )

    public static let widget = ThemePalette(
        name: "Widget",
        appBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        cardBackgroundColor: .transparent,
        headerBackgroundColor: RGBA(argbHex: 0xEEEEEE),
        headerBorderColor: RGBA(argbHex: 0xCCCCCC),
        headerTextColor: RGBA(argbHex: 0x9E9E9E),
        highContrastTextColor: .white,
        itemBackgroundColor: RGBA(argbHex: 0xFFFFFF),
        lowContrastTextColor: RGBA(r: 1, g: 1, b: 1, a: 0.10),
        mediumContrastTextColor: RGBA(r: 1, g: 1, b: 1, a: 0.50),
        statusBarBackgroundColor: RGBA(argbHex: 0x333333),
        toolbarBackgroundColor: RGBA(argbHex: 0xF4F4F4),
        toolbarColor: RGBA(argbHex: 0xFFFFFF),
        paletteColors: widgetPaletteHex.map { RGBA(argbHex: $0) }
    )

    public static func forAppTheme(_ theme: AppTheme, isSystemDark: Bool, pureBlack: Bool = false) -> ThemePalette {
        if pureBlack { return .pureBlack }
        switch theme {
        case .automatic: return isSystemDark ? .dark : .light
        case .light: return .light
        case .dark: return .dark
        case .pureBlack: return .pureBlack
        }
    }
}

/// Port of `org.isoron.uhabits.core.ui.ThemeSwitcher`.
public enum ThemeSwitcher {
    public static let light = 1
    public static let dark = 2
    public static let automatic = 0
    public static let pureBlack = 3

    public static func resolveThemeInt(preference: Int, isSystemDark: Bool) -> Int {
        if preference == automatic {
            return isSystemDark ? dark : light
        }
        return preference
    }

    public static func palette(preference: Int, isSystemDark: Bool, pureBlackEnabled: Bool) -> ThemePalette {
        if pureBlackEnabled {
            return .pureBlack
        }
        let resolved = resolveThemeInt(preference: preference, isSystemDark: isSystemDark)
        switch resolved {
        case light: return .light
        case dark: return .dark
        case pureBlack: return .pureBlack
        default: return isSystemDark ? .dark : .light
        }
    }
}

/// Port of `org.isoron.uhabits.core.ui.views.Ring` geometry.
public struct RingGeometry: Sendable {
    public let centerX: Double
    public let centerY: Double
    public let radius: Double
    public let innerRadius: Double
    public let strokeWidth: Double
    public let percentage: Double

    public init(width: Double, height: Double, strokeWidth: Double, percentage: Double) {
        self.centerX = width / 2.0
        self.centerY = height / 2.0
        let minDim = min(width, height)
        let outer = max(1.0, minDim / 2.0 - 1.0)
        self.strokeWidth = min(strokeWidth, outer)
        self.radius = outer - self.strokeWidth / 2.0
        self.innerRadius = max(0.0, self.radius - self.strokeWidth / 2.0)
        self.percentage = min(1.0, max(0.0, percentage))
    }

    public var sweepAngleRadians: Double {
        percentage * 2.0 * Double.pi
    }

    /// Returns point on ring at clockwise angle from top (-pi/2).
    public func pointOnRing(progress: Double) -> (x: Double, y: Double) {
        let clamped = min(1.0, max(0.0, progress))
        let angle = -Double.pi / 2.0 + clamped * 2.0 * Double.pi
        return (
            centerX + radius * cos(angle),
            centerY + radius * sin(angle)
        )
    }
}

/// Port of `org.isoron.uhabits.core.ui.views.CheckmarkButton` geometry & color mapping.
public struct CheckmarkButtonStyle: Equatable, Sendable {
    public enum State: String, Sendable {
        case yesManual
        case yesAuto
        case no
        case skip
        case unknown
        case numericalValue
    }

    public let state: State
    public let color: RGBA
    public let shouldShowFullCheckmark: Bool
    public let shouldShowSmallCheckmark: Bool
    public let shouldShowShade: Bool
    public let shouldShowQuestionMark: Bool
    public let shouldShowSkipMinus: Bool

    public static func build(value: Int, isNumerical: Bool, paletteColor: RGBA, theme: ThemePalette) -> CheckmarkButtonStyle {
        if isNumerical {
            if value == Entry.skip {
                return CheckmarkButtonStyle(
                    state: .skip,
                    color: paletteColor.withAlpha(0.25),
                    shouldShowFullCheckmark: false,
                    shouldShowSmallCheckmark: false,
                    shouldShowShade: false,
                    shouldShowQuestionMark: false,
                    shouldShowSkipMinus: true
                )
            } else if value == Entry.unknown || value < 0 {
                return CheckmarkButtonStyle(
                    state: .unknown,
                    color: paletteColor.withAlpha(0.12),
                    shouldShowFullCheckmark: false,
                    shouldShowSmallCheckmark: false,
                    shouldShowShade: false,
                    shouldShowQuestionMark: true,
                    shouldShowSkipMinus: false
                )
            } else if value == Entry.no {
                return CheckmarkButtonStyle(
                    state: .no,
                    color: RGBA(argbHex: 0x616161),
                    shouldShowFullCheckmark: false,
                    shouldShowSmallCheckmark: false,
                    shouldShowShade: false,
                    shouldShowQuestionMark: false,
                    shouldShowSkipMinus: false
                )
            } else if value > 0 {
                return CheckmarkButtonStyle(
                    state: .numericalValue,
                    color: paletteColor,
                    shouldShowFullCheckmark: true,
                    shouldShowSmallCheckmark: false,
                    shouldShowShade: false,
                    shouldShowQuestionMark: false,
                    shouldShowSkipMinus: false
                )
            } else {
                return CheckmarkButtonStyle(
                    state: .no,
                    color: theme.lowContrastTextColor,
                    shouldShowFullCheckmark: false,
                    shouldShowSmallCheckmark: false,
                    shouldShowShade: false,
                    shouldShowQuestionMark: false,
                    shouldShowSkipMinus: false
                )
            }
        }

        switch value {
        case Entry.yesManual:
            return CheckmarkButtonStyle(
                state: .yesManual,
                color: paletteColor,
                shouldShowFullCheckmark: true,
                shouldShowSmallCheckmark: false,
                shouldShowShade: false,
                shouldShowQuestionMark: false,
                shouldShowSkipMinus: false
            )
        case Entry.yesAuto:
            return CheckmarkButtonStyle(
                state: .yesAuto,
                color: paletteColor.withAlpha(0.30),
                shouldShowFullCheckmark: false,
                shouldShowSmallCheckmark: true,
                shouldShowShade: false,
                shouldShowQuestionMark: false,
                shouldShowSkipMinus: false
            )
        case Entry.skip:
            return CheckmarkButtonStyle(
                state: .skip,
                color: paletteColor.withAlpha(0.25),
                shouldShowFullCheckmark: false,
                shouldShowSmallCheckmark: false,
                shouldShowShade: false,
                shouldShowQuestionMark: false,
                shouldShowSkipMinus: true
            )
        case Entry.unknown:
            return CheckmarkButtonStyle(
                state: .unknown,
                color: paletteColor.withAlpha(0.12),
                shouldShowFullCheckmark: false,
                shouldShowSmallCheckmark: false,
                shouldShowShade: false,
                shouldShowQuestionMark: true,
                shouldShowSkipMinus: false
            )
        default:
            return CheckmarkButtonStyle(
                state: .no,
                color: theme.lowContrastTextColor,
                shouldShowFullCheckmark: false,
                shouldShowSmallCheckmark: false,
                shouldShowShade: true,
                shouldShowQuestionMark: false,
                shouldShowSkipMinus: false
            )
        }
    }
}

/// Port of `org.isoron.uhabits.core.ui.views.HabitListHeader` column labels.
public struct HabitListHeaderLayout: Sendable {
    public struct ColumnHeader: Equatable, Sendable {
        public let date: LocalDate
        public let dayOfMonth: String
        public let weekdayShort: String
        public let monthShort: String
        public let showsMonthLabel: Bool
        public let showsYearLabel: Bool
    }

    public let columns: [ColumnHeader]
    public let checkmarkOffset: Int
    public let nColumns: Int

    public static func build(
        today: LocalDate,
        nColumns: Int,
        isCheckmarkSequenceReversed: Bool,
        firstWeekday: DayOfWeek
    ) -> HabitListHeaderLayout {
        let count = max(1, nColumns)
        let offset = isCheckmarkSequenceReversed ? count - 1 : 0
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var cols: [ColumnHeader] = []
        var prevMonth = -1
        var prevYear = -1
        for i in 0..<count {
            let date = today.minus(i)
            let showsMonth = date.month != prevMonth
            let showsYear = date.year != prevYear
            cols.append(ColumnHeader(
                date: date,
                dayOfMonth: String(date.day),
                weekdayShort: date.dayOfWeek.narrowName,
                monthShort: monthNames[date.month - 1],
                showsMonthLabel: showsMonth,
                showsYearLabel: showsYear
            ))
            prevMonth = date.month
            prevYear = date.year
        }
        _ = firstWeekday
        return HabitListHeaderLayout(columns: cols, checkmarkOffset: offset, nColumns: count)
    }
}

/// Bar chart rendering geometry matching `org.isoron.uhabits.core.ui.views.BarChart`.
public struct BarChartLayout: Sendable {
    public struct BarRect: Equatable, Sendable {
        public let seriesIndex: Int
        public let columnIndex: Int
        public let dataColumn: Int
        public let value: Double
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double
    }

    public let width: Double
    public let height: Double
    public let paddingTop: Double
    public let footerHeight: Double
    public let barGroupMargin: Double
    public let barMargin: Double
    public let barWidth: Double
    public let nGridlines: Int
    public let nColumns: Int
    public let barGroupWidth: Double
    public let marginLeft: Double
    public let maxBarHeight: Double
    public let maxValue: Double
    public let bars: [BarRect]
    public let verticalGridPositions: [(col: Int, x: Double, yStart: Double, yEnd: Double)]
    public let horizontalGridLines: [(index: Int, y: Double)]

    public static func build(
        width: Double,
        height: Double,
        series: [[Double]],
        axisCount: Int,
        dataOffset: Int = 0,
        paddingTop: Double = 20.0,
        footerHeight: Double = 40.0,
        barGroupMargin: Double = 4.0,
        barMargin: Double = 3.0,
        barWidth: Double = 12.0,
        nGridlines: Int = 6
    ) -> BarChartLayout {
        let nSeries = max(1, series.count)
        let groupWidth = 2.0 * barGroupMargin + Double(nSeries) * (barWidth + 2.0 * barMargin)
        let safeWidth = max(0.0, width)
        let nColumns = Int(floor(safeWidth / groupWidth))
        let marginLeft = (safeWidth - Double(nColumns) * groupWidth) / 2.0
        let maxBarHeight = max(1.0, height - footerHeight - paddingTop)
        let rawMax = series.flatMap { $0 }.max() ?? 1.0
        let maxValue = max(rawMax, 1.0)

        func groupOffset(_ c: Int) -> Double {
            marginLeft + Double(c) * groupWidth
        }
        func barOffset(_ c: Int, _ s: Int) -> Double {
            groupOffset(c) + barGroupMargin + Double(s) * (barWidth + 2.0 * barMargin) + barMargin
        }

        var bars: [BarRect] = []
        for s in 0..<series.count {
            for c in 0..<nColumns {
                let dataColumn = nColumns - c - 1 + dataOffset
                let val: Double
                if dataColumn < 0 || dataColumn >= series[s].count || dataColumn >= axisCount {
                    val = 0.0
                } else {
                    val = series[s][dataColumn]
                }
                if val <= 0 { continue }
                let perc = val / maxValue
                let barHeight = (maxBarHeight * perc).rounded()
                let x = barOffset(c, s)
                let y = height - footerHeight - barHeight
                bars.append(BarRect(
                    seriesIndex: s,
                    columnIndex: c,
                    dataColumn: dataColumn,
                    value: val,
                    x: x,
                    y: y,
                    width: barWidth,
                    height: barHeight
                ))
            }
        }

        var vGrid: [(Int, Double, Double, Double)] = []
        if series.count > 1 {
            for c in 0..<max(0, nColumns - 1) {
                let x = groupOffset(c)
                vGrid.append((c, x, paddingTop, paddingTop + maxBarHeight))
            }
        }

        var hGrid: [(Int, Double)] = []
        for k in 1..<nGridlines {
            let pct = 1.0 - (Double(k) / Double(nGridlines - 1))
            let y = paddingTop + maxBarHeight * pct
            hGrid.append((k, y))
        }

        return BarChartLayout(
            width: width,
            height: height,
            paddingTop: paddingTop,
            footerHeight: footerHeight,
            barGroupMargin: barGroupMargin,
            barMargin: barMargin,
            barWidth: barWidth,
            nGridlines: nGridlines,
            nColumns: nColumns,
            barGroupWidth: groupWidth,
            marginLeft: marginLeft,
            maxBarHeight: maxBarHeight,
            maxValue: maxValue,
            bars: bars,
            verticalGridPositions: vGrid,
            horizontalGridLines: hGrid
        )
    }
}

/// Score line chart bucket layout matching Loop's `ScoreChart`.
public struct ScoreChartLayout: Sendable {
    public struct Point: Equatable, Sendable {
        public let date: LocalDate
        public let score: Double
        public let x: Double
        public let y: Double
        public let relativeWidth: Double
    }

    public let points: [Point]
    public let minScore: Double
    public let maxScore: Double

    public static func build(
        scoresNewestFirst: [Score],
        width: Double,
        height: Double,
        paddingLeft: Double = 24.0,
        paddingRight: Double = 12.0,
        paddingTop: Double = 12.0,
        paddingBottom: Double = 20.0,
        maxPoints: Int = 120
    ) -> ScoreChartLayout {
        let chronological = Array(scoresNewestFirst.prefix(maxPoints)).reversed()
        guard !chronological.isEmpty else {
            return ScoreChartLayout(points: [], minScore: 0.0, maxScore: 1.0)
        }
        let safeW = max(1.0, width - paddingLeft - paddingRight)
        let safeH = max(1.0, height - paddingTop - paddingBottom)
        let count = chronological.count
        let step = count > 1 ? safeW / Double(count - 1) : 0.0
        let vals = chronological.map { $0.value }
        let lo = min(0.0, vals.min() ?? 0.0)
        let hi = max(1.0, vals.max() ?? 1.0)
        let span = max(0.0001, hi - lo)

        var pts: [Point] = []
        for (i, score) in chronological.enumerated() {
            let x = paddingLeft + Double(i) * step
            let norm = (score.value - lo) / span
            let y = paddingTop + safeH * (1.0 - norm)
            pts.append(Point(
                date: score.date,
                score: score.value,
                x: x,
                y: y,
                relativeWidth: count > 1 ? 1.0 / Double(count) : 1.0
            ))
        }
        return ScoreChartLayout(points: pts, minScore: lo, maxScore: hi)
    }
}

/// Frequency bubble chart geometry matching `FrequencyChart`.
public struct FrequencyBubbleLayout: Sendable {
    public struct Bubble: Equatable, Sendable {
        public let monthStart: LocalDate
        public let weekdayRow: Int
        public let value: Int
        public let radius: Double
    }

    public let bubbles: [Bubble]
    public let maxValue: Int

    public static func build(
        frequency: [LocalDate: [Int]],
        maxRadius: Double = 16.0
    ) -> FrequencyBubbleLayout {
        let maxVal = max(1, frequency.values.flatMap { $0 }.max() ?? 1)
        var bubbles: [Bubble] = []
        let monthsSorted = frequency.keys.sorted()
        for month in monthsSorted {
            let counts = frequency[month] ?? []
            for weekday in 0..<min(7, counts.count) {
                let v = counts[weekday]
                if v <= 0 { continue }
                let ratio = Double(v) / Double(maxVal)
                let r = max(1.5, maxRadius * sqrt(ratio))
                bubbles.append(Bubble(monthStart: month, weekdayRow: weekday, value: v, radius: r))
            }
        }
        return FrequencyBubbleLayout(bubbles: bubbles, maxValue: maxVal)
    }
}

/// Streak horizontal bar chart geometry matching `StreakChart`.
public struct StreakChartLayout: Sendable {
    public struct Bar: Equatable, Sendable {
        public let streak: Streak
        public let normalizedLength: Double
    }

    public let bars: [Bar]
    public let maxLength: Int

    public static func build(streaks: [Streak]) -> StreakChartLayout {
        guard !streaks.isEmpty else {
            return StreakChartLayout(bars: [], maxLength: 0)
        }
        let maxLen = max(1, streaks.map { $0.length }.max() ?? 1)
        let bars = streaks.map { streak in
            Bar(streak: streak, normalizedLength: Double(streak.length) / Double(maxLen))
        }
        return StreakChartLayout(bars: bars, maxLength: maxLen)
    }
}
