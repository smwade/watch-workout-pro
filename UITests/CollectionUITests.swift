import XCTest

final class CollectionUITests: XCTestCase {
    @MainActor func testCreateCollectionAddWorkoutSaveCopyAndPersistAfterRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        app.buttons["saveExample"].tap()
        app.tabBars.buttons["Library"].tap()
        app.segmentedControls["libraryCategory"].buttons["Collections"].tap()
        app.buttons["createCollection"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Swim buddies")
        app.alerts.buttons["Create"].tap()
        app.staticTexts["Swim buddies"].tap()
        app.buttons["addCollectionWorkouts"].tap()
        app.staticTexts["The lunch-break swim"].tap()
        app.buttons["confirmAddCollectionWorkouts"].tap()
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Collection with saved workout"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.staticTexts["The lunch-break swim"].tap()
        XCTAssertTrue(app.staticTexts["Collection workout"].exists)
        app.buttons["saveExample"].tap()
        XCTAssertTrue(app.buttons["Saved to your workouts"].exists)
        app.terminate()
        app.launchArguments = ["--uitesting"]
        app.launch()
        XCTAssertTrue(app.segmentedControls["libraryCategory"].buttons["Collections"].waitForExistence(timeout: 10))
        app.segmentedControls["libraryCategory"].buttons["Collections"].tap()
        XCTAssertTrue(app.staticTexts["Swim buddies"].waitForExistence(timeout: 5))
        app.staticTexts["Swim buddies"].tap()
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].exists)
        XCTAssertTrue(app.buttons["inviteCollection"].exists)
    }
}
