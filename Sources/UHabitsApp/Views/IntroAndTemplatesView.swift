// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// First-run Onboarding / Intro tour matching `IntroActivity`.
struct IntroView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var stepIndex: Int = 0

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        let step = IntroFlow.step(at: stepIndex)
        let accent = t.paletteColor(step.accentPaletteIndex)

        ZStack {
            t.appBackground.ignoresSafeArea()
            VStack(spacing: 24) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(accent.opacity(0.18))
                        .frame(width: 140, height: 140)
                    Image(systemName: step.systemImageName)
                        .font(.system(size: 64, weight: .semibold))
                        .foregroundColor(accent)
                }
                Text(step.title)
                    .font(.title.weight(.bold))
                    .foregroundColor(t.highContrastText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("intro_title")
                Text(step.subtitle)
                    .font(.body)
                    .foregroundColor(t.mediumContrastText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                HStack(spacing: 8) {
                    ForEach(0..<IntroFlow.totalSteps, id: \.self) { idx in
                        Circle()
                            .fill(idx == stepIndex ? accent : t.lowContrastText)
                            .frame(width: 8, height: 8)
                    }
                }
                .padding(.top, 4)

                Spacer()

                HStack(spacing: 12) {
                    if stepIndex > 0 {
                        Button("Back") {
                            stepIndex = IntroFlow.previousIndex(current: stepIndex)
                        }
                        .font(.headline)
                        .foregroundColor(t.highContrastText)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(t.cardBackground))
                        .accessibilityIdentifier("intro_back_button")
                    }
                    Button(IntroFlow.isLastStep(stepIndex) ? "Get Started" : "Next") {
                        if IntroFlow.isLastStep(stepIndex) {
                            viewModel.preferences.isFirstRun = false
                            viewModel.bumpRevision()
                        } else {
                            stepIndex = IntroFlow.nextIndex(current: stepIndex)
                        }
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 12).fill(accent))
                    .accessibilityIdentifier("intro_next_button")
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
        }
    }
}

/// Template picker sheet allowing quick creation from curated starter templates.
struct HabitTemplatesView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        NavigationStack {
            List(StarterHabitTemplates.all, id: \.name) { template in
                Button {
                    viewModel.createHabit(
                        name: template.name,
                        question: template.question,
                        description: template.description,
                        category: template.category,
                        color: PaletteColor(template.colorIndex),
                        frequency: template.frequency,
                        type: template.type,
                        unit: template.unit,
                        targetType: template.targetType,
                        targetValue: template.targetValue,
                        reminder: nil
                    )
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(t.paletteColor(template.colorIndex))
                            .frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name)
                                .font(.headline)
                                .foregroundColor(t.highContrastText)
                            Text(template.question)
                                .font(.caption)
                                .foregroundColor(t.mediumContrastText)
                        }
                        Spacer()
                        Image(systemName: template.type == .numerical ? "number" : "checkmark.circle")
                            .foregroundColor(t.mediumContrastText)
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Habit Templates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("templates_close")
                }
            }
        }
    }
}

/// Reusable dashboard summary strip displayed above the habit list when enabled.
struct DashboardSummaryStripView: View {
    let summary: GlobalDashboardSummary
    let theme: ThemeTokens

    var body: some View {
        HStack(spacing: 12) {
            metricPill(
                title: "Today",
                value: "\(summary.completedTodayCount)/\(summary.activeHabitCount)",
                icon: "checkmark.circle.fill"
            )
            metricPill(
                title: "Avg Score",
                value: "\(Int((summary.averageScore * 100).rounded()))%",
                icon: "chart.line.uptrend.xyaxis"
            )
            metricPill(
                title: "Best Streak",
                value: "\(summary.longestActiveStreak)d",
                icon: "flame.fill"
            )
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private func metricPill(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(theme.mediumContrastText)
                Text(value)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(theme.highContrastText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.cardBackground))
    }
}
