// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UHabitsCore

/// 20-swatch Loop Habit Tracker color picker matching `ColorPickerDialog` and `ColorPickerPalette`.
struct ColorPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @Binding var selectedColorIndex: Int
    var title: String = "Choose Color"

    private var theme: ThemeTokens { ThemeTokens(mode: systemColorScheme == .dark ? .dark : .light) }

    var body: some View {
        let t = theme
        let swatches = ColorPickerEngine.swatches(selectedIndex: selectedColorIndex, isDark: t.isDark)
        NavigationStack {
            VStack(spacing: 16) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                    ForEach(swatches, id: \.paletteIndex) { swatch in
                        Button {
                            selectedColorIndex = swatch.paletteIndex
                            dismiss()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(t.paletteColor(swatch.paletteIndex))
                                    .frame(width: 52, height: 52)
                                if swatch.isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 20, weight: .bold))
                                        .foregroundColor(swatch.color.isBright ? .black : .white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("swatch_\(swatch.paletteIndex)")
                    }
                }
                .padding(20)
                Spacer()
            }
            .background(t.appBackground.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

/// Frequency picker matching `FrequencyPickerDialog` with presets and custom numerator/denominator.
struct FrequencyPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @Binding var numerator: Int
    @Binding var denominator: Int

    private var theme: ThemeTokens { ThemeTokens(mode: systemColorScheme == .dark ? .dark : .light) }
    private var currentFreq: Frequency { FrequencyPresets.validate(numerator: numerator, denominator: denominator) }

    var body: some View {
        let t = theme
        NavigationStack {
            Form {
                Section("Summary") {
                    Text(currentFreq.formattedDescription())
                        .font(.headline)
                        .foregroundColor(t.highContrastText)
                        .accessibilityIdentifier("freq_picker_summary")
                }
                Section("Common Schedules") {
                    ForEach(FrequencyPresets.defaults, id: \.title) { preset in
                        Button {
                            numerator = preset.frequency.numerator
                            denominator = preset.frequency.denominator
                            dismiss()
                        } label: {
                            HStack {
                                Text(preset.title)
                                    .foregroundColor(t.highContrastText)
                                Spacer()
                                Text("\(preset.frequency.numerator)/\(preset.frequency.denominator)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(t.mediumContrastText)
                                if preset.frequency == currentFreq {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(t.accent)
                                }
                            }
                        }
                    }
                }
                Section("Custom Ratio") {
                    Stepper("Times: \(numerator)", value: $numerator, in: 1...60)
                    Stepper("Period (days): \(denominator)", value: $denominator, in: max(1, numerator)...365)
                }
            }
            .navigationTitle("Frequency")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("freq_picker_done")
                }
            }
        }
    }
}

/// Reminder weekday + time picker matching `WeekdayPickerDialog` and time picker.
struct ReminderPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme
    @State private var time: Date
    @Binding var packedDays: Int

    init(time: Date, packedDays: Binding<Int>) {
        _time = State(initialValue: time)
        _packedDays = packedDays
    }

    private var theme: ThemeTokens { ThemeTokens(mode: systemColorScheme == .dark ? .dark : .light) }

    var body: some View {
        let t = theme
        let list = WeekdayList(packedList: packedDays)
        NavigationStack {
            Form {
                Section("Time") {
                    DatePicker("Reminder Time", selection: $time, displayedComponents: .hourAndMinute)
                }
                Section("Quick Presets") {
                    HStack(spacing: 8) {
                        Button("Every Day") { packedDays = WeekdayPickerLogic.selectAllWeekdays() }
                            .buttonStyle(.bordered)
                        Button("Weekdays") { packedDays = WeekdayPickerLogic.selectWeekdaysOnly() }
                            .buttonStyle(.bordered)
                        Button("Weekend") { packedDays = WeekdayPickerLogic.selectWeekendOnly() }
                            .buttonStyle(.bordered)
                    }
                }
                Section("Days") {
                    ForEach(DayOfWeek.allCases, id: \.self) { day in
                        Button {
                            packedDays = WeekdayPickerLogic.toggleDay(packedDays, weekday: day)
                        } label: {
                            HStack {
                                Text(day.fullName)
                                    .foregroundColor(t.highContrastText)
                                Spacer()
                                Image(systemName: list.contains(day) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(list.contains(day) ? t.accent : t.mediumContrastText)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("reminder_picker_done")
                }
            }
        }
    }
}

/// History range bulk editor sheet matching `HistoryEditorDialog`: mark a date range Yes/No/Skip/Clear.
struct HistoryEditorSheet: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    let habit: Habit
    @State private var fromDate: Date
    @State private var toDate: Date
    @State private var selectedValue: Int = Entry.yesManual

    init(habit: Habit) {
        self.habit = habit
        let today = DateContext.getToday()
        _fromDate = State(initialValue: today.minus(6).toUTCDate())
        _toDate = State(initialValue: today.toUTCDate())
    }

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        let fromLD = LocalDate.fromDateUTC(fromDate)
        let toLD = LocalDate.fromDateUTC(toDate)
        let range = BatchEntryOperations.DateRange(from: fromLD, to: toLD)
        let summary = BatchEntryOperations.summarizeRange(habit: habit, range: range)

        NavigationStack {
            Form {
                Section("Date Range (\(range.dayCount) days)") {
                    DatePicker("From", selection: $fromDate, displayedComponents: .date)
                    DatePicker("To", selection: $toDate, displayedComponents: .date)
                    HStack {
                        Text("Completed")
                        Spacer()
                        Text("\(summary.alreadyManualCount)/\(summary.totalDays)")
                            .foregroundColor(t.mediumContrastText)
                    }
                }
                Section("Mark Range As") {
                    Picker("Status", selection: $selectedValue) {
                        Text("Yes (Completed)").tag(Entry.yesManual)
                        Text("No").tag(Entry.no)
                        Text("Skip").tag(Entry.skip)
                        Text("Unknown / Clear").tag(Entry.unknown)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Edit History Range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if selectedValue == Entry.unknown {
                            _ = BatchEntryOperations.clear(
                                habit: habit,
                                range: range,
                                commandRunner: viewModel.appState.commandRunner,
                                habitList: viewModel.appState.habitList
                            )
                        } else {
                            _ = BatchEntryOperations.fill(
                                habit: habit,
                                range: range,
                                value: selectedValue,
                                commandRunner: viewModel.appState.commandRunner,
                                habitList: viewModel.appState.habitList
                            )
                        }
                        viewModel.bumpRevision()
                        dismiss()
                    }
                    .accessibilityIdentifier("history_editor_apply")
                }
            }
        }
    }
}
