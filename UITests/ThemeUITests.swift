import XCTest

final class ThemeUITests: XCTestCase {
    @MainActor func testWorkoutPreviewStylesPersistAndSettingsStaySimple() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.staticTexts["Apple Health & Apple Watch"].exists)
        XCTAssertTrue(app.buttons["leaveReview"].exists)
        let preferences = app.buttons["openWorkoutPreviews"]
        for _ in 0..<5 where !preferences.isHittable { app.swipeUp() }
        preferences.tap()
        for style in ["effortBlocks", "measuredBlocks", "rhythmBars", "effortRibbon", "phaseBeads", "workoutSignature"] {
            let button = app.buttons["previewStyle-\(style)"]
            for _ in 0..<6 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            button.tap()
            XCTAssertEqual(button.value as? String, "Selected")
        }
        app.terminate(); app.launch()
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<5 where !preferences.isHittable { app.swipeUp() }
        preferences.tap()
        let saved = app.buttons["previewStyle-workoutSignature"]
        for _ in 0..<6 where !saved.isHittable { app.swipeUp() }
        XCTAssertEqual(saved.value as? String, "Selected")
        let defaultStyle = app.buttons["previewStyle-effortBlocks"]
        for _ in 0..<6 where !defaultStyle.isHittable { app.swipeDown() }
        defaultStyle.tap()
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Workout preview style settings"; screenshot.lifetime = .keepAlways; add(screenshot)
        app.tabBars.buttons["Explore"].tap()
        app.openExploreWorkout("Progression Run", sport: "running")
        XCTAssertTrue(app.otherElements["workoutProfile-effortBlocks"].waitForExistence(timeout: 5))
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Effort blocks workout detail"; detail.lifetime = .keepAlways; add(detail)
    }

    @MainActor func testLibraryThemeAndActivityFilters() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        let cases = [("swimming", "The lunch-break swim"), ("running", "The easy half hour"), ("strength", "A simple strength circuit")]
        for (activity, name) in cases {
            app.openExploreWorkout(name, sport: activity)
            app.buttons["saveExample"].tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["A simple strength circuit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].exists)
        XCTAssertTrue(app.staticTexts["The easy half hour"].exists)
        let library = XCTAttachment(screenshot: app.screenshot())
        library.name = "Native library theme"; library.lifetime = .keepAlways; add(library)
        app.selectActivityFilter("running")
        XCTAssertTrue(app.staticTexts["The easy half hour"].exists)
        XCTAssertFalse(app.staticTexts["The lunch-break swim"].exists)
        app.selectActivityFilter("all")
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        app.buttons["closeWorkoutCreation"].tap()
        app.tabBars.buttons["Explore"].tap()
        app.selectActivityFilter("all")
        let explore = XCTAttachment(screenshot: app.screenshot())
        explore.name = "Native explore theme"; explore.lifetime = .keepAlways; add(explore)
    }
}

extension XCUIApplication {
    @MainActor func selectActivityFilter(_ sport: String) {
        let filters = scrollViews["activityFilters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 5))
        for _ in 0..<8 where !filters.isHittable { swipeDown() }
        let filter = buttons["activityFilter-\(sport)"]
        // Start from the leading edge so selection works after visiting later chips.
        if !filter.isHittable {
            for _ in 0..<3 { filters.swipeRight() }
            for _ in 0..<6 where !filter.isHittable { filters.swipeLeft() }
        }
        XCTAssertTrue(filter.isHittable)
        filter.tap()
    }

    @MainActor func openExploreWorkout(_ name: String, sport: String) {
        let picker = segmentedControls["exploreCategory"]
        if picker.exists { picker.buttons["Workouts"].tap() }
        selectActivityFilter(sport)
        let workout = staticTexts[name]
        for _ in 0..<12 where !workout.isHittable { swipeUp() }
        XCTAssertTrue(workout.isHittable)
        workout.tap()
    }
}


extension XCUIApplication {
    @MainActor func pasteImport(_ text: String) {
        terminate()
        launchEnvironment["WWP_UI_TEST_CLIPBOARD"] = text
        launch()
        tabBars.buttons["Library"].tap()
        buttons["createWorkout"].tap()
        buttons["createFromImport"].tap()
        buttons["pasteAIReply"].tap()
        let allow = alerts.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 1) { allow.tap() }
        XCTAssertFalse(textViews["importJSON"].exists)
        XCTAssertFalse(buttons["Edit source text"].exists)
    }
}
