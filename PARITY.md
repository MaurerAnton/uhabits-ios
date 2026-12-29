<!-- SPDX-License-Identifier: GPL-3.0-only -->
# Loop Habit Tracker iOS — Upstream Parity Mapping

This document maps the upstream Android/Kotlin/Multiplatform implementation of **Loop Habit Tracker** (`iSoron/uhabits`, commit `82c1ff287a8ac05321bfa95b61399fa8a2d1da5b`) to the native Swift/SwiftUI iOS port in this repository.

> **Note:** Line counts below are approximate; authoritative totals are verified by `tools/tidy.py --upstream-loc 31123 --min-ratio 0.65` in CI.

---

## 1. Domain Models & Algorithms (`uhabits-core/models/`)

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `org.isoron.platform.time.Dates.kt` (`LocalDate`, `DayOfWeek`, `TruncateField`, `countWeekdayOccurrencesInMonth`) | `Sources/UHabitsCore/Models/LocalDate.swift` | Exact `daysSince2000` UTC day-index arithmetic, leap year handling, negative offsets before 2000, `unixTime` (`EPOCH_2000_MILLIS = 946684800000`), `startOfWeek`, `startOfMonth`, `startOfQuarter`, `startOfYear`, `DateContext` static today/firstWeekday overrides. |
| `org.isoron.uhabits.core.models.Entry.kt` | `Sources/UHabitsCore/Models/Entry.swift` | Exact values (`SKIP=3`, `YES_MANUAL=2`, `YES_AUTO=1`, `NO=0`, `UNKNOWN=-1`), `formattedValue`, `nextToggleValue` state machine respecting skip & question-mark toggles. |
| `org.isoron.uhabits.core.models.EntryList.kt` | `Sources/UHabitsCore/Models/EntryList.swift` | `recomputeFrom` (boolean interval auto-fill + numerical densify), `recomputeCompletion` per-period target evaluation with skipped-day reduction, `buildIntervals`, `snapIntervalsTogether`, `buildEntriesFromInterval`, `computeWeekdayFrequency`, `groupedSum`, `countSkippedDays`. |
| `org.isoron.uhabits.core.models.Frequency.kt` | `Sources/UHabitsCore/Models/Frequency.swift` | Exact normalization (`numerator == denominator -> 1/1`), `toDouble`, presets (`DAILY`, `TWO_TIMES_PER_WEEK`, `THREE_TIMES_PER_WEEK`, `WEEKLY`), formatted schedule strings. |
| `org.isoron.uhabits.core.models.Habit.kt` & `HabitType.kt` & `NumericalHabitType.kt` | `Sources/UHabitsCore/Models/Habit.swift` | All fields (`name`, `description`, `question`, `category`, `color`, `frequency`, `isArchived`, `position`, `reminder`, `targetType`, `targetValue`, `type`, `unit`, `uuid`), `recompute()` pipeline, `copyFrom`, `snapshot`, numerical `×1000` fixed-point storage. |
| `org.isoron.uhabits.core.models.HabitList.kt` & `memory/MemoryHabitList.kt` | `Sources/UHabitsCore/Models/HabitList.swift` | `HabitList` protocol, `MemoryHabitList`, category-first sorting, all 9 `HabitOrder` values (`BY_NAME_ASC/DESC`, `BY_COLOR_ASC/DESC`, `BY_SCORE_ASC/DESC`, `BY_STATUS_ASC/DESC`, `BY_POSITION`), `reorder`, `moveBefore`, `moveAfter`, `writeCSV`. |
| `org.isoron.uhabits.core.models.HabitMatcher.kt` | `Sources/UHabitsCore/Models/HabitMatcher.swift` | `isArchivedAllowed`, `isReminderRequired`, `isCompletedAllowed`, `isEnteredAllowed`, case-insensitive search across `name`, `question`, `description`. |
| `org.isoron.uhabits.core.models.PaletteColor.kt` | `Sources/UHabitsCore/Models/PaletteColor.swift` | All 20 Loop palette colors for CSV, Light theme, Dark theme, and Widget theme. |
| `org.isoron.uhabits.core.models.Reminder.kt` | `Sources/UHabitsCore/Models/Reminder.swift` | Hour, minute, packed `WeekdayList`, calendar weekday mapping. |
| `org.isoron.uhabits.core.models.Score.kt` & `ScoreList.kt` | `Sources/UHabitsCore/Models/Score.swift`, `ScoreList.swift` | **Exact** `0.5^(sqrt(freq)/13.0)` EMA formula, rolling window with `SKIP` exclusion, non-daily boolean doubling (`num*=2, den*=2`), numerical `AT_LEAST` & `AT_MOST` target ratios, zero-target safety, bit-for-bit parity with upstream `ScoreTest` & `ScoreListTest`. |
| `org.isoron.uhabits.core.models.Streak.kt` & `StreakList.kt` | `Sources/UHabitsCore/Models/Streak.swift` | `compareLonger`, `compareNewer`, `getBest(limit)`, `SKIP` streak preservation for numerical habits. |
| `org.isoron.uhabits.core.models.WeekdayList.kt` | `Sources/UHabitsCore/Models/WeekdayList.swift` | 7-bit packed int/array conversion, `EVERY_DAY = 127`, exact `toString` format. |
| `org.isoron.uhabits.core.models.ModelObservable.kt` | `Sources/UHabitsCore/Models/Habit.swift` | Listener notification mechanism. |

---

## 2. SQLite3 Database & Migrations (`uhabits-core/database/`, `platform/io/`)

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `org.isoron.platform.io.Database.kt` / `JavaDatabase.kt` | `Sources/UHabitsCore/Database/SQLiteDatabase.swift` | Native SQLite3 C API wrapper (`import SQLite3`), prepared statements, transactions, `PRAGMA user_version`, `SQLParser` comment/quote-aware statement splitter, embedded Loop migrations `09.sql` through `26.sql`, full v26 `Habits` & `Repetitions` schema. |
| `org.isoron.uhabits.core.database.HabitRepository.kt` | `Sources/UHabitsCore/Database/HabitRepository.swift` | `HabitData` struct and exact SQL `SELECT`/`INSERT`/`UPDATE`/`DELETE` queries. |
| `org.isoron.uhabits.core.database.EntryRepository.kt` | `Sources/UHabitsCore/Database/EntryRepository.swift` | `EntryData` struct and exact `Repetitions` SQL operations. |
| `org.isoron.uhabits.core.models.sqlite.SQLiteHabitList.kt` & `SQLiteEntryList.kt` | `Sources/UHabitsCore/Models/SQLiteHabitList.swift` | Full persistent `HabitList` & `EntryList` implementations with `reload()`, `repair()`, position rebuilding, and entry persistence. |
| `uhabits-core/Constants.kt` | `Sources/UHabitsCore/Database/SQLiteDatabase.swift` | `DATABASE_FILENAME = "uhabits.db"`, `DATABASE_VERSION = 26`. |
| `uhabits-android/src/main/.../AutoBackup.kt` & `ExportDBTask.kt` | `Sources/UHabitsCore/IO/BackupAndTasks.swift` | Daily `.db` backup, 30-day retention rotation, consolidated ZIP export, `ExportDBTask`, `ImportDataTask`. |
| Android `ColorUtils` / `ColorPickerDialog` / `SimpleMonthAdapter` / `TimePickerDialog` | `Sources/UHabitsCore/UI/ColorAndDateTimePickers.swift` | RGB/HSV conversion, WCAG luminance & contrast, nearest palette matching, month calendar grid, year pager, 12h/24h radial clock math. |

---

## 3. Importers & Exporters (`uhabits-core/io/`, `uhabits-core/tasks/`)

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `org.isoron.platform.io.Strings.kt` (`csvLine`, `parseCsvLine`) & `Zip.kt` | `Sources/UHabitsCore/IO/CSVCodec.swift`, `ZipCodec.swift` | RFC 4180 CSV codec + pure Swift ZIP writer/reader with CRC32 and Compression DEFLATE. |
| `org.isoron.uhabits.core.io.HabitsCSVExporter.kt` | `Sources/UHabitsCore/IO/HabitsCSVExporter.swift` | `Habits.csv`, `Scores.csv`, `Checkmarks.csv`, per-habit `<NNN> <Name>/Scores.csv` & `Checkmarks.csv` inside ZIP. |
| `org.isoron.uhabits.core.io.LoopDBImporter.kt` | `Sources/UHabitsCore/IO/Importers.swift` | Full Loop `.db` import, automatic migration to v26, UUID dedup, entry import & recompute. |
| `org.isoron.uhabits.core.io.RewireDBImporter.kt` | `Sources/UHabitsCore/IO/Importers.swift` | Rewire `habits`, `checkins`, `reminders` SQLite import (schedules 0/1/2, 7-bit weekday mask). |
| `org.isoron.uhabits.core.io.TickmateDBImporter.kt` | `Sources/UHabitsCore/IO/Importers.swift` | Tickmate `tracks`, `groups`, `track2groups`, `ticks` SQLite import (0-indexed months). |
| `org.isoron.uhabits.core.io.HabitBullCSVImporter.kt` | `Sources/UHabitsCore/IO/Importers.swift` | HabitBull CSV import (dash & slash date parsing, boolean + numerical scaling `×1000`). |
| `org.isoron.uhabits.core.io.GenericImporter.kt` | `Sources/UHabitsCore/IO/Importers.swift` | Delegating importer across all supported formats. |
| `org.isoron.uhabits.core.tasks.ExportCSVTask.kt` | `Sources/UHabitsCore/Tasks/Tasks.swift` | `ExportCSVTask`, `TaskRunner`, `ExportCSVListener`. |
| *(Extended for iOS portability)* | `Sources/UHabitsCore/IO/LoopCSVArchiveImporter.swift`, `LoopXMLCodec.swift`, `ArchiveConversionEngine.swift`, `HabitArchiveValidator.swift`, `DataPortabilityService.swift`, `CSVMultiHabitParser.swift`, `ICSCalendarExporter.swift` | CSV ZIP round-trip importer, XML backup round-trip, Canonical JSON backup, iCalendar `.ics` exporter, pre-flight archive validation, multi-habit matrix parser. |

---

## 4. Commands & Undo (`uhabits-core/commands/`)

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `Command.kt` & `CommandRunner.kt` | `Sources/UHabitsCore/Commands/Command.swift` | `Command` protocol, `CommandRunner` with listener tokens and undo stack. |
| `CreateHabitCommand`, `EditHabitCommand`, `DeleteHabitsCommand`, `ArchiveHabitsCommand`, `UnarchiveHabitsCommand`, `ChangeHabitColorCommand`, `ChangeHabitCategoryCommand`, `RenameCategoryCommand`, `ReorderHabitCommand`, `CreateRepetitionCommand` | `Sources/UHabitsCore/Commands/Commands.swift` | All 10 commands implemented with full recompute/resort/persistence semantics. |

---

## 5. Preferences, Reminders, Widgets & Intents

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `uhabits-core/preferences/Preferences.kt`, `MemoryStorage.kt`, `WidgetPreferences.kt` | `Sources/UHabitsCore/Preferences/Preferences.swift`, `Sources/UHabitsCore/Widgets/WidgetSnapshotEngine.swift` | All preference keys (`pref_theme`, `pref_pure_black`, `pref_short_toggle`, `pref_skip_enabled`, `pref_unknown_enabled`, `pref_checkmark_reverse_order`, `pref_first_weekday`, `pref_score_view_interval`, `pref_bar_card_*`, `pref_midnight_delay`, `pref_sticky_notifications`, etc.) + listener events + `MemoryPreferencesStorage` & `UserDefaultsPreferencesStorage`. |
| `uhabits-core/reminders/ReminderScheduler.kt` | `Sources/UHabitsCore/Reminders/ReminderScheduler.swift`, `ReminderRecurrenceEngine.swift` | `ReminderScheduler` protocol, `MemoryReminderScheduler`, `UserNotificationReminderScheduler` backed by `UNUserNotificationCenter` with `DONE` and `SNOOZE` notification actions, recurrence agenda, quiet hours, `ReminderSyncManager`. |
| `uhabits-core/ui/widgets/WidgetBehavior.kt` & Android widget providers (`ListWidget`, `ScoreWidget`, `HistoryWidget`, `TargetWidget`) | `Sources/UHabitsCore/Widgets/WidgetBehavior.swift`, `WidgetProviders.swift` | Widget status calculators, JSON snapshots, all 4 widget models, `WidgetUpdateScheduler`. |
| `uhabits-android/.../IntentParser.kt` & `IntentFactory.kt` | `Sources/UHabitsCore/Intents/IntentParser.swift` | Deep link URI parser/executor (`uhabits://view/add/toggle/edit/list/settings`) + scheduled intents. |
| `uhabits-android/.../ReminderController.kt` & `NotificationTray` | `Sources/UHabitsCore/Events/AppEventBus.swift` | Notification tray items, action dispatch (`DONE`/`SNOOZE`/`TOGGLE`/`DISMISS`), snooze tracker, `AppEventBus`. |

---

## 6. UI Presenters, Charts, Behaviors & Screens

| Upstream Kotlin File | Swift Counterpart | Parity Notes |
|---|---|---|
| `HistoryChart.kt` | `Sources/UHabitsCore/Widgets/WidgetBehavior.swift` (`HistoryChartLayout`), `Sources/UHabitsApp/Views/HabitDetailView.swift` (`HistoryHeatmapCanvasView`) | Exact square size, column calculation, header month/year overflow, weekday labels, hit-testing, Canvas heatmap with notes dot. |
| `BarChart.kt` | `Sources/UHabitsCore/UI/ThemesAndCanvas.swift` (`BarChartLayout`), `LoopCanvasChartViews.swift` (`LoopBarChartCanvas`) | Exact bar widths, margins, gridlines, rounded bars, axis labels. |
| `Themes.kt` & `ThemeSwitcher.kt` | `Sources/UHabitsCore/UI/ThemesAndCanvas.swift` (`ThemePalette`), `Sources/UHabitsApp/Theme.swift` | Light, Dark, Pure Black (AMOLED), Widget palettes with exact ARGB hex codes. |
| `Ring.kt`, `CheckmarkButton.kt`, `HabitListHeader.kt`, `HistoryChart.kt` | `RingGeometry`, `CheckmarkButtonStyle`, `HabitListHeaderLayout`, `CheckmarkPanelModel`, `ScoreChartLayout`, `FrequencyBubbleLayout`, `StreakChartLayout`, `ScrollableChartController`, `TargetChartLayout` | Pure-Swift UI layout geometry engines mirrored in Canvas views. |
| `ListHabitsBehavior.kt`, `ListHabitsMenuBehavior.kt`, `ListHabitsSelectionMenuBehavior.kt` | `Sources/UHabitsCore/UI/ListHabitsBehaviors.swift` | Full list tap, edit, history range fill, hide/show archived & completed, primary/secondary sort, batch archive/unarchive/delete/recolor/category. |
| `HintList.kt`, `HintPresenter.kt` | `Sources/UHabitsCore/UI/ListHabitsBehaviors.swift` | First-run hint rotation persisted via `Preferences`. |
| `ShowHabit.kt`, `ShowHabitMenuPresenter.kt`, `OverviewCard`, `ScoreCard`, `BarCard`, `StreakCard`, `HistoryCard`, `TargetCard`, `FrequencyCard`, `NotesCard`, `SubtitleCard` | `Sources/UHabitsCore/ViewModels/Presenters.swift`, `ShowHabitBehaviors.swift`, `HabitDetailViewModel.swift` | All 9 detail cards' state builders, tap/long-press rules, deterministic Gaussian random data generator (`onRandomize`). |
| `MidnightTimer.kt` | `Sources/UHabitsCore/Tasks/Tasks.swift` | Day rollover detection with 3-hour midnight delay. |
| `IntroActivity.kt` | `Sources/UHabitsCore/Models/IntroAndTemplates.swift`, `Sources/UHabitsApp/Views/IntroAndTemplatesView.swift` | 4-step onboarding flow + starter templates. |
| `ListHabitsActivity`, `EditHabitActivity`, `ShowHabitActivity`, `SettingsActivity`, `AboutActivity` | `Sources/UHabitsApp/Views/MainHabitsListView.swift`, `EditHabitView.swift`, `HabitDetailView.swift`, `SettingsAndAboutViews.swift`, `DialogsAndPickersViews.swift`, `YearlyActivityAndInsightsViews.swift`, `AnalyticsDashboardView.swift` | Complete native SwiftUI + Charts + Canvas UI with accessibility identifiers. |

---

## 7. Upstream Unit Test Parity (`uhabits-core/src/commonTest`, `jvmTest`)

| Upstream Test Suite | Swift Test Counterpart | Notes |
|---|---|---|
| `DatesTest` | `Tests/UHabitsTests/LocalDateAndCoreTests.swift` | Pre-2000 dates, day-of-week, unixTime, weekday sequence, month occurrence counts, startOfWeek. |
| `WeekdayListTest`, `EntryTest` | `LocalDateAndCoreTests.swift` | Bitmask round-trip, toggle state machine, PaletteColor, Frequency. |
| `ScoreTest` | `Tests/UHabitsTests/ScoreAndStreakTests.swift` | Exact daily & non-daily EMA score constants (`1e-6` tolerance). |
| `YesNoScoreListTest`, `NumericalAtLeast/AtMostScoreListTest` | `ScoreAndStreakTests.swift` | Exact 23-point score sequences for boolean, skip, numerical AT_LEAST, numerical AT_MOST with skip. |
| `StreakListTest` | `ScoreAndStreakTests.swift` | Best streaks ordering, unknown breaks, numerical SKIP preservation. |
| `EntryListTest` | `Tests/UHabitsTests/EntryListAndHabitTests.swift` | Boolean auto-fill, numerical daily/weekly completion, groupedSum (numerical & boolean), intervals, snapIntervals, weekday frequency. |
| `HabitMatcherTest`, `HabitListTest` | `EntryListAndHabitTests.swift` | Search matching, category/color/score/status sort orders. |
| `SQLParserTest`, `MigrationTest`, `Version22Test`, `SQLiteHabitListTest` | `Tests/UHabitsTests/DatabaseAndMigrationTests.swift` | SQL parser comments/strings, v19->v26 migration, duplicate/orphan cleanup, full SQLite CRUD & reload persistence. |
| `HabitsCSVExporterTest`, `ImportTest` | `Tests/UHabitsTests/ImportExportAndZipTests.swift` | CSV ZIP structure, HabitBull CSV, Rewire DB, Tickmate DB, LoopDB, XML/JSON/ICS round-trips, DataPortabilityService. |
| `Command*Test`, `HintListTest`, `HintPresenterTest`, `ListHabitsBehaviorTest`, `ListHabitsSelectionMenuBehaviorTest`, `ShowHabitMenuPresenterTest` | `Tests/UHabitsTests/CommandsAndBehaviorsTests.swift` | All commands, undo, selection, randomization, history tap rules. |
| `PreferencesTest`, `ReminderSchedulerTest`, `MidnightTimerTest` | `Tests/UHabitsTests/PreferencesAndRemindersTests.swift` | All preference keys, scheduling, recurrence, snooze shift, midnight timer. |
| `HistoryChartTest`, `BarChartTest`, `WidgetBehaviorTest` | `Tests/UHabitsTests/ChartsViewModelsAndAnalyticsTests.swift` | Chart layout math, widget snapshots, presenters, ViewModels, color/calendar/time pickers, intents. |
| *(Additional iOS port test suites)* | `AdvancedCoreModulesTests.swift`, `ValidatorStreakFilterTests.swift`, `AppStateAndViewModelsTests.swift` | Multi-habit CSV, SQL batch queries, CanonicalBackup conversion, widget providers, insights, predictive scheduling, archive validator, smart filters, AppState CRUD & backup. |
| *(End-to-end UI tests)* | `UITests/UHabitsUITests/UHabitsUITests.swift` | 5 XCUITest flows: Intro, Create Boolean & Numerical habits + value/note popup, Habit Detail charts & history, Settings & About, Search. |
