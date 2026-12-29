<!-- SPDX-License-Identifier: GPL-3.0-only -->
# Loop Habit Tracker iOS

Native iOS (Swift + SwiftUI + Charts + SQLite3 + UserNotifications) port of [Loop Habit Tracker](https://github.com/iSoron/uhabits) by Alinson S. Xavier and contributors.

## Features

- **Exact Loop Habit Tracker Domain Engine**: Faithful Swift port of `LocalDate` (`daysSince2000` UTC day index), `WeekdayList`, `Frequency`, `PaletteColor` (all 20 Loop colors for Light, Dark, Pure Black/AMOLED, and Widget palettes), `Entry` (`YES_MANUAL`, `YES_AUTO`, `NO`, `SKIP`, `UNKNOWN`), `EntryList` auto-fill intervals with interval snapping and per-period numerical completion, `ScoreList` exponential moving average (`multiplier = 0.5^(sqrt(freq)/13.0)`), and `StreakList` with `SKIP` preservation.
- **Boolean & Numerical Habits**: Supports Yes/No habits and fixed-point (`×1000`) measurable habits with units, `AT_LEAST` / `AT_MOST` targets, notes, categories, custom frequencies, and daily reminders.
- **Loop-Compatible SQLite3 Database**: Native SQLite3 schema (`Habits` & `Repetitions`, version 26) with embedded migrations `09.sql`–`26.sql`, automatic daily backups with 30-day rotation, and full import/export compatibility.
- **Import & Export**: Export standalone Loop `.db` backup, CSV `.zip` archive (`Habits.csv`, `Scores.csv`, `Checkmarks.csv`, per-habit CSVs), XML `.zip`, JSON backup, Markdown report, and RFC 5545 `.ics` calendar. Import `.db` (LoopDB), CSV `.zip`, XML `.zip`, JSON, HabitBull CSV, Rewire DB, and Tickmate DB.
- **Rich Visual Charts**: Circular Score Ring, native Canvas & Swift Charts visualizations including Score Line Chart (Day/Week/Month/Quarter/Year selector), interactive Calendar History Heatmap, full-year activity grid, Bar Chart, Best Streaks Horizontal Bars, Frequency Bubble Matrix, and Target Progress bars.
- **Reminders & Notifications**: `UNUserNotificationCenter` weekly repeating triggers per weekday mask with actionable `Mark Done` and `Snooze 15 minutes` notification actions, recurrence agenda, and quiet-hours helpers.
- **Themes & Settings**: System/Light/Dark/Pure Black (AMOLED) themes, Short Toggle, Reverse Checkmark Order, First Day of Week, Show Archived/Completed, Skip Button, Question Marks, Midnight Delay, multi-select batch archive/unarchive/recolor/delete, CSV/DB/ICS/JSON export & import, Analytics & Insights dashboard, Intro onboarding, and About/GPLv3 screen.

## Architecture

- `UHabitsCore` (static library): Models, scoring/streak engines, SQLite3 database layer & migrations, CSV/ZIP/XML/JSON/ICS codecs, LoopDB/Rewire/Tickmate/HabitBull importers, commands & undo runner, preferences, reminder scheduler, widget models, analytics/insights engines, and ViewModels. Unit tests link directly to `UHabitsCore` without `TEST_HOST`.
- `UHabits` (SwiftUI app): Main Habits List with live score rings & checkmark matrix, Create/Edit Habit screen, full Habit Detail screen with charts & history heatmap, Settings & About, Analytics Dashboard, Intro onboarding, and dialogs/pickers.
- `UHabitsTests`: Comprehensive XCTest suite porting upstream `uhabits-core` tests plus iOS-specific integration tests.
- `UHabitsUITests`: Real XCUITest end-to-end flows on iOS Simulator covering onboarding, habit creation, numerical value/note entry, Habit Detail charts, search, and Settings/About.

## License

Licensed under **GPL-3.0-only**. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
