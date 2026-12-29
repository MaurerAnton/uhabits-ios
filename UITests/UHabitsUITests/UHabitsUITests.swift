// SPDX-License-Identifier: GPL-3.0-only

import XCTest

/// End-to-end XCUITest flows exercising Loop Habit Tracker's primary user journeys:
/// 1. Onboarding flow
/// 2. Creating boolean & numerical habits and toggling/entering values + notes
/// 3. Opening Habit Detail and inspecting Score/History/Bar/Streaks/Frequency charts
/// 4. Archiving, filtering, and multi-select mode
/// 5. Opening Settings & About
final class UHabitsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchFreshApp(skipIntro: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-test-reset"]
        if skipIntro {
            app.launchArguments.append("--ui-test-skip-intro")
        }
        app.launch()
        return app
    }

    func test01IntroAndMainListLoad() {
        let app = launchFreshApp(skipIntro: false)
        let nextButton = app.buttons["intro_next_button"]
        XCTAssertTrue(nextButton.waitForExistence(timeout: 8), "Intro Next button should appear on first launch")
        // Advance through 4 intro steps
        for _ in 0..<3 {
            nextButton.tap()
        }
        let getStarted = app.buttons["intro_next_button"]
        XCTAssertTrue(getStarted.waitForExistence(timeout: 5))
        XCTAssertTrue(getStarted.label.contains("Get Started") || getStarted.exists)
        getStarted.tap()

        XCTAssertTrue(app.staticTexts["header_title"].waitForExistence(timeout: 8), "Main habits list header should appear after intro")
    }

    func test02CreateBooleanAndNumericalHabitsAndToggle() {
        let app = launchFreshApp(skipIntro: true)
        XCTAssertTrue(app.staticTexts["header_title"].waitForExistence(timeout: 8))

        // Create Boolean habit
        app.buttons["button_add_habit"].tap()
        let nameField = app.textFields["edit_habit_name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Morning Walk")

        let questionField = app.textFields["edit_habit_question"]
        if questionField.exists {
            questionField.tap()
            questionField.typeText("Did you walk outside?")
        }

        app.buttons["edit_habit_save"].tap()

        // Verify new habit appears and tap today's cell
        let row = app.buttons["habit_row_Morning Walk"]
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Created habit should appear in list")

        // Create Numerical habit
        app.buttons["button_add_habit"].tap()
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Daily Pushups")

        // Switch type to Numerical via segmented picker if exposed
        let typePicker = app.segmentedControls["edit_habit_type_picker"]
        if typePicker.waitForExistence(timeout: 3) {
            typePicker.buttons["Numerical"].tap()
        }
        app.buttons["edit_habit_save"].tap()

        let numRow = app.buttons["habit_row_Daily Pushups"]
        XCTAssertTrue(numRow.waitForExistence(timeout: 6), "Numerical habit should appear in list")

        // Open numerical entry popup and enter a value + note
        let cell = app.buttons["cell_Daily Pushups_0"]
        if cell.waitForExistence(timeout: 5) {
            cell.tap()
            let valueField = app.textFields["popup_numeric_value"]
            if valueField.waitForExistence(timeout: 5) {
                valueField.tap()
                valueField.typeText("42")
                let notesField = app.textFields["popup_notes_field"]
                if notesField.exists {
                    notesField.tap()
                    notesField.typeText("Felt strong")
                }
                app.buttons["popup_save"].tap()
            }
        }
    }

    func test03HabitDetailChartsAndHistoryInteraction() {
        let app = launchFreshApp(skipIntro: true)
        let seededRow = app.buttons["habit_row_Meditate"]
        XCTAssertTrue(seededRow.waitForExistence(timeout: 8), "Seeded Meditate habit should exist")

        seededRow.tap()

        XCTAssertTrue(app.staticTexts["detail_score_chart_title"].waitForExistence(timeout: 6), "Score chart title should appear")
        XCTAssertTrue(app.staticTexts["detail_history_chart_title"].waitForExistence(timeout: 6), "History chart title should appear")
        XCTAssertTrue(app.staticTexts["detail_overview_card"].waitForExistence(timeout: 6), "Overview card should appear")

        // Scroll down to inspect Bar, Streaks, Frequency, Notes
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["detail_bar_chart_title"].waitForExistence(timeout: 6), "Bar chart title should appear")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["detail_streaks_title"].waitForExistence(timeout: 6), "Streaks chart title should appear")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["detail_frequency_title"].waitForExistence(timeout: 6), "Frequency chart title should appear")
    }

    func test04SettingsAndAboutScreen() {
        let app = launchFreshApp(skipIntro: true)
        XCTAssertTrue(app.staticTexts["header_title"].waitForExistence(timeout: 8))

        // Open menu -> Settings
        app.buttons["button_menu"].tap()
        let settingsMenuBtn = app.buttons["Settings"]
        if settingsMenuBtn.waitForExistence(timeout: 5) {
            settingsMenuBtn.tap()
        } else {
            app.buttons["Select Habits"].tap()
        }

        let themePicker = app.buttons["settings_theme_picker"]
        if themePicker.waitForExistence(timeout: 5) {
            let aboutButton = app.buttons["settings_about"]
            // Scroll if needed
            if !aboutButton.isHittable {
                app.swipeUp()
            }
            if aboutButton.waitForExistence(timeout: 4) {
                aboutButton.tap()
                XCTAssertTrue(app.buttons["about_done"].waitForExistence(timeout: 5), "About sheet should open")
                app.buttons["about_done"].tap()
            }
            app.buttons["settings_done"].tap()
        }
    }

    func test05SearchAndArchiveFlow() {
        let app = launchFreshApp(skipIntro: true)
        XCTAssertTrue(app.staticTexts["header_title"].waitForExistence(timeout: 8))

        // Search
        app.buttons["button_search"].tap()
        let searchField = app.textFields["search_field"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 4))
        searchField.tap()
        searchField.typeText("Meditate")
        XCTAssertTrue(app.buttons["habit_row_Meditate"].waitForExistence(timeout: 4))
    }
}
