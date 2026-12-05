import XCTest

final class WorkoutFormatUITests: XCTestCase {
    @MainActor func testPacerAndMultisportCanBeCreatedAndReviewed() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        app.buttons["workoutKind"].tap()
        app.buttons["Pacer"].tap()
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["New run"].waitForExistence(timeout: 5))
        app.staticTexts["New run"].tap()
        XCTAssertTrue(app.staticTexts["5 km in 30:00"].waitForExistence(timeout: 5))
        let pacer = XCTAttachment(screenshot: app.screenshot()); pacer.name = "Pacer review"; pacer.lifetime = .keepAlways; add(pacer)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        app.buttons["workoutKind"].tap()
        app.buttons["Multisport"].tap()
        for _ in 0..<4 where !app.staticTexts["Activities in order"].isHittable { app.swipeUp() }
        let multi = XCTAttachment(screenshot: app.screenshot()); multi.name = "Multisport editor"; multi.lifetime = .keepAlways; add(multi)
        app.buttons["saveWorkout"].tap()
        XCTAssertFalse(app.staticTexts["validationError"].exists)
        XCTAssertTrue(app.buttons["createWorkout"].waitForExistence(timeout: 5))
    }
    @MainActor func testInvalidJSONShowsDiagnosticAndCannotSave() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createFromImport"].tap()
        app.pasteImport("{\"schemaVersion\":2,\"workouts\":[{\"id\":\"bad-id\"}]}")
        for _ in 0..<4 where !app.staticTexts["importError"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["importError"].label.contains("$.workouts[0].id"))
        XCTAssertFalse(app.buttons["Save 1 workout"].exists)
        let error = XCTAttachment(screenshot: app.screenshot()); error.name = "Import diagnostic"; error.lifetime = .keepAlways; add(error)
    }
}
