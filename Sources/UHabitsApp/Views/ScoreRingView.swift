// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Circular habit score ring matching Loop's `Ring` view.
struct ScoreRingView: View {
    let score: Double // 0.0 .. 1.0+
    let color: Color
    let size: CGFloat

    private var clamped: Double {
        min(1.0, max(0.0, score))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: max(3, size * 0.13))
            Circle()
                .trim(from: 0, to: CGFloat(clamped))
                .stroke(color, style: StrokeStyle(lineWidth: max(3, size * 0.13), lineCap: .butt))
                .rotationEffect(.degrees(-90))
            Text("\(Int((clamped * 100.0).rounded()))%")
                .font(.system(size: max(9, size * 0.30), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(color)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score \(Int((clamped * 100.0).rounded())) percent")
    }
}

/// Checkmark button matching Loop's `CheckmarkButton` states:
/// YES_MANUAL, YES_AUTO, NO, SKIP, UNKNOWN, and numerical filled pill.
struct CheckmarkCellView: View {
    let value: Int
    let isNumerical: Bool
    let color: Color
    let isDark: Bool
    let isToday: Bool
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isNumerical {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(backgroundColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isToday ? color.opacity(0.9) : Color.clear, lineWidth: 1.5)
                        )
                    if value == Entry.skip {
                        Image(systemName: "minus")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundColor(color)
                    } else if value == Entry.yesManual {
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundColor(.white)
                    } else if value == Entry.no {
                        Image(systemName: "xmark")
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                    } else if value == Entry.unknown {
                        Text("?")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundColor(color.opacity(0.7))
                    } else {
                        Text("✓")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundColor(.white)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(backgroundColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isToday ? color.opacity(0.9) : Color.clear, lineWidth: 1.5)
                        )
                    switch value {
                    case Entry.yesManual:
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.44, weight: .bold))
                            .foregroundColor(.white)
                    case Entry.yesAuto:
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.44, weight: .bold))
                            .foregroundColor(color.opacity(0.55))
                    case Entry.skip:
                        Image(systemName: "minus")
                            .font(.system(size: size * 0.44, weight: .bold))
                            .foregroundColor(color.opacity(0.85))
                    case Entry.unknown:
                        Text("?")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundColor(color.opacity(0.75))
                    default:
                        Image(systemName: "xmark")
                            .font(.system(size: size * 0.38, weight: .semibold))
                            .foregroundColor(isDark ? Color(hex: 0x757575) : Color(hex: 0xBDBDBD))
                    }
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
    }

    private var backgroundColor: Color {
        let isCompleted = (value != Entry.no && value != Entry.unknown)
        if isNumerical {
            if value == Entry.skip {
                return color.opacity(0.18)
            }
            if value > 0 {
                return color
            }
            if value == Entry.no {
                return Color(hex: 0x616161)
            }
            return color.opacity(0.12)
        }
        switch value {
        case Entry.yesManual:
            return color
        case Entry.yesAuto:
            return color.opacity(0.18)
        case Entry.skip:
            return color.opacity(0.18)
        case Entry.unknown:
            return color.opacity(0.08)
        default:
            return isCompleted ? color : color.opacity(0.10)
        }
    }
}
