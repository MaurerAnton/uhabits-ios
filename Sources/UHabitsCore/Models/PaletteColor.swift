// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// All 20 Loop Habit Tracker palette colors for light & dark themes.
/// Matches `org.isoron.uhabits.core.models.PaletteColor` and `Themes.kt`.
public struct PaletteColor: Hashable, Codable, Sendable, Comparable {
    public let paletteIndex: Int

    public static let count = 20

    public init(_ paletteIndex: Int) {
        if paletteIndex >= 0 && paletteIndex < PaletteColor.count {
            self.paletteIndex = paletteIndex
        } else {
            self.paletteIndex = 0
        }
    }

    public static func < (lhs: PaletteColor, rhs: PaletteColor) -> Bool {
        lhs.paletteIndex < rhs.paletteIndex
    }

    public func compareTo(_ other: PaletteColor) -> Int {
        if paletteIndex < other.paletteIndex { return -1 }
        if paletteIndex > other.paletteIndex { return 1 }
        return 0
    }

    /// Exact CSV hex color strings from upstream `PaletteColor.toCsvColor()`.
    public static let csvColors: [String] = [
        "#D32F2F", //  0 red
        "#E64A19", //  1 deep orange
        "#F57C00", //  2 orange
        "#FF8F00", //  3 amber
        "#F9A825", //  4 yellow
        "#AFB42B", //  5 lime
        "#7CB342", //  6 light green
        "#388E3C", //  7 green
        "#00897B", //  8 teal
        "#00ACC1", //  9 cyan
        "#039BE5", // 10 light blue
        "#1976D2", // 11 blue
        "#303F9F", // 12 indigo
        "#5E35B1", // 13 deep purple
        "#8E24AA", // 14 purple
        "#D81B60", // 15 pink
        "#5D4037", // 16 brown
        "#303030", // 17 dark grey
        "#757575", // 18 grey
        "#aaaaaa"  // 19 light grey
    ]

    /// Light theme ARGB hex values from `Theme.color(paletteIndex)`.
    public static let lightHex: [UInt32] = [
        0xD32F2F, 0xE64A19, 0xF57C00, 0xFF8F00, 0xF9A825,
        0xAFB42B, 0x7CB342, 0x388E3C, 0x00897B, 0x00ACC1,
        0x039BE5, 0x1976D2, 0x303F9F, 0x5E35B1, 0x8E24AA,
        0xD81B60, 0x5D4037, 0x424242, 0x757575, 0x9E9E9E
    ]

    /// Dark theme ARGB hex values from `DarkTheme.color(paletteIndex)`.
    public static let darkHex: [UInt32] = [
        0xEF9A9A, 0xFFAB91, 0xFFCC80, 0xFFECB3, 0xFFF59D,
        0xE6EE9C, 0xC5E1A5, 0x69F0AE, 0x80CBC4, 0x80DEEA,
        0x81D4FA, 0x64B5F6, 0x9FA8DA, 0xB39DDB, 0xCE93D8,
        0xF48FB1, 0xBCAAA4, 0xF5F5F5, 0xE0E0E0, 0x9E9E9E
    ]

    public func toCsvColor() -> String {
        PaletteColor.csvColors[paletteIndex]
    }

    public func argbHex(isDark: Bool) -> UInt32 {
        let table = isDark ? PaletteColor.darkHex : PaletteColor.lightHex
        return table[paletteIndex]
    }

    public func rgbComponents(isDark: Bool) -> (r: Double, g: Double, b: Double) {
        let hex = argbHex(isDark: isDark)
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return (r, g, b)
    }
}
