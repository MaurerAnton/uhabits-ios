// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import Charts
import UHabitsCore

/// Full Habit Detail screen matching Loop Habit Tracker's `ShowHabit` 1:1:
/// - Overview header (Score, 30-day diff, 1-year diff, total manual completions)
/// - Subtitle Card (question, description, category, frequency)
/// - Score Line Chart (`Charts`) with Day/Week/Month/Quarter/Year selector
/// - History Calendar Grid (`Canvas` heatmap matching `HistoryChart`) with tap/click to edit any date
/// - Bar Chart (`Charts` BarMark) with Week/Month/Quarter/Year selector
/// - Best Streaks Horizontal Bar Chart
/// - Frequency Bubble Chart (weekday × month matrix)
/// - Target Progress summary
/// - Notes List
/// - Edit / Archive / Delete actions
struct HabitDetailView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    let habit: Habit

    @State private var selectedDatePopup: EntryPopupTarget?
    @State private var isEditingHabit = false
    @State private var showHistoryRangeEditor = false
    @State private var refreshTick = 0

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }
    private var habitColor: Color { theme.paletteColor(habit.color) }
    private var today: LocalDate { _ = refreshTick; return DateContext.getToday() }

    private var state: ShowHabitState {
        _ = viewModel.revision
        return ShowHabitState.build(
            habit: habit,
            preferences: viewModel.preferences,
            today: DateContext.getToday()
        )
    }

    var body: some View {
        let t = theme
        let s = state
        ScrollView {
            VStack(spacing: 14) {
                overviewCard(state: s, theme: t)
                subtitleCard(state: s, theme: t)
                scoreCard(state: s, theme: t)
                historyCard(state: s, theme: t)
                YearHeatmapView(habit: habit, year: today.year)
                barCard(state: s, theme: t)
                streakCard(state: s, theme: t)
                frequencyCard(state: s, theme: t)
                if habit.isNumerical {
                    targetCard(state: s, theme: t)
                }
                HabitDeepInsightsCard(habit: habit, theme: t, editHabit: { isEditingHabit = true })
                if !s.notes.notes.isEmpty {
                    notesCard(state: s, theme: t)
                }
                actionsSection(theme: t)
            }
            .padding(16)
        }
        .background(t.appBackground.ignoresSafeArea())
        .navigationTitle(habit.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Edit") { isEditingHabit = true }
                    .accessibilityIdentifier("detail_edit_button")
            }
        }
        .sheet(isPresented: $isEditingHabit) {
            EditHabitView(mode: .edit(habit))
                .environmentObject(viewModel)
        }
        .sheet(item: $selectedDatePopup) { target in
            EntryEditPopupView(target: target)
                .environmentObject(viewModel)
        }
    }

    // MARK: - Overview Card

    private func overviewCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let scorePct = Int((s.overview.scoreToday * 100.0).rounded())
        let monthDiff = Int((s.overview.scoreMonthDiff * 100.0).rounded())
        let yearDiff = Int((s.overview.scoreYearDiff * 100.0).rounded())
        return VStack(spacing: 12) {
            HStack {
                ScoreRingView(score: s.overview.scoreToday, color: habitColor, size: 68)
                    .accessibilityIdentifier("detail_score_ring")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Score: \(scorePct)%")
                        .font(.title3.weight(.bold))
                        .foregroundColor(t.highContrastText)
                        .accessibilityIdentifier("detail_score_label")
                    Text("\(monthDiff >= 0 ? "+" : "")\(monthDiff)% vs. last month")
                        .font(.caption)
                        .foregroundColor(monthDiff >= 0 ? Color(hex: 0x388E3C) : Color(hex: 0xD32F2F))
                    Text("\(yearDiff >= 0 ? "+" : "")\(yearDiff)% vs. last year")
                        .font(.caption)
                        .foregroundColor(yearDiff >= 0 ? Color(hex: 0x388E3C) : Color(hex: 0xD32F2F))
                    Text("Total completions: \(s.overview.totalCount)")
                        .font(.caption)
                        .foregroundColor(t.mediumContrastText)
                        .accessibilityIdentifier("detail_total_count")
                }
                Spacer()
            }
            if !s.frequencyDescription.isEmpty {
                HStack {
                    Image(systemName: "calendar")
                        .foregroundColor(habitColor)
                    Text(s.frequencyDescription)
                        .font(.subheadline)
                        .foregroundColor(t.highContrastText)
                    Spacer()
                    if let rem = habit.reminder {
                        Image(systemName: "bell.fill")
                            .foregroundColor(habitColor)
                        Text(rem.formattedTime)
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(t.mediumContrastText)
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
        .accessibilityIdentifier("detail_overview_card")
    }

    // MARK: - Subtitle Card

    private func subtitleCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let sub = s.subtitle
        return Group {
            if !sub.question.isEmpty || !sub.description.isEmpty || !sub.category.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !sub.category.isEmpty {
                        Text(sub.category.uppercased())
                            .font(.caption.weight(.semibold))
                            .foregroundColor(habitColor)
                    }
                    if !sub.question.isEmpty {
                        Text(sub.question)
                            .font(.headline)
                            .foregroundColor(t.highContrastText)
                    }
                    if !sub.description.isEmpty {
                        Text(sub.description)
                            .font(.subheadline)
                            .foregroundColor(t.mediumContrastText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
            }
        }
    }

    // MARK: - Score Line Chart Card

    private func scoreCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let scoreState = s.scores
        let recentScores = Array(scoreState.scores.prefix(90))
        let spinnerPos = viewModel.preferences.scoreCardSpinnerPosition
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Score")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                    .accessibilityIdentifier("detail_score_chart_title")
                Spacer()
                Text("EMA 13-day half-life")
                    .font(.caption2)
                    .foregroundColor(t.mediumContrastText)
            }

            Picker("Score Interval", selection: Binding(
                get: { spinnerPos },
                set: { newVal in
                    viewModel.preferences.scoreCardSpinnerPosition = newVal
                    viewModel.bumpRevision()
                }
            )) {
                ForEach(0..<ScoreCardState.spinnerTitles.count, id: \.self) { idx in
                    Text(ScoreCardState.spinnerTitles[idx]).tag(idx)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("detail_score_interval_picker")

            if recentScores.isEmpty {
                Text("No score data yet")
                    .font(.subheadline)
                    .foregroundColor(t.mediumContrastText)
                    .frame(maxWidth: .infinity, minHeight: 150)
            } else {
                LoopScoreChartCanvas(
                    scoresNewestFirst: recentScores,
                    color: habitColor,
                    gridColor: t.lowContrastText.opacity(0.5),
                    labelColor: t.mediumContrastText,
                    backgroundFill: habitColor.opacity(0.18)
                )
                .frame(height: 175)
                .accessibilityIdentifier("detail_score_chart")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - History Heatmap Card

    private func historyCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let hist = s.history
        return VStack(alignment: .leading, spacing: 10) {
            Text("History")
                .font(.headline)
                .foregroundColor(t.highContrastText)
                .accessibilityIdentifier("detail_history_chart_title")
            Text("Tap any day to toggle or edit its value and note.")
                .font(.caption)
                .foregroundColor(t.mediumContrastText)

            HistoryHeatmapCanvasView(
                state: hist,
                habitColor: habitColor,
                theme: t
            ) { clickedDate in
                selectedDatePopup = EntryPopupTarget(habit: habit, date: clickedDate, isNumerical: habit.isNumerical)
            }
            .frame(height: 210)
            .accessibilityIdentifier("detail_history_heatmap")
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - Bar Chart Card

    private func barCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let bar = s.bar
        let series = Array(bar.entries.prefix(24))
        return VStack(alignment: .leading, spacing: 10) {
            Text(habit.isNumerical ? "Value per Period" : "Completions per Period")
                .font(.headline)
                .foregroundColor(t.highContrastText)
                .accessibilityIdentifier("detail_bar_chart_title")

            if habit.isNumerical {
                let pos = viewModel.preferences.barCardNumericalSpinnerPosition
                Picker("Bar Interval", selection: Binding(
                    get: { pos },
                    set: { newVal in
                        viewModel.preferences.barCardNumericalSpinnerPosition = newVal
                        viewModel.bumpRevision()
                    }
                )) {
                    ForEach(0..<BarCardState.numericalTitles.count, id: \.self) { idx in
                        Text(BarCardState.numericalTitles[idx]).tag(idx)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("detail_bar_interval_picker")
            } else {
                let pos = viewModel.preferences.barCardBoolSpinnerPosition
                Picker("Bar Interval", selection: Binding(
                    get: { pos },
                    set: { newVal in
                        viewModel.preferences.barCardBoolSpinnerPosition = newVal
                        viewModel.bumpRevision()
                    }
                )) {
                    ForEach(0..<BarCardState.boolTitles.count, id: \.self) { idx in
                        Text(BarCardState.boolTitles[idx]).tag(idx)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("detail_bar_interval_picker")
            }

            if series.isEmpty {
                Text("No repetition history yet")
                    .font(.subheadline)
                    .foregroundColor(t.mediumContrastText)
                    .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                LoopBarChartCanvas(
                    entriesNewestFirst: series,
                    isNumerical: habit.isNumerical,
                    color: habitColor,
                    gridColor: t.lowContrastText.opacity(0.6),
                    labelColor: t.mediumContrastText
                )
                .frame(height: 175)
                .accessibilityIdentifier("detail_bar_chart")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - Best Streaks Horizontal Bar Chart

    private func streakCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let streaks = Array(s.streaks.bestStreaks.prefix(8))
        let maxLen = max(1, streaks.map { $0.length }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Best Streaks")
                .font(.headline)
                .foregroundColor(t.highContrastText)
                .accessibilityIdentifier("detail_streaks_title")

            if streaks.isEmpty {
                Text("No streaks yet — check off your first day!")
                    .font(.subheadline)
                    .foregroundColor(t.mediumContrastText)
            } else {
                LoopStreakCanvasView(
                    streaks: streaks,
                    color: habitColor,
                    textColor: t.highContrastText,
                    labelColor: t.mediumContrastText,
                    gridColor: t.lowContrastText
                )
                .accessibilityIdentifier("detail_streaks_chart")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - Frequency Bubble Chart

    private func frequencyCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let freq = s.frequency.frequency
        return VStack(alignment: .leading, spacing: 10) {
            Text("Frequency")
                .font(.headline)
                .foregroundColor(t.highContrastText)
                .accessibilityIdentifier("detail_frequency_title")
            Text(habit.isNumerical ? "Total value by weekday and month" : "Checkmarks by weekday and month")
                .font(.caption)
                .foregroundColor(t.mediumContrastText)

            if freq.isEmpty {
                Text("No frequency data yet")
                    .font(.subheadline)
                    .foregroundColor(t.mediumContrastText)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                FrequencyBubbleCanvasView(
                    frequency: freq,
                    firstWeekday: s.frequency.firstWeekday,
                    habitColor: habitColor,
                    isDark: theme.isDark
                )
                .frame(height: 190)
                .accessibilityIdentifier("detail_frequency_chart")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - Target Card (Numerical Only)

    private func targetCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        let target = s.target
        let labels = ["Today", "This week", "This month", "Quarter", "Year"]
        return VStack(alignment: .leading, spacing: 8) {
            Text("Target Progress")
                .font(.headline)
                .foregroundColor(t.highContrastText)
            ForEach(0..<min(labels.count, target.values.count), id: \.self) { idx in
                let val = target.values[idx]
                let tgt = target.targets[idx]
                let ratio = tgt > 0 ? min(1.0, max(0.0, val / tgt)) : 1.0
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(labels[idx])
                            .font(.caption.weight(.semibold))
                            .foregroundColor(t.highContrastText)
                        Spacer()
                        Text(String(format: "%.1f / %.1f %@", val, tgt, habit.unit))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(t.mediumContrastText)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(habitColor.opacity(0.18))
                            Capsule()
                                .fill(habitColor)
                                .frame(width: geo.size.width * CGFloat(ratio))
                        }
                    }
                    .frame(height: 8)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    // MARK: - Notes Card

    private func notesCard(state s: ShowHabitState, theme t: ThemeTokens) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notes")
                .font(.headline)
                .foregroundColor(t.highContrastText)
                .accessibilityIdentifier("detail_notes_title")
            ForEach(s.notes.notes, id: \.date) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(entry.date.toCSVString())
                            .font(.caption.weight(.semibold))
                            .foregroundColor(habitColor)
                        Spacer()
                        if habit.isNumerical {
                            Text(String(format: "%.1f %@", entry.numericValue, habit.unit))
                                .font(.caption.monospacedDigit())
                                .foregroundColor(t.mediumContrastText)
                        }
                    }
                    Text(entry.notes)
                        .font(.subheadline)
                        .foregroundColor(t.highContrastText)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(t.appBackground))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(t.cardBackground))
    }

    private func actionsSection(theme t: ThemeTokens) -> some View {
        HStack(spacing: 12) {
            Button {
                viewModel.archive([habit])
                dismiss()
            } label: {
                Label("Archive", systemImage: "archivebox")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(t.cardBackground))
                    .foregroundColor(t.highContrastText)
            }
            .accessibilityIdentifier("detail_archive_button")

            Button(role: .destructive) {
                viewModel.delete([habit])
                dismiss()
            } label: {
                Label("Delete", systemImage: "trash")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.15)))
                    .foregroundColor(.red)
            }
            .accessibilityIdentifier("detail_delete_button")
        }
    }
}

/// Interactive Calendar Heatmap matching `org.isoron.uhabits.core.ui.views.HistoryChart`.
struct HistoryHeatmapCanvasView: View {
    let state: HistoryCardState
    let habitColor: Color
    let theme: ThemeTokens
    let onDateTapped: (LocalDate) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = Double(geo.size.width)
            let height = Double(geo.size.height)
            let layout = HistoryChartLayout(
                width: width,
                height: height,
                padding: 0,
                firstWeekday: state.firstWeekday,
                today: state.today,
                dataOffset: 0,
                weekdayColumnWidth: 28.0
            )
            Canvas { context, _ in
                let sq = layout.squareSize
                let spacing = layout.squareSpacing
                let boxSize = max(1, sq - spacing)
                let todayOffset = state.today.daysSince2000

                // Draw month headers
                var lastPrintedMonth = ""
                var lastPrintedYear = ""
                var headerOverflow = 0.0
                for col in 0..<layout.nColumns {
                    let topDate = layout.topLeftDate.plus(7 * col)
                    let monthText = shortMonthName(topDate.month)
                    let yearText = "\(topDate.year)"
                    let headerText: String
                    if monthText != lastPrintedMonth {
                        headerText = monthText
                        lastPrintedMonth = monthText
                    } else if yearText != lastPrintedYear {
                        headerText = yearText
                        lastPrintedYear = yearText
                    } else {
                        headerText = ""
                    }
                    if !headerText.isEmpty {
                        let text = Text(headerText)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(theme.mediumContrastText)
                        context.draw(text, at: CGPoint(x: headerOverflow + Double(col) * sq + 2, y: sq * 0.5), anchor: .leading)
                    }
                    headerOverflow += Double(headerText.count) * 5.0 + 0.1 * sq
                    headerOverflow = max(0.0, headerOverflow - sq)
                }

                // Draw squares
                let cells = layout.visibleCells()
                for cell in cells {
                    let x = Double(cell.col) * sq
                    let y = Double(cell.row + 1) * sq
                    let rect = CGRect(x: x, y: y, width: boxSize, height: boxSize)
                    let square = cell.offset < state.series.count ? state.series[cell.offset] : state.defaultSquare
                    let hasNotes = cell.offset < state.notesIndicators.count ? state.notesIndicators[cell.offset] : false

                    let fillColor: Color
                    switch square {
                    case .on: fillColor = habitColor
                    case .off: fillColor = theme.lowContrastText
                    case .grey: fillColor = theme.mediumContrastText
                    case .dimmed, .hatched: fillColor = habitColor.opacity(0.45)
                    }
                    let path = Path(roundedRect: rect, cornerRadius: boxSize * 0.15)
                    context.fill(path, with: .color(fillColor))

                    if square == .hatched {
                        var hatch = Path()
                        hatch.move(to: CGPoint(x: x + boxSize * 0.2, y: y))
                        hatch.addLine(to: CGPoint(x: x, y: y + boxSize * 0.2))
                        hatch.move(to: CGPoint(x: x + boxSize, y: y + boxSize * 0.8))
                        hatch.addLine(to: CGPoint(x: x + boxSize * 0.8, y: y + boxSize))
                        context.stroke(hatch, with: .color(theme.cardBackground), lineWidth: 1)
                    }

                    let dayText = Text("\(cell.date.day)")
                        .font(.system(size: max(7, min(10, sq * 0.36)), weight: .medium))
                        .foregroundColor(square == .on ? Color.white : theme.highContrastText)
                    context.draw(dayText, at: CGPoint(x: x + boxSize / 2, y: y + boxSize / 2))

                    if hasNotes {
                        let dotRect = CGRect(x: x + boxSize - boxSize * 0.32, y: y + boxSize * 0.08, width: boxSize * 0.16, height: boxSize * 0.16)
                        let dotColor = square == .on ? Color.white : habitColor
                        context.fill(Path(ellipseIn: dotRect), with: .color(dotColor))
                    }
                    _ = todayOffset
                }

                // Draw weekday labels along right edge
                for row in 0..<7 {
                    let date = layout.topLeftDate.plus(row)
                    let label = Text(date.dayOfWeek.narrowName)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(theme.mediumContrastText)
                    context.draw(
                        label,
                        at: CGPoint(x: Double(layout.nColumns) * sq + 8, y: Double(row + 1) * sq + boxSize / 2),
                        anchor: .leading
                    )
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: .local) { location in
                if let date = layout.date(atX: Double(location.x), y: Double(location.y)) {
                    onDateTapped(date)
                }
            }
        }
    }

    private func shortMonthName(_ month: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let idx = min(12, max(1, month)) - 1
        return names[idx]
    }
}

/// Frequency Bubble Chart matching Loop's weekday × month bubble matrix.
struct FrequencyBubbleCanvasView: View {
    let frequency: [LocalDate: [Int]]
    let firstWeekday: DayOfWeek
    let habitColor: Color
    let isDark: Bool

    var body: some View {
        let months = frequency.keys.sorted()
        let maxVal = max(1, frequency.values.flatMap { $0 }.max() ?? 1)
        let weekdayOrder = DateContext.weekdaySequence(firstWeekday: firstWeekday)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text("")
                    .frame(width: 56)
                ForEach(Array(months.enumerated()), id: \.offset) { _, monthDate in
                    Text("\(monthDate.month)/\(String(format: "%02d", monthDate.year % 100))")
                        .font(.system(size: 8))
                        .foregroundColor(Color(hex: 0x9E9E9E))
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                }
            }
            ForEach(0..<7, id: \.self) { row in
                let day = weekdayOrder[row]
                let weekdayIndex = (day.daysSinceSunday + 1) % 7
                HStack(spacing: 0) {
                    Text(day.shortName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(Color(hex: 0x9E9E9E))
                        .frame(width: 56, alignment: .leading)
                    ForEach(Array(months.enumerated()), id: \.offset) { _, monthDate in
                        let val = frequency[monthDate]?[weekdayIndex] ?? 0
                        GeometryReader { geo in
                            let maxDiameter = min(geo.size.width, geo.size.height) * 0.9
                            let ratio = Double(val) / Double(maxVal)
                            let diameter = val > 0 ? max(4, maxDiameter * sqrt(ratio)) : 0
                            ZStack {
                                Circle()
                                    .fill(habitColor.opacity(0.85))
                                    .frame(width: diameter, height: diameter)
                            }
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                }
                .frame(height: 20)
            }
        }
    }
}
