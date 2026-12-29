// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import UniformTypeIdentifiers
import UHabitsCore

/// Settings screen matching Loop Habit Tracker's Preferences:
/// Appearance/Theme, Ordering, Checkmark Display, Skip & Question Marks,
/// Reminder Notifications, Data Export (SQLite .db & CSV .zip) & Import, About & License.
struct SettingsView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    @State private var showImportPicker = false
    @State private var showAbout = false
    @State private var exportURLs: [URL] = []
    @State private var errorMessage: String?
    @State private var tick = 0

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        _ = tick
        return NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: Binding(
                        get: { viewModel.preferences.appTheme },
                        set: { newTheme in
                            viewModel.preferences.appTheme = newTheme
                            tick += 1
                            viewModel.bumpRevision()
                        }
                    )) {
                        ForEach(AppTheme.allCases, id: \.self) { th in
                            Text(th.displayName).tag(th)
                        }
                    }
                    .accessibilityIdentifier("settings_theme_picker")

                    Toggle("Pure Black (AMOLED)", isOn: Binding(
                        get: { viewModel.preferences.isPureBlackEnabled },
                        set: {
                            viewModel.preferences.isPureBlackEnabled = $0
                            if $0 && viewModel.preferences.appTheme != .pureBlack {
                                viewModel.preferences.appTheme = .pureBlack
                            }
                            tick += 1
                        }
                    ))
                }

                Section("Habits List") {
                    Picker("Sort Order", selection: Binding(
                        get: { viewModel.preferences.defaultPrimaryOrder },
                        set: { order in
                            viewModel.preferences.defaultPrimaryOrder = order
                            viewModel.applyOrderPreferences()
                            tick += 1
                        }
                    )) {
                        ForEach(HabitOrder.allCases, id: \.self) { order in
                            Text(order.shortDisplayName).tag(order)
                        }
                    }
                    .accessibilityIdentifier("settings_order_picker")

                    Picker("First Day of Week", selection: Binding(
                        get: { viewModel.preferences.firstWeekday },
                        set: { day in
                            viewModel.preferences.setFirstWeekday(day)
                            viewModel.applyFirstWeekdayPreference()
                            tick += 1
                        }
                    )) {
                        ForEach(DayOfWeek.allCases, id: \.self) { day in
                            Text(day.fullName).tag(day)
                        }
                    }
                    .accessibilityIdentifier("settings_first_weekday_picker")

                    Toggle("Show Archived Habits", isOn: Binding(
                        get: { viewModel.preferences.showArchived },
                        set: {
                            viewModel.preferences.showArchived = $0
                            viewModel.bumpRevision()
                            tick += 1
                        }
                    ))
                    Toggle("Show Completed Habits", isOn: Binding(
                        get: { viewModel.preferences.showCompleted },
                        set: {
                            viewModel.preferences.showCompleted = $0
                            viewModel.bumpRevision()
                            tick += 1
                        }
                    ))
                }

                Section("Checkmarks") {
                    Toggle("Short Toggle (Tap cycles checkmark)", isOn: Binding(
                        get: { viewModel.preferences.isShortToggleEnabled },
                        set: {
                            viewModel.preferences.isShortToggleEnabled = $0
                            tick += 1
                        }
                    ))
                    .accessibilityIdentifier("settings_short_toggle")

                    Toggle("Reverse Checkmark Order", isOn: Binding(
                        get: { viewModel.preferences.isCheckmarkSequenceReversed },
                        set: {
                            viewModel.preferences.isCheckmarkSequenceReversed = $0
                            viewModel.bumpRevision()
                            tick += 1
                        }
                    ))

                    Toggle("Enable Skip Button", isOn: Binding(
                        get: { viewModel.preferences.isSkipEnabled },
                        set: {
                            viewModel.preferences.isSkipEnabled = $0
                            tick += 1
                        }
                    ))
                    .accessibilityIdentifier("settings_skip_enabled")

                    Toggle("Enable Question Marks (Unknown)", isOn: Binding(
                        get: { viewModel.preferences.areQuestionMarksEnabled },
                        set: {
                            viewModel.preferences.areQuestionMarksEnabled = $0
                            tick += 1
                        }
                    ))

                    Toggle("Midnight Delay (3h)", isOn: Binding(
                        get: { viewModel.preferences.isMidnightDelayEnabled },
                        set: {
                            viewModel.preferences.isMidnightDelayEnabled = $0
                            tick += 1
                        }
                    ))
                }

                Section("Reminders") {
                    Button {
                        if let scheduler = viewModel.appState.reminderScheduler as? UserNotificationReminderScheduler {
                            scheduler.requestAuthorizationIfNeeded { _ in }
                        }
                        viewModel.showMessage("Reminders synced")
                    } label: {
                        Label("Request & Sync Notification Permissions", systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("settings_sync_reminders")
                }

                Section("Data & Backup") {
                    Button {
                        exportDatabaseBackup()
                    } label: {
                        Label("Export Full Backup (.db)", systemImage: "externaldrive")
                    }
                    .accessibilityIdentifier("settings_export_db")

                    Button {
                        exportCSV()
                    } label: {
                        Label("Export CSV Archive (.zip)", systemImage: "doc.zipper")
                    }
                    .accessibilityIdentifier("settings_export_csv")

                    Button {
                        exportICS()
                    } label: {
                        Label("Export Calendar (.ics)", systemImage: "calendar.badge.plus")
                    }
                    .accessibilityIdentifier("settings_export_ics")

                    Button {
                        exportJSON()
                    } label: {
                        Label("Export JSON Backup (.json)", systemImage: "curlybraces")
                    }
                    .accessibilityIdentifier("settings_export_json")

                    Button {
                        showImportPicker = true
                    } label: {
                        Label("Import LoopDB / Rewire / Tickmate / HabitBull", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("settings_import_data")

                    if !exportURLs.isEmpty {
                        ForEach(exportURLs, id: \.self) { url in
                            ShareLink(item: url) {
                                Label("Share \(url.lastPathComponent)", systemImage: "square.and.arrow.up")
                            }
                        }
                    }

                    if let err = errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }

                Section("About") {
                    Button {
                        showAbout = true
                    } label: {
                        Label("About Loop Habit Tracker & GPLv3 License", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("settings_about")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("settings_done")
                }
            }
            .sheet(isPresented: $showAbout) {
                AboutView()
                    .environmentObject(viewModel)
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
        }
    }

    private func exportDatabaseBackup() {
        errorMessage = nil
        if let url = viewModel.appState.exportDatabaseBackup() {
            exportURLs = [url]
            viewModel.showMessage("Backup exported: \(url.lastPathComponent)")
        } else {
            errorMessage = "Could not create database backup."
        }
    }

    private func exportCSV() {
        errorMessage = nil
        let data = viewModel.appState.exportCSVArchive()
        let filename = "Loop Habits CSV \(DateContext.getToday().toCSVString()).zip"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            exportURLs = [url]
            viewModel.showMessage("CSV archive exported: \(filename)")
        } catch {
            errorMessage = "CSV export error: \(error.localizedDescription)"
        }
    }

    private func exportICS() {
        errorMessage = nil
        let habits = viewModel.appState.habitList.allHabits()
        let ics = ICSCalendarExporter.exportICS(habits: habits)
        let filename = "Loop Habits \(DateContext.getToday().toCSVString()).ics"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try Data(ics.utf8).write(to: url, options: .atomic)
            exportURLs = [url]
            viewModel.showMessage("Calendar exported: \(filename)")
        } catch {
            errorMessage = "ICS export error: \(error.localizedDescription)"
        }
    }

    private func exportJSON() {
        errorMessage = nil
        do {
            let data = try JSONArchiveCodec.encode(habitList: viewModel.appState.habitList)
            let filename = "Loop Habits Backup \(DateContext.getToday().toCSVString()).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try data.write(to: url, options: .atomic)
            exportURLs = [url]
            viewModel.showMessage("JSON backup exported")
        } catch {
            errorMessage = "JSON export error: \(error.localizedDescription)"
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if viewModel.appState.importFile(at: url) {
                viewModel.showMessage("Imported \(url.lastPathComponent)")
            } else {
                errorMessage = "Unrecognized file format."
            }
        case .failure(let error):
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }
}

/// About & FAQ & GPLv3 License screen.
struct AboutView: View {
    @EnvironmentObject var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ThemeTokens { viewModel.resolvedTheme(systemColorScheme: systemColorScheme) }

    var body: some View {
        let t = theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 44))
                            .foregroundColor(t.accent)
                        VStack(alignment: .leading) {
                            Text("Loop Habit Tracker")
                                .font(.title2.weight(.bold))
                                .foregroundColor(t.highContrastText)
                            Text("Native iOS Port v1.0.0")
                                .font(.subheadline)
                                .foregroundColor(t.mediumContrastText)
                        }
                    }

                    aboutSection(
                        title: "About",
                        body: "Loop Habit Tracker helps you create and maintain good habits using scientific habit strength scoring, streak tracking, detailed charts, flexible schedules, and reminders. This native iOS version is a faithful Swift/SwiftUI port of the open-source upstream project iSoron/uhabits."
                    )

                    aboutSection(
                        title: "Frequently Asked Questions",
                        body: """
                        Q: How is the habit score calculated?
                        A: Loop uses an exponential moving average: multiplier = 0.5^(sqrt(frequency)/13.0). Each day's score blends the previous score and completion percentage.

                        Q: What does YES_AUTO mean?
                        A: For non-daily habits (such as 3 times per week), days when you were not expected to complete the habit are marked YES_AUTO so they preserve streaks and do not penalize your score.

                        Q: What does SKIP do?
                        A: Skipping a day tells Loop that the habit was not applicable that day. Skipped days do not break a numerical streak and are excluded from the rolling score window.

                        Q: Can I import my Android Loop Habit Tracker data?
                        A: Yes! Export uhabits.db from Android Loop and import it in Settings -> Import Data. LoopDB, Rewire, Tickmate, and HabitBull formats are supported.
                        """
                    )

                    aboutSection(
                        title: "Credits & License",
                        body: """
                        Upstream Project: iSoron/uhabits (https://github.com/iSoron/uhabits)
                        Upstream Author: Alinson S. Xavier and Loop Habit Tracker contributors
                        Ported Commit: 82c1ff287a8ac05321bfa95b61399fa8a2d1da5b
                        Original License: GNU GPL v3.0 or later (GPL-3.0-or-later)
                        Target License: GNU General Public License v3.0 only (GPL-3.0-only)

                        iOS Port: Anton Maurer (https://github.com/MaurerAnton/uhabits-ios)

                        This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 3 only. It is distributed WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
                        """
                    )
                }
                .padding(16)
            }
            .background(t.appBackground.ignoresSafeArea())
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("about_done")
                }
            }
        }
    }

    private func aboutSection(title: String, body: String) -> some View {
        let t = theme
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundColor(t.highContrastText)
            Text(body)
                .font(.subheadline)
                .foregroundColor(t.mediumContrastText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(t.cardBackground))
    }
}
