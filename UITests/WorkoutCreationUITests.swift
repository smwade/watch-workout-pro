import XCTest

final class WorkoutCreationUITests: XCTestCase {
    @MainActor func testCreationChoicesKeepManualAndAISeparate() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        capture("Roomier library actions", app)
        app.buttons["createWorkout"].tap()
        XCTAssertTrue(app.buttons["createManually"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["createWithAI"].exists)
        XCTAssertTrue(app.buttons["createFromImport"].exists)
        XCTAssertTrue(app.buttons["createFromPhoto"].exists)
        XCTAssertFalse(app.textFields["workoutName"].exists)
        capture("Add workout choices", app)
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["createWithAI"].isHittable)
        capture("Focused manual editor", app)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["createFromImport"].waitForExistence(timeout: 5))
        app.buttons["createFromImport"].tap()
        XCTAssertFalse(app.textViews["importJSON"].exists)
        XCTAssertFalse(app.buttons["Edit source text"].exists)
        XCTAssertTrue(app.buttons["uploadImportFile"].exists)
        XCTAssertFalse(app.buttons["copyAIPrompt"].exists)
        app.pasteImport("Run for 20 minutes, then walk for 5 minutes.")
        for _ in 0..<3 where !app.buttons["interpretImportedText"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["interpretImportedText"].exists)
        XCTAssertFalse(app.staticTexts["importError"].exists)
        XCTAssertFalse(app.buttons["Save 1 workout"].exists)
        capture("Pasted workout notes", app)
    }
    @MainActor func testAIChoicesOpenOnDeviceAndExternalFlows() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launchEnvironment["WWP_UI_TEST_CLIPBOARD"] = "{\"schemaVersion\":2,\"workouts\":[{\"id\":\"B7AA7E96-61F0-47A4-9EAE-84E986A1B873\",\"name\":\"AI imported run\",\"sport\":\"running\",\"blocks\":[{\"steps\":[{\"goal\":\"time\",\"value\":300}]}]}]}"
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createWithAI"].tap()
        let apple = app.buttons["createWithAppleIntelligence"]
        let external = app.buttons["createWithYourAI"]
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        XCTAssertTrue(external.exists)
        XCTAssertLessThan(apple.frame.minY, external.frame.minY)
        capture("AI creation choices", app)
        apple.tap()
        XCTAssertTrue(app.textFields["onDeviceWorkoutRequest"].waitForExistence(timeout: 5))
        app.buttons["cancelOnDeviceWorkout"].tap()
        XCTAssertTrue(external.waitForExistence(timeout: 5))
        external.tap()
        XCTAssertTrue(app.textFields["aiRequest"].waitForExistence(timeout: 5))
        for _ in 0..<5 where !app.buttons["copyAIPrompt"].isHittable { app.swipeUp() }
        app.buttons["copyAIPrompt"].tap()
        XCTAssertTrue(app.staticTexts["promptCopied"].waitForExistence(timeout: 5))
        for _ in 0..<5 where !app.buttons["uploadImportFile"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["pasteAIReply"].exists)
        XCTAssertTrue(app.buttons["uploadImportFile"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(external.waitForExistence(timeout: 5))
        external.tap()
        for _ in 0..<5 where !app.buttons["pasteAIReply"].isHittable { app.swipeUp() }
        app.buttons["pasteAIReply"].tap()
        for _ in 0..<5 where !app.buttons["Save 1 workout"].isHittable { app.swipeUp() }
        app.buttons["Save 1 workout"].tap()
        XCTAssertTrue(app.staticTexts["AI imported run"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["closeWorkoutCreation"].exists)
    }

    @MainActor func testWorkoutDefaultsHaveTheirOwnPage() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["defaultUnit-running"].exists)
        for _ in 0..<5 where !app.buttons["openWorkoutDefaults"].isHittable { app.swipeUp() }
        capture("Settings with grouped defaults", app)
        app.buttons["openWorkoutDefaults"].tap()
        XCTAssertTrue(app.buttons["defaultUnit-running"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["defaultPoolLength"].exists)
        capture("Workout defaults", app)
        app.buttons["defaultUnit-running"].tap()
        app.buttons["Kilometers"].tap()
        app.terminate(); app.launchArguments = ["--uitesting"]; app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap(); app.buttons["createManually"].tap()
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, km")
    }
    @MainActor func testJSONImportSavesFromCreationChooser() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap(); app.buttons["createFromImport"].tap()
        app.pasteImport("{\"schemaVersion\":2,\"workouts\":[{\"id\":\"B7AA7E96-61F0-47A4-9EAE-84E986A1B873\",\"name\":\"Imported run\",\"sport\":\"running\",\"blocks\":[{\"steps\":[{\"goal\":\"time\",\"value\":300}]}]}]}")
        for _ in 0..<5 where !app.buttons["Save 1 workout"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["Save 1 workout"].isHittable)
        app.buttons["Save 1 workout"].tap()
        XCTAssertTrue(app.staticTexts["Imported run"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["closeWorkoutCreation"].exists)
    }
    @MainActor func testPhotoVideoEntryShowsInstructionReviewBeforeGeneration() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createFromPhoto"].tap()
        XCTAssertTrue(app.textViews["workoutSourceText"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Choose photo or video"].exists)
        capture("Photo and video instruction review", app)
        for _ in 0..<4 where !app.buttons["generateOnDeviceWorkout"].exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["generateOnDeviceWorkout"].exists)
        XCTAssertFalse(app.buttons["generateOnDeviceWorkout"].isEnabled)
        XCTAssertFalse(app.buttons["Save"].exists)
    }

    @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
        let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }
}
