// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Analytics, Coaching & Risk Dashboard sheet presenting global insights,
/// break-risk alerts, habit rankings, upcoming 7-day reminders, and habit pairing tips.
struct AnalyticsDashboardView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let rev = viewModel.revision
        let t = theme
        let state = buildDashboardState(revision: rev)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    summaryRow(for: state, theme: t)
                    recommendationsCard(for: state, theme: t)
                    weeklyAgendaCard(for: state, theme: t)
                    rankingsCard(for: state, theme: t)
                }
                .padding(16)
            }
            .background(t.appBackground.ignoresSafeArea())
            .navigationTitle("Analytics & Insights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("analytics_done")
                }
            }
        }
    }

    private func buildDashboardState(revision: Int) -> AnalyticsDashboardViewModel.DashboardState {
        _ = revision
        let analyticsVM = AnalyticsDashboardViewModel(
            habitList: viewModel.appState.habitList,
            preferences: viewModel.preferences
        )
        return analyticsVM.buildState()
    }

    @ViewBuilder
    private func summaryRow(
        for state: AnalyticsDashboardViewModel.DashboardState,
        theme t: ThemeTokens
    ) -> some View {
        let activeCount = state.globalSummary.activeHabitCount
        let archivedCount = state.globalSummary.archivedHabitCount
        let doneToday = "\(state.globalSummary.completedTodayCount)/\(activeCount)"
        let activeText = "\(activeCount)"
        let archivedText = "\(archivedCount) archived"
        let avgScore = LoopFormatters.formatPercent(state.globalSummary.averageScore)
        let bestStreak = "\(state.globalSummary.longestActiveStreak)d"
        HStack(spacing: 10) {
            summaryTile(title: "Active", value: activeText, subtitle: archivedText, theme: t)
            summaryTile(title: "Done Today", value: doneToday, subtitle: avgScore, theme: t)
            summaryTile(title: "Best Streak", value: bestStreak, subtitle: "Active", theme: t)
        }
    }

    @ViewBuilder
    private func recommendationsCard(
        for state: AnalyticsDashboardViewModel.DashboardState,
        theme t: ThemeTokens
    ) -> some View {
        if !state.recommendations.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Coach Recommendations")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                ForEach(state.recommendations, id: \.habitUUID) { rec in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(rec.headline)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(t.highContrastText)
                        Text(rec.detail)
                            .font(.caption)
                            .foregroundColor(t.mediumContrastText)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(t.appBackground))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
        }
    }

    @ViewBuilder
    private func weeklyAgendaCard(
        for state: AnalyticsDashboardViewModel.DashboardState,
        theme t: ThemeTokens
    ) -> some View {
        if !state.weeklyAgenda.isEmpty {
            let preview = Array(state.weeklyAgenda.prefix(8))
            VStack(alignment: .leading, spacing: 6) {
                Text("Upcoming Reminders (7 Days)")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                ForEach(Array(preview.enumerated()), id: \.offset) { _, occ in
                    HStack {
                        Circle()
                            .fill(t.accent)
                            .frame(width: 6, height: 6)
                        Text(occ.habitName)
                            .font(.subheadline)
                            .foregroundColor(t.highContrastText)
                        Spacer()
                        Text("\(occ.localDate.toCSVString()) \(occ.timeLabel)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(t.mediumContrastText)
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
        }
    }

    @ViewBuilder
    private func rankingsCard(
        for state: AnalyticsDashboardViewModel.DashboardState,
        theme t: ThemeTokens
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Habit Rankings")
                .font(.headline)
                .foregroundColor(t.highContrastText)
            ForEach(state.rankings, id: \.habitName) { row in
                HStack(spacing: 10) {
                    Text("#\(row.rank)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(t.mediumContrastText)
                        .frame(width: 28)
                    Circle()
                        .fill(t.paletteColor(row.colorIndex))
                        .frame(width: 10, height: 10)
                    Text(row.habitName)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(t.highContrastText)
                    Spacer()
                    Text("\(row.streakBest)d • \(LoopFormatters.formatPercent(row.scoreToday))")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(t.mediumContrastText)
                }
            }
            if state.rankings.isEmpty {
                Text("No active habits yet.")
                    .font(.subheadline)
                    .foregroundColor(t.mediumContrastText)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    private func summaryTile(title: String, value: String, subtitle: String, theme t: ThemeTokens) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundColor(t.mediumContrastText)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(t.highContrastText)
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(t.mediumContrastText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(t.cardBackground))
    }
}
