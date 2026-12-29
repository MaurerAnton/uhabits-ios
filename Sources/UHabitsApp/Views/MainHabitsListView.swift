// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Main screen matching Loop Habit Tracker's `ListHabits`:
/// Habits list with score ring, name, horizontally scrollable checkmark/value matrix,
/// drag-to-reorder, filter/sort menu, search, multi-select archive/color/delete, and add/edit.
struct MainHabitsListView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var showCreateSheet = false
    @State private var editingHabit: Habit?
    @State private var selectedDetailUUID: String?
    @State private var selectedEntryPopup: EntryPopupTarget?
    @State private var showSettings = false
    @State private var showArchiveSheet = false
    @State private var showColorPicker = false
    @State private var showDeleteConfirm = false
    @State private var showTemplates = false
    @State private var showAnalytics = false
    @State private var showHistoryEditor = false
    @State private var columnCount: Int = 7
    @State private var refreshTick = 0

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    private var today: LocalDate {
        _ = refreshTick
        return DateContext.getToday()
    }

    private var visibleHabits: [Habit] {
        viewModel.visibleHabits
    }

    var body: some View {
        let t = theme
        NavigationStack {
            ZStack {
                t.appBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    if viewModel.isSelectionMode {
                        selectionBar(theme: t)
                    }
                    if viewModel.isSearchActive {
                        searchBar(theme: t)
                    }
                    headerBar(theme: t)
                    DashboardSummaryStripView(
                        summary: GlobalDashboardSummary.compute(habitList: viewModel.appState.habitList, today: today),
                        theme: t
                    )
                    if visibleHabits.isEmpty {
                        emptyStateView(theme: t)
                    } else {
                        habitListBody(theme: t)
                    }
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(for: String.self) { habitUUID in
                if let habit = viewModel.appState.habitList.getByUUID(habitUUID) {
                    HabitDetailView(habit: habit)
                        .environmentObject(viewModel)
                }
            }
            .sheet(isPresented: $showCreateSheet) {
                EditHabitView(mode: .create)
                    .environmentObject(viewModel)
            }
            .sheet(isPresented: Binding(
                get: { editingHabit != nil },
                set: { if !$0 { editingHabit = nil } }
            )) {
                if let habit = editingHabit {
                    EditHabitView(mode: .edit(habit))
                        .environmentObject(viewModel)
                }
            }
            .sheet(item: $selectedEntryPopup) { popup in
                EntryEditPopupView(target: popup)
                    .environmentObject(viewModel)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(viewModel)
            }
            .sheet(isPresented: $showArchiveSheet) {
                ArchivedHabitsView()
                    .environmentObject(viewModel)
            }
            .sheet(isPresented: $showTemplates) {
                HabitTemplatesView()
                    .environmentObject(viewModel)
            }
            .sheet(isPresented: $showAnalytics) {
                AnalyticsDashboardView()
                    .environmentObject(viewModel)
            }
            .confirmationDialog(
                "Change color for selected habits",
                isPresented: $showColorPicker,
                titleVisibility: .visible
            ) {
                ForEach(0..<PaletteColor.count, id: \.self) { idx in
                    Button("Color \(idx + 1)") {
                        viewModel.changeColor(viewModel.selectedHabits(), to: PaletteColor(idx))
                        viewModel.exitSelectionMode()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog(
                "Delete selected habits?",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete \(viewModel.selectedHabitIDs.count) Habit(s)", role: .destructive) {
                    viewModel.delete(viewModel.selectedHabits())
                }
                Button("Cancel", role: .cancel) {}
            }
            .overlay(alignment: .bottom) {
                if let msg = viewModel.actionMessage {
                    Text(msg)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.82)))
                        .padding(.bottom, 16)
                        .transition(.opacity)
                        .accessibilityIdentifier("toast_message")
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                if viewModel.actionMessage == msg {
                                    viewModel.actionMessage = nil
                                }
                            }
                        }
                }
            }
        }
    }

    private func headerBar(theme t: ThemeTokens) -> some View {
        HStack(spacing: 6) {
            if !viewModel.isSelectionMode {
                Text("Loop")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundColor(t.highContrastText)
                    .accessibilityIdentifier("header_title")
                Spacer()
                HStack(spacing: 4) {
                    // Column span cycler: 7 / 14 / 30 days
                    Button {
                        if columnCount == 7 { columnCount = 14 }
                        else if columnCount == 14 { columnCount = 30 }
                        else { columnCount = 7 }
                    } label: {
                        Text("\(columnCount)D")
                            .font(.caption.weight(.bold))
                            .foregroundColor(t.highContrastText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8).fill(t.cardBackground))
                    }
                    .accessibilityIdentifier("button_column_span")

                    Button {
                        withAnimation { viewModel.isSearchActive.toggle() }
                        if !viewModel.isSearchActive { viewModel.searchQuery = "" }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(t.highContrastText)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("button_search")

                    Menu {
                        Section("Sort Habits") {
                            ForEach(HabitOrder.allCases, id: \.self) { order in
                                Button {
                                    viewModel.preferences.defaultPrimaryOrder = order
                                    viewModel.applyOrderPreferences()
                                } label: {
                                    Label(
                                        order.shortDisplayName,
                                        systemImage: viewModel.preferences.defaultPrimaryOrder == order ? "checkmark" : "arrow.up.arrow.down"
                                    )
                                }
                            }
                        }
                        Section("Filter") {
                            Toggle("Show Archived", isOn: Binding(
                                get: { viewModel.preferences.showArchived },
                                set: {
                                    viewModel.preferences.showArchived = $0
                                    viewModel.bumpRevision()
                                }
                            ))
                            Toggle("Show Completed", isOn: Binding(
                                get: { viewModel.preferences.showCompleted },
                                set: {
                                    viewModel.preferences.showCompleted = $0
                                    viewModel.bumpRevision()
                                }
                            ))
                            Button {
                                showArchiveSheet = true
                            } label: {
                                Label("Manage Archived Habits", systemImage: "archivebox")
                            }
                        }
                        Section {
                            Button {
                                viewModel.isSelectionMode = true
                            } label: {
                                Label("Select Habits", systemImage: "checkmark.circle")
                            }
                            Button {
                                showTemplates = true
                            } label: {
                                Label("Habit Templates", systemImage: "list.bullet.rectangle")
                            }
                            Button {
                                showAnalytics = true
                            } label: {
                                Label("Analytics & Insights", systemImage: "chart.xyaxis.line")
                            }
                            Button {
                                showSettings = true
                            } label: {
                                Label("Settings", systemImage: "gearshape")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundColor(t.highContrastText)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("button_menu")

                    Button {
                        showCreateSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(t.accent)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityIdentifier("button_add_habit")
                }
            } else {
                Button("Done") {
                    viewModel.exitSelectionMode()
                }
                .foregroundColor(t.accent)
                .accessibilityIdentifier("button_selection_done")
                Spacer()
                Text("\(viewModel.selectedHabitIDs.count) selected")
                    .font(.headline)
                    .foregroundColor(t.highContrastText)
                Spacer()
                Button {
                    showColorPicker = true
                } label: {
                    Image(systemName: "paintpalette")
                        .foregroundColor(t.accent)
                }
                .disabled(viewModel.selectedHabitIDs.isEmpty)
                .accessibilityIdentifier("button_selection_color")

                Button {
                    viewModel.archive(viewModel.selectedHabits())
                } label: {
                    Image(systemName: "archivebox")
                        .foregroundColor(t.accent)
                }
                .disabled(viewModel.selectedHabitIDs.isEmpty)
                .accessibilityIdentifier("button_selection_archive")

                Button {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .disabled(viewModel.selectedHabitIDs.isEmpty)
                .accessibilityIdentifier("button_selection_delete")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(t.appBackground)
    }

    private func searchBar(theme t: ThemeTokens) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(t.mediumContrastText)
            TextField("Search habits", text: $viewModel.searchQuery)
                .foregroundColor(t.highContrastText)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("search_field")
            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(t.mediumContrastText)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(t.cardBackground))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func selectionBar(theme t: ThemeTokens) -> some View {
        EmptyView()
    }

    private func emptyStateView(theme t: ThemeTokens) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56))
                .foregroundColor(t.accent.opacity(0.8))
            Text("No habits to show")
                .font(.title3.weight(.semibold))
                .foregroundColor(t.highContrastText)
            Text("Tap + to create your first habit, or adjust filters in the menu.")
                .font(.subheadline)
                .foregroundColor(t.mediumContrastText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showCreateSheet = true
            } label: {
                Label("Add Habit", systemImage: "plus")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(t.accent))
            }
            .accessibilityIdentifier("empty_add_habit")
            Spacer()
        }
    }

    private func habitListBody(theme t: ThemeTokens) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(visibleHabits.enumerated()), id: \.element.uuid) { index, habit in
                    HabitRowView(
                        habit: habit,
                        today: today,
                        columnCount: columnCount,
                        theme: t,
                        isSelected: viewModel.selectedHabitIDs.contains(habit.uuid),
                        isSelectionMode: viewModel.isSelectionMode,
                        onToggleSelection: {
                            viewModel.toggleSelection(habit)
                        },
                        onOpenDetail: {
                            if let id = habit.id {
                                _ = id
                            }
                            selectedDetailUUID = habit.uuid
                        },
                        onEditHabit: {
                            editingHabit = habit
                        },
                        onTapDate: { date in
                            handleTapOnDate(habit: habit, date: date)
                        },
                        onMoveUp: index > 0 ? {
                            let prev = visibleHabits[index - 1]
                            viewModel.appState.reorderHabit(habit, target: .before(prev), category: prev.category)
                            viewModel.bumpRevision()
                        } : nil,
                        onMoveDown: index < visibleHabits.count - 1 ? {
                            let next = visibleHabits[index + 1]
                            viewModel.appState.reorderHabit(habit, target: .after(next), category: next.category)
                            viewModel.bumpRevision()
                        } : nil,
                        onArchive: {
                            viewModel.archive([habit])
                        },
                        onDelete: {
                            viewModel.delete([habit])
                        }
                    )
                    .id("\(habit.uuid)-\(viewModel.revision)")
                    Divider()
                        .background(t.separator)
                }
            }
        }
        .background(t.cardBackground)
    }

    private func handleTapOnDate(habit: Habit, date: LocalDate) {
        if habit.isNumerical {
            selectedEntryPopup = EntryPopupTarget(habit: habit, date: date, isNumerical: true)
        } else {
            viewModel.toggleCheckmark(habit, date: date)
        }
    }

    private func navigateToDetail(_ habit: Habit) {
        // Trigger programmatic navigation via NavigationLink selection state
        editingHabit = habit
    }
}

struct EntryPopupTarget: Identifiable {
    let id = UUID()
    let habit: Habit
    let date: LocalDate
    let isNumerical: Bool
}

struct HabitRowView: View {
    let habit: Habit
    let today: LocalDate
    let columnCount: Int
    let theme: ThemeTokens
    let isSelected: Bool
    let isSelectionMode: Bool
    let onToggleSelection: () -> Void
    let onOpenDetail: () -> Void
    let onEditHabit: () -> Void
    let onTapDate: (LocalDate) -> Void
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?
    let onArchive: () -> Void
    let onDelete: () -> Void

    private var habitColor: Color {
        theme.paletteColor(habit.color)
    }

    private var scoreToday: Double {
        habit.scores[today].value
    }

    var body: some View {
        HStack(spacing: 8) {
            if isSelectionMode {
                Button(action: onToggleSelection) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundColor(isSelected ? habitColor : theme.mediumContrastText)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
                .accessibilityIdentifier("select_\(habit.name)")
            }

            // Score ring + name: opens Habit Detail view
            NavigationLink(value: habit.uuid) {
                VStack(spacing: 6) {
                    ScoreRingView(score: scoreToday, color: habitColor, size: 46)
                    Text(habit.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.highContrastText)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(width: 76)
                }
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("habit_row_\(habit.name)")

            // Horizontally scrollable checkmark/value matrix (newest on left, matching Loop!)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(0..<columnCount, id: \.self) { offset in
                        let date = today.minus(offset)
                        let entry = habit.computedEntries.get(date)
                        Button {
                            if !isSelectionMode {
                                onTapDate(date)
                            }
                        } label: {
                            if habit.isNumerical {
                                if entry.value > 0 && entry.value != Entry.skip && entry.value != Entry.yesManual && entry.value != Entry.no && entry.value != Entry.unknown {
                                    VStack(spacing: 1) {
                                        Text(formatCompact(entry.numericValue))
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.6)
                                    }
                                    .frame(width: 36, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(habitColor))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(offset == 0 ? habitColor.opacity(0.9) : Color.clear, lineWidth: 1.5)
                                    )
                                } else {
                                    CheckmarkCellView(
                                        value: entry.value,
                                        isNumerical: false,
                                        color: habitColor,
                                        isDark: theme.isDark,
                                        isToday: offset == 0,
                                        size: 36
                                    ) {}
                                }
                            } else {
                                CheckmarkCellView(
                                    value: entry.value,
                                    isNumerical: false,
                                    color: habitColor,
                                    isDark: theme.isDark,
                                    isToday: offset == 0,
                                    size: 36
                                ) {}
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("cell_\(habit.name)_\(offset)")
                    }
                }
                .padding(.vertical, 10)
                .padding(.trailing, 12)
            }
        }
        .contextMenu {
            Button { onEditHabit() } label: {
                Label("Edit Habit", systemImage: "pencil")
            }
            if let up = onMoveUp {
                Button { up() } label: {
                    Label("Move Up", systemImage: "arrow.up")
                }
            }
            if let down = onMoveDown {
                Button { down() } label: {
                    Label("Move Down", systemImage: "arrow.down")
                }
            }
            Button { onArchive() } label: {
                Label("Archive", systemImage: "archivebox")
            }
            Button(role: .destructive) { onDelete() } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func formatCompact(_ v: Double) -> String {
        if abs(v.rounded() - v) < 0.001 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.1f", v)
    }
}
