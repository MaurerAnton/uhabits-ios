// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Port of Android `com.android.colorpicker` color math (`ColorHSV`, `HsvColorComparator`,
/// `ColorStateDrawable`, `ColorUtils.calculateLuminance`).
public struct ColorModel: Hashable, Codable, Sendable {
    public let r: Int // 0..255
    public let g: Int // 0..255
    public let b: Int // 0..255

    public init(r: Int, g: Int, b: Int) {
        self.r = min(255, max(0, r))
        self.g = min(255, max(0, g))
        self.b = min(255, max(0, b))
    }

    public init(argb: UInt32) {
        self.r = Int((argb >> 16) & 0xFF)
        self.g = Int((argb >> 8) & 0xFF)
        self.b = Int(argb & 0xFF)
    }

    public init(rgba: RGBA) {
        self.r = min(255, max(0, Int((rgba.r * 255.0).rounded())))
        self.g = min(255, max(0, Int((rgba.g * 255.0).rounded())))
        self.b = min(255, max(0, Int((rgba.b * 255.0).rounded())))
    }

    public var argb: UInt32 {
        (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
    }

    public var rgba: RGBA {
        RGBA(r: Double(r) / 255.0, g: Double(g) / 255.0, b: Double(b) / 255.0, a: 1.0)
    }

    /// Linear luminance matching Android `ColorUtils.calculateLuminance(int color)`.
    public var luminance: Double {
        func srgbToLinear(_ channel: Int) -> Double {
            let c = Double(channel) / 255.0
            if c <= 0.04045 { return c / 12.92 }
            return pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * srgbToLinear(r) + 0.7152 * srgbToLinear(g) + 0.0722 * srgbToLinear(b)
    }

    /// Returns whether this color is bright (recommended for dark logos/text).
    public var isBright: Bool {
        luminance > 0.179
    }

    /// Exact Android `ColorHSV.fromColor(color)` conversion (H in 0..360, S in 0..1, V in 0..1).
    public var hsv: HSVColor {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let maxC = max(rf, max(gf, bf))
        let minC = min(rf, min(gf, bf))
        let delta = maxC - minC

        var h: Double = 0.0
        if delta > 0.00001 {
            if maxC == rf {
                h = 60.0 * ((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == gf {
                h = 60.0 * ((bf - rf) / delta + 2.0)
            } else {
                h = 60.0 * ((rf - gf) / delta + 4.0)
            }
        }
        if h < 0.0 { h += 360.0 }
        let s = maxC <= 0.00001 ? 0.0 : delta / maxC
        let v = maxC
        return HSVColor(hue: min(360.0, h), saturation: min(1.0, s), value: min(1.0, v))
    }

    public static func rgb(red: Int, green: Int, blue: Int) -> ColorModel {
        ColorModel(r: red, g: green, b: blue)
    }
}

/// Port of Android `ColorHsv` (`hue` 0..360, `saturation` 0..1, `value` 0..1).
public struct HSVColor: Hashable, Codable, Sendable {
    public var hue: Double
    public var saturation: Double
    public var value: Double

    public init(hue: Double, saturation: Double, value: Double) {
        self.hue = min(360.0, max(0.0, hue))
        self.saturation = min(1.0, max(0.0, saturation))
        self.value = min(1.0, max(0.0, value))
    }

    /// Exact Android `ColorHSV.toColor()` conversion.
    public var toColorModel: ColorModel {
        let h = (hue.truncatingRemainder(dividingBy: 360.0) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = value * saturation
        let x = c * (1.0 - abs(((h / 60.0).truncatingRemainder(dividingBy: 2.0)) - 1.0))
        let m = value - c

        let rp: Double
        let gp: Double
        let bp: Double
        switch h {
        case 0..<60:
            rp = c; gp = x; bp = 0
        case 60..<120:
            rp = x; gp = c; bp = 0
        case 120..<180:
            rp = 0; gp = c; bp = x
        case 180..<240:
            rp = 0; gp = x; bp = c
        case 240..<300:
            rp = x; gp = 0; bp = c
        default:
            rp = c; gp = 0; bp = x
        }
        return ColorModel(
            r: Int(((rp + m) * 255.0).rounded()),
            g: Int(((gp + m) * 255.0).rounded()),
            b: Int(((bp + m) * 255.0).rounded())
        )
    }

    public var toColor: ColorModel {
        toColorModel
    }

    /// Comparator matching `HsvColorComparator`: orders by hue ascending.
    public func compareHue(_ other: HSVColor) -> Int {
        if hue < other.hue { return -1 }
        if hue > other.hue { return 1 }
        return 0
    }
}

/// Port of `ColorPickerDialog` + Loop's 20-color swatch picker and custom palette utilities.
public struct ColorPickerEngine: Sendable {
    public struct Swatch: Equatable, Sendable {
        public let paletteIndex: Int
        public let color: ColorModel
        public let csvHex: String
        public let isSelected: Bool
    }

    /// Builds the 20 Loop palette swatches with exact CSV / theme color values and selection state.
    public static func swatches(selectedIndex: Int, isDark: Bool) -> [Swatch] {
        (0..<PaletteColor.count).map { idx in
            let pal = PaletteColor(idx)
            let hex = pal.argbHex(isDark: isDark)
            return Swatch(
                paletteIndex: idx,
                color: ColorModel(argb: hex),
                csvHex: pal.toCsvColor(),
                isSelected: idx == selectedIndex
            )
        }
    }

    /// Finds the closest Loop palette color index to an arbitrary `ColorModel` by Euclidean RGB distance.
    public static func nearestPaletteIndex(to color: ColorModel, isDark: Bool = false) -> Int {
        var bestIdx = 0
        var bestDist = Double.greatestFiniteMagnitude
        for idx in 0..<PaletteColor.count {
            let candidate = ColorModel(argb: PaletteColor(idx).argbHex(isDark: isDark))
            let dr = Double(candidate.r - color.r)
            let dg = Double(candidate.g - color.g)
            let db = Double(candidate.b - color.b)
            let dist = dr * dr + dg * dg + db * db
            if dist < bestDist {
                bestDist = dist
                bestIdx = idx
            }
        }
        return bestIdx
    }

    /// Computes foreground contrast color (black or white) against a background color,
    /// matching `ColorStateDrawable.setColorFilter` logic.
    public static func contrastForeground(for background: ColorModel) -> ColorModel {
        background.isBright ? ColorModel(r: 0, g: 0, b: 0) : ColorModel(r: 255, g: 255, b: 255)
    }
}

/// Port of Android `com.android.datetimepicker.SimpleMonthAdapter` month calendar grid math.
public struct MonthCalendarModel: Equatable, Sendable {
    public struct DayCell: Equatable, Sendable {
        public let date: LocalDate
        public let dayNumber: Int
        public let isHighlighted: Bool
        public let hasEvent: Bool
    }

    public let year: Int
    public let month: Int
    public let firstWeekday: DayOfWeek
    public let leadingBlankDays: Int
    public let trailingBlankDays: Int
    public let rows: [[DayCell?]]

    public init(
        year: Int,
        month: Int,
        firstWeekday: DayOfWeek = .sunday,
        highlightedDate: LocalDate? = nil,
        eventDates: Set<LocalDate> = []
    ) {
        self.year = year
        self.month = min(12, max(1, month))
        self.firstWeekday = firstWeekday
        let firstOfMonth = LocalDate(year: year, month: self.month, day: 1)
        let monthLen = firstOfMonth.monthLength
        let leading = (firstOfMonth.dayOfWeek.daysSinceSunday - firstWeekday.daysSinceSunday + 7) % 7
        let total = leading + monthLen
        let rowCount = (total + 6) / 7
        let trailing = rowCount * 7 - total
        self.leadingBlankDays = leading
        self.trailingBlankDays = trailing

        var grid: [[DayCell?]] = []
        var idx = 0
        for _ in 0..<rowCount {
            var row: [DayCell?] = []
            for _ in 0..<7 {
                if idx < leading || idx >= leading + monthLen {
                    row.append(nil)
                } else {
                    let dayNum = idx - leading + 1
                    let date = LocalDate(year: year, month: self.month, day: dayNum)
                    row.append(DayCell(
                        date: date,
                        dayNumber: dayNum,
                        isHighlighted: highlightedDate == date,
                        hasEvent: eventDates.contains(date)
                    ))
                }
                idx += 1
            }
            grid.append(row)
        }
        self.rows = grid
    }

    public var weekdayHeaders: [String] {
        DateContext.weekdaySequence(firstWeekday: firstWeekday).map { $0.shortName }
    }

    public var rowCount: Int { rows.count }
}

/// Port of `YearPickerView` decade windowing.
public struct YearPickerModel: Equatable, Sendable {
    public let selectedYear: Int
    public let minYear: Int
    public let maxYear: Int
    public let pageSize: Int

    public init(selectedYear: Int = 2025, minYear: Int = 1990, maxYear: Int = 2100, pageSize: Int = 10) {
        self.selectedYear = min(maxYear, max(minYear, selectedYear))
        self.minYear = minYear
        self.maxYear = maxYear
        self.pageSize = max(1, pageSize)
    }

    public var currentPage: Int {
        (selectedYear - minYear) / pageSize
    }

    public var pageCount: Int {
        ((maxYear - minYear) / pageSize) + 1
    }

    public func years(onPage page: Int) -> [Int] {
        let p = min(pageCount - 1, max(0, page))
        let start = minYear + p * pageSize
        var out: [Int] = []
        for y in start..<(start + pageSize) where y <= maxYear {
            out.append(y)
        }
        return out
    }

    public static func pageIndex(forYear year: Int, minYear: Int, pageSize: Int) -> Int {
        max(0, (year - minYear) / max(1, pageSize))
    }
}

/// Port of Android `RadialPickerLayout` / `TimePickerDialog` 12h/24h clock math.
public struct ClockTimePickerModel: Equatable, Sendable {
    public var hour24: Int
    public var minute: Int
    public var is24HourMode: Bool
    public var isSelectingHour: Bool

    public init(hour24: Int = 8, minute: Int = 0, is24HourMode: Bool = false, isSelectingHour: Bool = false) {
        self.hour24 = ((hour24 % 24) + 24) % 24
        self.minute = min(59, max(0, minute))
        self.is24HourMode = is24HourMode
        self.isSelectingHour = isSelectingHour
    }

    public var isPM: Bool { hour24 >= 12 }
    public var hour12: Int {
        let h = hour24 % 12
        return h == 0 ? 12 : h
    }

    /// Converts radial angle in degrees (0 at 12 o'clock, clockwise) to selected hour (1..12 or 0..23).
    public mutating func selectHourByAngle(degreesFromTop: Double, radiusRatio: Double = 1.0) {
        let normalized = ((degreesFromTop.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        if is24HourMode {
            // Outer ring selects PM (12..23), inner ring selects AM (0..11)
            let slot = Int((normalized / 30.0).rounded()) % 12
            let isOuter = radiusRatio > 0.65
            if isOuter {
                hour24 = slot == 0 ? 12 : (12 + slot)
            } else {
                hour24 = slot
            }
        } else {
            let slot = Int((normalized / 30.0).rounded()) % 12
            let displayHour = slot == 0 ? 12 : slot
            let pm = isPM
            let base24 = displayHour % 12
            hour24 = pm ? base24 + 12 : base24
        }
    }

    /// Converts radial angle in degrees (0 at 12 o'clock, clockwise) to minute (0..59).
    public mutating func selectMinuteByAngle(degreesFromTop: Double) {
        let normalized = ((degreesFromTop.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let rawMin = Int((normalized / 6.0).rounded()) % 60
        minute = rawMin
    }

    public mutating func toggleAmPm() {
        hour24 = (hour24 + 12) % 24
    }

    public func toReminder(days: WeekdayList) -> Reminder {
        Reminder(hour: hour24, minute: minute, days: days)
    }

    public static func fromReminder(_ reminder: Reminder, is24HourMode: Bool = false) -> ClockTimePickerModel {
        ClockTimePickerModel(hour24: reminder.hour, minute: reminder.minute, is24HourMode: is24HourMode)
    }
}
