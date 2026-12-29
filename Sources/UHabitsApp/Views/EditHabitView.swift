// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// Create or Edit Habit screen with full Loop Habit Tracker fields:
/// Name, Question, Description, Category, 20 palette colors, Boolean/Numerical type,
/// Unit, Target Type/Value, Frequency presets & custom numerator/denominator, Reminder time/day mask.
struct EditHabitView: View {
    enum Mode {
        case create
        case edit(Habit)
    }

    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    let mode: Mode

    @State private var name: String = ""
    @State private var question: String = ""
    @State private var habitDescription: String = ""
    @State private var category: String = ""
    @State private var colorIndex: Int = 8
    @State private var habitType: HabitType = .yesNo
    @State private var unit: String = ""
    @State private var targetType: NumericalHabitType = .atLeast
    @State private var targetValueText: String = "1"

    // Frequency state
    @State private var freqMode: Int = 0 // 0=Daily, 1=Every N days, 2=X times/week, 3=X times/month, 4=Custom
    @State private var customNum: Int = 1
    @State private var customDen: Int = 1
    @State private var loaded = false

    // Reminder state
    @State private var hasReminder: Bool = false
    @State private var reminderTime: Date = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var reminderDays: [Bool] = Array(repeating: true, count: 7)
    @State private var showColorSheet = false
    @State private var showFrequencySheet = false
    @State private var showReminderSheet = false

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }
    private var selectedColor: PaletteColor { PaletteColor(colorIndex) }

    var body: some View {
        let t = theme
        NavigationStack {
            Form {
                Section("Habit") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("edit_habit_name")
                    TextField("Question (optional)", text: $question)
                        .accessibilityIdentifier("edit_habit_question")
                    TextField("Description (optional)", text: $habitDescription)
                        .accessibilityIdentifier("edit_habit_description")
                    TextField("Category (optional)", text: $category)
                        .accessibilityIdentifier("edit_habit_category")
                }

                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                        ForEach(0..<PaletteColor.count, id: \.self) { idx in
                            Button {
                                colorIndex = idx
                            } label: {
                                Circle()
                                    .fill(t.paletteColor(idx))
                                    .frame(height: 36)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white, lineWidth: colorIndex == idx ? 3 : 0)
                                    )
                                    .overlay(
                                        Circle()
                                            .stroke(t.highContrastText, lineWidth: colorIndex == idx ? 1.5 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("color_\(idx)")
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Type") {
                    Picker("Habit Type", selection: $habitType) {
                        Text("Yes / No").tag(HabitType.yesNo)
                        Text("Numerical").tag(HabitType.numerical)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("edit_habit_type_picker")

                    if habitType == .numerical {
                        TextField("Unit (e.g. hours, liters)", text: $unit)
                            .accessibilityIdentifier("edit_habit_unit")
                        Picker("Target Direction", selection: $targetType) {
                            Text("At least").tag(NumericalHabitType.atLeast)
                            Text("At most").tag(NumericalHabitType.atMost)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("edit_habit_target_type")
                        HStack {
                            Text("Target Value")
                            Spacer()
                            TextField("1.0", text: $targetValueText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                                .accessibilityIdentifier("edit_habit_target_value")
                        }
                    }
                }

                Section("Frequency") {
                    Picker("Schedule", selection: $freqMode) {
                        Text("Every day").tag(0)
                        Text("Every N days").tag(1)
                        Text("Times per week").tag(2)
                        Text("Times per month").tag(3)
                        Text("Custom").tag(4)
                    }
                    .accessibilityIdentifier("edit_habit_freq_picker")

                    switch freqMode {
                    case 1:
                        Stepper("Every \(customNum) day(s)", value: $customNum, in: 1...365)
                    case 2:
                        Stepper("\(customNum) time(s) per week", value: $customNum, in: 1...6)
                    case 3:
                        Stepper("\(customNum) time(s) per month", value: $customNum, in: 1...29)
                    case 4:
                        Stepper("Numerator: \(customNum)", value: $customNum, in: 1...90)
                        Stepper("Denominator: \(customDen)", value: $customDen, in: 1...365)
                        Button("Open Frequency Presets") {
                            showFrequencySheet = true
                        }
                        .foregroundColor(selectedColor.swiftUIColor(isDark: t.isDark))
                    default:
                        Text("Repeat every day")
                            .foregroundColor(t.mediumContrastText)
                    }
                }

                Section("Reminder") {
                    Toggle("Enable Reminder", isOn: $hasReminder)
                        .accessibilityIdentifier("edit_habit_reminder_toggle")
                    if hasReminder {
                        DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Days")
                                .font(.caption)
                                .foregroundColor(t.mediumContrastText)
                            HStack(spacing: 4) {
                                ForEach(0..<7, id: \.self) { idx in
                                    let day = DayOfWeek.allCases[idx]
                                    Button {
                                        reminderDays[idx].toggle()
                                    } label: {
                                        Text(day.narrowName)
                                            .font(.caption.weight(.bold))
                                            .frame(maxWidth: .infinity, minHeight: 32)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(reminderDays[idx] ? selectedColor.swiftUIColor(isDark: t.isDark) : t.appBackground)
                                            )
                                            .foregroundColor(reminderDays[idx] ? .white : t.highContrastText)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Habit" : "New Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("edit_habit_cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveHabit() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("edit_habit_save")
                }
            }
            .onAppear { loadInitialValues() }
            .sheet(isPresented: $showColorSheet) {
                ColorPickerSheet(selectedColorIndex: $colorIndex, title: "Habit Color")
            }
            .sheet(isPresented: $showFrequencySheet) {
                FrequencyPickerSheet(numerator: $customNum, denominator: $customDen)
            }
        }
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private func loadInitialValues() {
        guard !loaded else { return }
        loaded = true
        if case .edit(let habit) = mode {
            name = habit.name
            question = habit.question
            habitDescription = habit.description
            category = habit.category
            colorIndex = habit.color.paletteIndex
            habitType = habit.type
            unit = habit.unit
            targetType = habit.targetType
            targetValueText = habit.isNumerical ? String(format: "%g", habit.targetValue) : "1"
            customNum = max(1, habit.frequency.numerator)
            customDen = max(1, habit.frequency.denominator)
            if habit.frequency.numerator == habit.frequency.denominator || (habit.frequency.numerator == 1 && habit.frequency.denominator == 1) {
                freqMode = 0
            } else if habit.frequency.numerator == 1 {
                freqMode = 1
            } else if habit.frequency.denominator == 7 {
                freqMode = 2
            } else if habit.frequency.denominator == 30 || habit.frequency.denominator == 31 {
                freqMode = 3
            } else {
                freqMode = 4
            }
            if let rem = habit.reminder {
                hasReminder = true
                reminderTime = Calendar.current.date(bySettingHour: rem.hour, minute: rem.minute, second: 0, of: Date()) ?? Date()
                reminderDays = rem.days.toArray()
            }
        } else {
            colorIndex = viewModel.preferences.getDefaultHabitColor(fallback: 8)
        }
    }

    private func computedFrequency() -> Frequency {
        switch freqMode {
        case 0:
            return .daily
        case 1:
            return Frequency(1, max(1, customNum))
        case 2:
            return Frequency(max(1, customNum), 7)
        case 3:
            let n = max(1, customNum)
            let d = n > 29 ? 31 : 30
            return Frequency(n, d)
        case 4:
            return Frequency(max(1, customNum), max(1, customDen))
        default:
            return .daily
        }
    }

    private func computedReminder() -> Reminder? {
        guard hasReminder else { return nil }
        let wl = WeekdayList(reminderDays)
        if wl.isEmpty { return nil }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        return Reminder(hour: comps.hour ?? 8, minute: comps.minute ?? 0, days: .everyDay).withDays(wl)
    }

    private func saveHabit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let freq = computedFrequency()
        let target = Double(targetValueText.replacingOccurrences(of: ",", with: ".")) ?? 1.0
        let rem = computedReminder()

        switch mode {
        case .create:
            viewModel.createHabit(
                name: trimmed,
                question: question,
                description: habitDescription,
                category: category,
                color: selectedColor,
                frequency: freq,
                type: habitType,
                unit: unit,
                targetType: targetType,
                targetValue: max(0, target),
                reminder: rem
            )
        case .edit(let habit):
            viewModel.editHabit(
                habit,
                name: trimmed,
                question: question,
                description: habitDescription,
                category: category,
                color: selectedColor,
                frequency: freq,
                type: habitType,
                unit: unit,
                targetType: targetType,
                targetValue: max(0, target),
                reminder: rem
            )
        }
        dismiss()
    }
}

private extension Reminder {
    func withDays(_ days: WeekdayList) -> Reminder {
        Reminder(hour: hour, minute: minute, days: days)
    }
}

/// Popup for entering a numerical habit value + notes for a specific date.
struct EntryEditPopupView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    let target: EntryPopupTarget

    @State private var valueText: String = ""
    @State private var notesText: String = ""
    @State private var markSkip: Bool = false
    @State private var markUnknown: Bool = false
    @State private var loaded = false

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        NavigationStack {
            Form {
                Section("Date & Habit") {
                    Text(target.habit.name)
                        .font(.headline)
                    Text(target.date.toCSVString())
                        .font(.subheadline)
                        .foregroundColor(t.mediumContrastText)
                }

                Section("Value") {
                    if target.isNumerical {
                        HStack {
                            TextField("0.0", text: $valueText)
                                .keyboardType(.decimalPad)
                                .accessibilityIdentifier("popup_numeric_value")
                            if !target.habit.unit.isEmpty {
                                Text(target.habit.unit)
                                    .foregroundColor(t.mediumContrastText)
                            }
                        }
                        Toggle("Mark as Skipped", isOn: $markSkip)
                    } else {
                        Picker("Status", selection: $valueText) {
                            Text("No").tag("0")
                            Text("Yes (Manual)").tag("2")
                            Text("Yes (Auto)").tag("1")
                            Text("Skip").tag("3")
                            Text("Unknown").tag("-1")
                        }
                        .accessibilityIdentifier("popup_status_picker")
                    }
                }

                Section("Notes") {
                    TextField("Add a note...", text: $notesText, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("popup_notes_field")
                }
            }
            .navigationTitle("Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveEntry() }
                        .accessibilityIdentifier("popup_save")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                let entry = target.habit.computedEntries.get(target.date)
                notesText = entry.notes
                if target.isNumerical {
                    if entry.value > 0 {
                        valueText = String(format: "%g", entry.numericValue)
                    } else {
                        valueText = ""
                    }
                    markSkip = (entry.value == Entry.skip)
                } else {
                    valueText = String(entry.value)
                }
            }
        }
    }

    private func saveEntry() {
        if markSkip {
            viewModel.setEntry(target.habit, date: target.date, value: Entry.skip, notes: notesText)
        } else if target.isNumerical {
            let parsed = Double(valueText.replacingOccurrences(of: ",", with: ".")) ?? 0.0
            viewModel.setNumericalValue(target.habit, date: target.date, value: max(0, parsed), notes: notesText)
        } else {
            let intVal = Int(valueText) ?? Entry.yesManual
            viewModel.setEntry(target.habit, date: target.date, value: intVal, notes: notesText)
        }
        dismiss()
    }
}

/// Sheet listing archived habits with one-tap unarchive.
struct ArchivedHabitsView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    private var archivedHabits: [Habit] {
        _ = viewModel.revision
        return viewModel.appState.habitList.allHabits().filter { $0.isArchived }
    }

    var body: some View {
        let t = theme
        NavigationStack {
            List {
                if archivedHabits.isEmpty {
                    Text("No archived habits")
                        .foregroundColor(t.mediumContrastText)
                } else {
                    ForEach(archivedHabits, id: \.uuid) { habit in
                        HStack {
                            Circle()
                                .fill(t.paletteColor(habit.color))
                                .frame(width: 12, height: 12)
                            Text(habit.name)
                            Spacer()
                            Button("Unarchive") {
                                viewModel.unarchive([habit])
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(t.accent)
                        }
                    }
                }
            }
            .navigationTitle("Archived Habits")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
