import XCTest

final class DesignUITests: XCTestCase {
    @MainActor private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor func testEditorAndDetailActions() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        capture("Polished workout editor", app: app)
        app.buttons["saveWorkout"].tap()
        app.staticTexts["New run"].tap()
        XCTAssertTrue(app.buttons["Choose a date"].waitForExistence(timeout: 5))
        capture("Polished workout detail", app: app)
        for _ in 0..<3 where !app.buttons["favoriteWorkout"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["favoriteWorkout"].isHittable)
        capture("Workout detail actions", app: app)
        app.buttons["favoriteWorkout"].tap()
        XCTAssertTrue(app.buttons["favoriteWorkout"].label.contains("Remove from favorites"))
        app.buttons["duplicateWorkout"].tap()
        XCTAssertTrue(app.alerts["Workout"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["New run copy"].waitForExistence(timeout: 5))
    }
    @MainActor func testCalendarSchedulesSelectedDayAndTogglesUpcoming() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        app.buttons["saveExample"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Schedule"].tap()
        let mode = app.segmentedControls["scheduleViewMode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        mode.buttons["Calendar"].tap()
        app.buttons["nextMonth"].tap()
        let calendar = Calendar.current
        let month = calendar.dateInterval(of: .month, for: Date())!.start
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: month)!
        let chosenDay = calendar.date(byAdding: .day, value: 6, to: nextMonth)!
        let parts = calendar.dateComponents([.year, .month, .day], from: chosenDay)
        let identifier = String(format: "calendar-day-%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        app.buttons[identifier].tap()
        for _ in 0..<3 where !app.buttons["calendarAddWorkout"].isHittable { app.swipeUp() }
        app.buttons["calendarAddWorkout"].tap()
        app.buttons["The lunch-break swim"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForExistence(timeout: 5))
        // This flow uses the Free tier; weekly repeats have separate Pro coverage.
        app.buttons["saveDate"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].waitForExistence(timeout: 5))
        app.swipeDown()
        XCTAssertTrue(app.buttons[identifier].label.contains("1 workout"))
        capture("Schedule calendar", app: app)
        mode.buttons["Upcoming"].tap()
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].firstMatch.waitForExistence(timeout: 5))
        capture("Schedule upcoming", app: app)
        mode.buttons["Calendar"].tap()
        XCTAssertTrue(app.buttons[identifier].isSelected)
        app.buttons["previousMonth"].tap()
        app.buttons["calendarToday"].tap()
        let today = calendar.dateComponents([.year, .month, .day], from: Date())
        let todayID = String(format: "calendar-day-%04d-%02d-%02d", today.year!, today.month!, today.day!)
        XCTAssertTrue(app.buttons[todayID].isSelected)
    }

    @MainActor func testEditorAndCalendarLayouts() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.buttons["saveWorkout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["saveWorkout"].isHittable)
        capture("Editor accessibility layout", app: app)
        app.buttons["Cancel"].tap()
        app.buttons["closeWorkoutCreation"].tap()
        app.tabBars.buttons["Schedule"].tap()
        app.segmentedControls["scheduleViewMode"].buttons["Calendar"].tap()
        XCTAssertTrue(app.buttons["nextMonth"].waitForExistence(timeout: 5))
        app.buttons["nextMonth"].tap()
        capture("Calendar accessibility layout", app: app)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Nothing scheduled"].waitForExistence(timeout: 5))
        capture("Calendar accessibility agenda", app: app)
    }

}
