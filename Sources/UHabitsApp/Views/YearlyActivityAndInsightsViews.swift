// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Annual activity matrix matching Loop's 365-day history calendar (52 weeks × 7 rows per year)
/// with selectable year and day tap editing.
struct YearlyActivityGridView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    let habit: Habit
    @State private var selectedYear: Int = DateContext.getToday().year
    @State private var selectedDate: LocalDate?
    @State private var showBulkEditor = false

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }
    private var habitColor: Color { theme.paletteColor(habit.color) }

    var body: some View {
        let t = theme
        let cells = CalendarHeatmapCalculator.buildYearGrid(
            habit: habit,
            year: selectedYear,
            firstWeekday: viewModel.preferences.firstWeekday
        )
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 12)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Yearly Activity")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                Spacer()
                Stepper("\(selectedYear)", value: $selectedYear, in: 1990...currentYear)
                    .font(.caption.monospacedDigit())
                    .foregroundColor(t.mediumContrastText)
                Button("Range Edit") {
                    showBulkEditor = true
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(habitColor)
                .accessibilityIdentifier("yearly_grid_range_edit")
            }

            LazyVGrid(columns: columns, spacing: 3.5) {
                ForEach(cells, id: \.date) { cell in
                    Button {
                        selectedDate = cell.date
                    } label: {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(color(for: cell, theme: t))
                            .frame(height: 11)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(cell.date.toCSVString()), level \(cell.intensityLevel)")
                }
            }

            HStack(spacing: 8) {
                Text("\(cells.filter { $0.isCompleted }.count) completed days in \(selectedYear)")
                    .font(.caption)
                    .foregroundColor(t.mediumContrastText)
                Spacer()
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(colorForIntensity(level, theme: t))
                        .frame(width: 11, height: 11)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
        .sheet(isPresented: $showBulkEditor) {
            HistoryEditorSheet(habit: habit)
                .environmentObject(viewModel)
        }
        .sheet(isPresented: Binding(
            get: { selectedDate != nil },
            set: { if !$0 { selectedDate = nil } }
        )) {
            if let d = selectedDate {
                EntryEditPopupView(target: EntryPopupTarget(habit: habit, date: d, isNumerical: habit.isNumerical))
                    .environmentObject(viewModel)
            }
        }
    }

    private var currentYear: Int {
        max(DateContext.getToday().year, selectedYear)
    }

    private func color(for cell: CalendarHeatmapCalculator.DayCell, theme: ThemeTokens) -> Color {
        colorForIntensity(cell.intensityLevel, theme: theme)
    }

    private func colorForIntensity(_ level: Int, theme: ThemeTokens) -> Color {
        switch level {
        case 1: return habitColor.opacity(0.28)
        case 2: return habitColor.opacity(0.52)
        case 3: return habitColor.opacity(0.76)
        case 4: return habitColor
        default: return theme.lowContrastText.opacity(0.65)
        }
    }
}

/// Native Canvas confetti burst overlay matching Loop's `isConfettiAnimationDisabled` setting.
struct ConfettiBurstOverlayView: View {
    let state: CelebrationEffectState
    @State private var progress: Double = 0.0

    var body: some View {
        let particles = ConfettiGenerator.generate(state: state)
        GeometryReader { geo in
            Canvas { context, size in
                for p in particles {
                    let pos = ConfettiGenerator.position(atNormalizedTime: progress, particle: p)
                    let x = pos.x * Double(size.width)
                    let y = pos.y * Double(size.height)
                    let rect = CGRect(x: x, y: y, width: p.size, height: p.size * 0.6)
                    let color = Color(hex: PaletteColor.lightHex[p.colorIndex % PaletteColor.count])
                    context.fill(Path(ellipseIn: rect), with: .color(color.opacity(1.0 - progress * 0.5)))
                }
                _ = geo
            }
            .onAppear {
                withAnimation(.easeOut(duration: state.durationSeconds)) {
                    progress = 1.0
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Compact Statistics card displaying numerical summary & streak profile for Habit Detail.
struct HabitDeepInsightsCard: View {
    let habit: Habit
    let theme: ThemeTokens
    let editHabit: () -> Void

    var body: some View {
        let t = theme
        let profile = HabitStreakAnalyzer.analyze(habit: habit)
        let pacing = PacingCalculator.evaluate(habit: habit, firstWeekday: viewModelWeekday)
        let consistency = HabitInsightsEngine.consistencyMetrics(for: habit, windowDays: 30)

        VStack(alignment: .leading, spacing: 10) {
            Text("Consistency & Pacing")
                .font(.headline)
                .foregroundColor(t.highContrastText)

            HStack(spacing: 10) {
                statCell("Active Streak", "\(profile.currentStreak)d", t)
                statCell("Best Streak", "\(profile.bestStreakLength)d", t)
                statCell("Weekly Pace", "\(pacing.completedThisWeek)/\(Int(pacing.weeklyTarget.rounded()))", t)
            }
            HStack(spacing: 10) {
                statCell("30d Rate", LoopFormatters.formatPercent(consistency.completionRate), t)
                statCell("Recovery", LoopFormatters.formatPercent(consistency.recoveryRate), t)
                statCell("Longest Dry", "\(profile.longestDrySpell)d", t)
            }

            if habit.isNumerical {
                let summary = HabitInsightsEngine.numericalSummary(for: habit)
                if summary.count > 0 {
                    Text(String(
                        format: "Avg %.2f %@  •  Median %.2f  •  Min %.2f  •  Max %.2f  •  Total %.1f",
                        summary.mean, habit.unit, summary.median, summary.minValue, summary.maxValue, summary.totalSum
                    ))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(t.mediumContrastText)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    private var viewModelWeekday: DayOfWeek {
        DateContext.getFirstWeekday()
    }

    private func statCell(_ label: String, _ value: String, _ t: ThemeTokens) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundColor(t.highContrastText)
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(t.mediumContrastText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(t.appBackground))
    }
}
