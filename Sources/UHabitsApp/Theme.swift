// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

extension PaletteColor {
    func swiftUIColor(isDark: Bool) -> Color {
        let rgb = rgbComponents(isDark: isDark)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

/// Color tokens matching `org.isoron.uhabits.core.ui.views.Theme`, `LightTheme`, `DarkTheme`, `PureBlackTheme`.
struct ThemeTokens {
    let mode: AppState.ThemeMode

    var isDark: Bool {
        mode == .dark || mode == .pureBlack
    }

    var appBackground: Color {
        switch mode {
        case .light: return Color(hex: 0xF4F4F4)
        case .dark: return Color(hex: 0x212121)
        case .pureBlack: return Color(hex: 0x000000)
        }
    }

    var cardBackground: Color {
        switch mode {
        case .light: return Color(hex: 0xFAFAFA)
        case .dark: return Color(hex: 0x303030)
        case .pureBlack: return Color(hex: 0x000000)
        }
    }

    var headerBackground: Color {
        switch mode {
        case .light: return Color(hex: 0xEEEEEE)
        case .dark, .pureBlack: return Color(hex: 0x212121)
        }
    }

    var highContrastText: Color {
        isDark ? Color(hex: 0xF5F5F5) : Color(hex: 0x202020)
    }

    var mediumContrastText: Color {
        Color(hex: 0x9E9E9E)
    }

    var lowContrastText: Color {
        switch mode {
        case .light: return Color(hex: 0xE0E0E0)
        case .dark: return Color(hex: 0x424242)
        case .pureBlack: return Color(hex: 0x212121)
        }
    }

    var accent: Color {
        paletteColor(8)
    }

    var separator: Color {
        isDark ? Color(hex: 0x3A3A3A) : Color(hex: 0xDDDDDD)
    }

    func paletteColor(_ index: Int) -> Color {
        PaletteColor(index).swiftUIColor(isDark: isDark)
    }

    func paletteColor(_ palette: PaletteColor) -> Color {
        palette.swiftUIColor(isDark: isDark)
    }

    var colorScheme: ColorScheme {
        isDark ? .dark : .light
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct ThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = ThemeTokens(mode: .light)
}

extension EnvironmentValues {
    var theme: ThemeTokens {
        get { self[ThemeEnvironmentKey.self] }
        set { self[ThemeEnvironmentKey.self] = newValue }
    }
}
