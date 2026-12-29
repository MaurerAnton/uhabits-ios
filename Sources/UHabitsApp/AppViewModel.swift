// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import SwiftUI
import UHabitsCore

/// Observable bridge wrapping `AppState` for SwiftUI views.
@MainActor
final class AppViewModel: ObservableObject {
    let appState: AppState

    @Published var revision: Int = 0
    @Published var searchQuery: String = ""
    @Published var isSearchActive: Bool = false
    @Published var isSelectionMode: Bool = false
    @Published var selectedHabitIDs: Set<String> = []
    @Published var actionMessage: String?

    init(appState: AppState? = nil) {
        let state: AppState
        if let provided = appState {
            state = provided
        } else {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--ui-test-reset") {
                let dbURL = FileManager.default.temporaryDirectory.appendingPathComponent("uhabits_uitest.db")
                try? FileManager.default.removeItem(atPath: dbURL.path)
                let storage = UserDefaultsPreferencesStorage(suiteName: "uhabits-uitest")
                storage.clear()
                let prefs = Preferences(storage: storage)
                if args.contains("--ui-test-skip-intro") {
                    prefs.isFirstRun = false
                }
                state = AppState(dbPath: dbURL.path, preferencesStorage: storage, seedIfEmpty: true)
            } else {
                state = AppState(seedIfEmpty: true)
            }
        }
        self.appState = state
        state.onChange = { [weak self] in
            Task { @MainActor in
                self?.bumpRevision()
            }
        }
    }

    func bumpRevision() {
        revision &+= 1
    }

    var preferences: Preferences { appState.preferences }
    var habitList: HabitList { appState.habitList }

    func resolvedTheme(systemColorScheme: ColorScheme) -> ThemeTokens {
        let isSystemDark = systemColorScheme == .dark
        return ThemeTokens(mode: appState.resolvedTheme(isSystemDark: isSystemDark))
    }

    var visibleHabits: [Habit] {
        _ = revision
        return appState.filteredHabits(searchQuery: isSearchActive ? searchQuery : "")
    }

    func toggleSelection(_ habit: Habit) {
        let key = habit.uuid
        if selectedHabitIDs.contains(key) {
            selectedHabitIDs.remove(key)
        } else {
            selectedHabitIDs.insert(key)
        }
        if selectedHabitIDs.isEmpty {
            isSelectionMode = false
        }
    }

    func selectedHabits() -> [Habit] {
        _ = revision
        return appState.habitList.allHabits().filter { selectedHabitIDs.contains($0.uuid) }
    }

    func exitSelectionMode() {
        isSelectionMode = false
        selectedHabitIDs.removeAll()
    }

    func showMessage(_ msg: String) {
        actionMessage = msg
    }

    func toggleCheckmark(_ habit: Habit, date: LocalDate) {
        appState.toggleCheckmark(for: habit, date: date)
        bumpRevision()
    }

    func setEntry(_ habit: Habit, date: LocalDate, value: Int, notes: String) {
        appState.setEntry(for: habit, date: date, value: value, notes: notes)
        bumpRevision()
    }

    func setNumericalValue(_ habit: Habit, date: LocalDate, value: Double, notes: String) {
        appState.setNumericalValue(for: habit, date: date, value: value, notes: notes)
        bumpRevision()
    }

    func createHabit(
        name: String,
        question: String,
        description: String,
        category: String,
        color: PaletteColor,
        frequency: Frequency,
        type: HabitType,
        unit: String,
        targetType: NumericalHabitType,
        targetValue: Double,
        reminder: Reminder?
    ) {
        let created = appState.createHabit(
            name: name,
            question: question,
            description: description,
            category: category,
            color: color,
            frequency: frequency,
            type: type,
            unit: unit,
            targetType: targetType,
            targetValue: targetValue,
            reminder: reminder
        )
        bumpRevision()
        showMessage("Created \"\(created.name)\"")
    }

    func editHabit(
        _ habit: Habit,
        name: String,
        question: String,
        description: String,
        category: String,
        color: PaletteColor,
        frequency: Frequency,
        type: HabitType,
        unit: String,
        targetType: NumericalHabitType,
        targetValue: Double,
        reminder: Reminder?
    ) {
        appState.editHabit(
            habit,
            name: name,
            question: question,
            description: description,
            category: category,
            color: color,
            frequency: frequency,
            type: type,
            unit: unit,
            targetType: targetType,
            targetValue: targetValue,
            reminder: reminder
        )
        bumpRevision()
    }

    func archive(_ habits: [Habit]) {
        appState.archiveHabits(habits)
        exitSelectionMode()
        bumpRevision()
        showMessage("Archived \(habits.count) habit(s)")
    }

    func unarchive(_ habits: [Habit]) {
        appState.unarchiveHabits(habits)
        exitSelectionMode()
        bumpRevision()
        showMessage("Unarchived \(habits.count) habit(s)")
    }

    func delete(_ habits: [Habit]) {
        appState.deleteHabits(habits)
        exitSelectionMode()
        bumpRevision()
        showMessage("Deleted \(habits.count) habit(s)")
    }

    func changeColor(_ habits: [Habit], to color: PaletteColor) {
        appState.changeColor(habits: habits, to: color)
        bumpRevision()
    }

    func applyOrderPreferences() {
        appState.habitList.primaryOrder = preferences.defaultPrimaryOrder
        appState.habitList.secondaryOrder = preferences.defaultSecondaryOrder
        bumpRevision()
    }

    func applyFirstWeekdayPreference() {
        DateContext.setFirstWeekday(preferences.firstWeekday)
        for h in appState.habitList.getFiltered(.all).allHabits() {
            h.recompute()
        }
        bumpRevision()
    }

    func reloadAll() {
        bumpRevision()
    }
}
