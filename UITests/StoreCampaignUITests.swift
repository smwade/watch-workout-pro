import XCTest

/// Real catalog sessions and app UI for the 1.1 store campaign.
final class StoreCampaignUITests: XCTestCase {
    @MainActor func testCaptureCampaign() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 10))
        capture(app, "campaign-explore")
        app.openExploreWorkout("Norwegian 4×4", sport: "running")
        capture(app, "campaign-run")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        capture(app, "campaign-swim")
        app.buttons["saveExample"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.selectActivityFilter("all")
        app.segmentedControls["exploreCategory"].buttons["Programs"].tap()
        app.buttons.containing(.staticText, identifier: "Pool rotation").firstMatch.tap()
        capture(app, "campaign-program")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.segmentedControls["exploreCategory"].buttons["Collections"].tap()
        capture(app, "campaign-collections")
        tapTab("Library", in: app)
        app.buttons["createWorkout"].tap()
        app.buttons["createWithAI"].tap()
        app.buttons["createWithAppleIntelligence"].tap()
        XCTAssertTrue(app.textFields["onDeviceWorkoutRequest"].waitForExistence(timeout: 5))
        app.textFields["onDeviceWorkoutRequest"].tap()
        app.textFields["onDeviceWorkoutRequest"].typeText("A 40-minute run: warm up for 10 minutes, then four rounds of 4 minutes hard and 3 minutes easy. Cool down for 2 minutes.")
        app.swipeDown()
        capture(app, "campaign-ai")
        app.buttons["cancelOnDeviceWorkout"].tap()
        app.buttons["createFromPhoto"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        let source = app.textViews["workoutSourceText"]
        source.tap()
        source.typeText("LUNCH-BREAK SWIM · 25 YD POOL\n\n300 yd easy warmup\n4 × 50 yd drill / 15 sec rest\n8 × 100 yd steady / 20 sec rest\n200 yd easy cooldown\n\nTOTAL: 1,500 YD")
        source.swipeDown()
        XCTAssertTrue(app.navigationBars["Photo"].exists)
        capture(app, "campaign-photo")
    }
    @MainActor func testCaptureStoryScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        app.openExploreWorkout("Norwegian 4×4", sport: "running")
        app.buttons["Customize"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        capture(app, "story-editor")
        app.buttons["Cancel"].tap()
        app.buttons["saveExample"].tap()
        app.buttons["Choose a date"].tap()
        app.buttons["saveDate"].tap()
        tapTab("Schedule", in: app)
        app.segmentedControls["scheduleViewMode"].buttons["Calendar"].tap()
        XCTAssertTrue(app.buttons["nextMonth"].waitForExistence(timeout: 5))
        app.swipeUp(velocity: .slow)
        capture(app, "story-schedule")
        tapTab("Explore", in: app)
        let share = app.buttons["shareWorkout"]
        for _ in 0..<5 where !share.isHittable { app.swipeUp() }
        share.tap()
        XCTAssertTrue(app.staticTexts["Better together"].waitForExistence(timeout: 5))
        capture(app, "story-sharing")
        app.buttons["Done"].tap()
        tapTab("Library", in: app)
        app.buttons["createWorkout"].tap()
        XCTAssertTrue(app.buttons["createWithAI"].waitForExistence(timeout: 5))
        capture(app, "story-add")
    }
    @MainActor func testCaptureDetailedEditorAndFutureSchedule() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        app.openExploreWorkout("Track Pyramid", sport: "running")
        capture(app, "premium-run")
        app.buttons["Customize"].tap()
        let work = app.staticTexts["Controlled run"].firstMatch
        for _ in 0..<4 where !work.isHittable { app.swipeUp() }
        XCTAssertTrue(work.isHittable)
        work.tap()
        capture(app, "premium-editor")
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openExploreWorkout("HIIT Pyramid", sport: "hiit")
        app.buttons["saveExample"].tap()
        let share = app.buttons["shareWorkout"]
        for _ in 0..<5 where !share.isHittable { app.swipeUp() }
        share.tap()
        XCTAssertTrue(app.staticTexts["Better together"].waitForExistence(timeout: 5))
        capture(app, "premium-sharing")
        app.buttons["Done"].tap()
        tapTab("Schedule", in: app)
        app.segmentedControls["scheduleViewMode"].buttons["Calendar"].tap()
        app.buttons["nextMonth"].tap()
        let calendar = Calendar.current
        let month = calendar.dateInterval(of: .month, for: Date())!.start
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: month)!
        let chosen = calendar.date(byAdding: .day, value: 6, to: nextMonth)!
        let parts = calendar.dateComponents([.year, .month, .day], from: chosen)
        let id = String(format: "calendar-day-%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        app.buttons[id].tap()
        for _ in 0..<3 where !app.buttons["calendarAddWorkout"].isHittable { app.swipeUp() }
        app.buttons["calendarAddWorkout"].tap()
        app.buttons["HIIT Pyramid"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForExistence(timeout: 5))
        app.buttons["saveDate"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForNonExistence(timeout: 5))
        app.swipeDown()
        app.swipeUp(velocity: .slow)
        capture(app, "premium-schedule")
    }
    @MainActor private func tapTab(_ name: String, in app: XCUIApplication) {
        if app.tabBars.buttons[name].exists { app.tabBars.buttons[name].tap() }
        else { app.descendants(matching: .any).matching(identifier: name).firstMatch.tap() }
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
