import XCTest

/// Real app screens used for release review and App Store assets on iPhone and iPad.
final class ReleaseUITests: XCTestCase {
    @MainActor func testReleaseScreensAndSettingsNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 5))
        capture(app, "01_explore")
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        XCTAssertTrue(app.buttons["Send to Watch"].waitForExistence(timeout: 5))
        capture(app, "02_swim_workout")
        tab("Library", in: app).tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        capture(app, "03_workout_editor")
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["New run"].waitForExistence(timeout: 5))
        tab("Settings", in: app).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture(app, "04_settings")
    }
    @MainActor private func tab(_ name: String, in app: XCUIApplication) -> XCUIElement {
        if app.tabBars.buttons[name].exists { return app.tabBars.buttons[name] }
        return app.descendants(matching: .any).matching(identifier: name).firstMatch
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name; screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
