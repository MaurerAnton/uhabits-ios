// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Full-year activity calendar heatmap matching Loop's yearly history view.
struct YearHeatmapView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    let habit: Habit
    let year: Int
    @State private var selectedDay: LocalDate?
    @State private var showEditor = false

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }
    private var habitColor: Color { theme.paletteColor(habit.color) }

    var body: some View {
        let t = theme
        let cells = CalendarHeatmapCalculator.buildYearGrid(
            habit: habit,
            year: year,
            firstWeekday: viewModel.preferences.firstWeekday
        )
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 12)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(year) Activity")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                Spacer()
                Button("Bulk Edit") {
                    showEditor = true
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(habitColor)
                .accessibilityIdentifier("year_heatmap_bulk_edit")
            }

            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(cells, id: \.date) { cell in
                    Button {
                        selectedDay = cell.date
                    } label: {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(cellColor(cell, theme: t))
                            .frame(height: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("year_heatmap_grid")

            HStack(spacing: 6) {
                Text("Less")
                    .font(.caption2)
                    .foregroundColor(t.mediumContrastText)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(level == 0 ? t.lowContrastText : habitColor.opacity(Double(level) / 4.0))
                        .frame(width: 12, height: 12)
                }
                Text("More")
                    .font(.caption2)
                    .foregroundColor(t.mediumContrastText)
                Spacer()
                if let day = selectedDay {
                    Text("Selected: \(day.toCSVString())")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(t.mediumContrastText)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
        .sheet(isPresented: $showEditor) {
            HistoryEditorSheet(habit: habit)
                .environmentObject(viewModel)
        }
    }

    private func cellColor(_ cell: CalendarHeatmapCalculator.DayCell, theme: ThemeTokens) -> Color {
        switch cell.intensityLevel {
        case 1: return habitColor.opacity(0.30)
        case 2: return habitColor.opacity(0.55)
        case 3: return habitColor.opacity(0.78)
        case 4: return habitColor
        default: return theme.lowContrastText.opacity(0.6)
        }
    }
}

/// Dashboard listing habits ranked by risk of breaking their streak or score, plus milestone badges.
struct HabitRankingDashboardView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        let habits = viewModel.appState.habitList.allHabits().filter { !$0.isArchived }
        let rankings = HabitReportEngine.rankHabits(habits)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(rankings, id: \.habitName) { row in
                        HStack(spacing: 12) {
                            Text("#\(row.rank)")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(t.mediumContrastText)
                                .frame(width: 34)
                            Circle()
                                .fill(t.paletteColor(row.colorIndex))
                                .frame(width: 12, height: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.habitName)
                                    .font(.headline)
                                    .foregroundColor(t.highContrastText)
                                Text("Best streak: \(row.streakBest)d • Total: \(row.totalCompletions)")
                                    .font(.caption)
                                    .foregroundColor(t.mediumContrastText)
                            }
                            Spacer()
                            Text("\(Int((row.scoreToday * 100).rounded()))%")
                                .font(.headline.monospacedDigit())
                                .foregroundColor(t.paletteColor(row.colorIndex))
                        }
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(t.cardBackground))
                    }
                }
                .padding(16)
            }
            .background(t.appBackground.ignoresSafeArea())
            .navigationTitle("Habit Rankings")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Upcoming 7-day reminder agenda view.
struct UpcomingRemindersView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        let agenda = ReminderRecurrenceEngine.upcomingAgenda(habitList: viewModel.appState.habitList, daysAhead: 7)
        let fmt = LocalDateFormatter()
        NavigationStack {
            List {
                if agenda.isEmpty {
                    Text("No scheduled habit reminders in the next 7 days.")
                        .foregroundColor(t.mediumContrastText)
                } else {
                    ForEach(Array(agenda.enumerated()), id: \.offset) { _, occ in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(occ.habitName)
                                    .font(.headline)
                                Text(fmt.relativeLabel(occ.localDate))
                                    .font(.caption)
                                    .foregroundColor(t.mediumContrastText)
                            }
                            Spacer()
                            Text(occ.timeLabel)
                                .font(.subheadline.monospacedDigit())
                                .foregroundColor(t.accent)
                        }
                    }
                }
            }
            .navigationTitle("Upcoming Reminders")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
