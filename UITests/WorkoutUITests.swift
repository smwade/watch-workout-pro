import XCTest

final class WorkoutUITests: XCTestCase {
    @MainActor func testHealthDisclosureBeforeSchedulingAndRemovedFromSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let explanation = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "uses Apple HealthKit")).firstMatch
        XCTAssertFalse(explanation.exists)
        app.tabBars.buttons["Explore"].tap()
        openLunchBreakSwim(in: app)
        app.buttons["saveExample"].tap()
        app.buttons["Choose a date"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !explanation.isHittable { app.swipeUp() }
        XCTAssertTrue(explanation.isHittable)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "WorkoutKit to schedule workouts on your Apple Watch")).firstMatch.exists)
        app.buttons["Cancel"].tap()
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertFalse(app.staticTexts["The lunch-break swim"].exists)
    }

    @MainActor func testNewRunAndActivityUnitDefaults() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertEqual(app.buttons["chooseActivity"].value as? String, "Run")
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, mi")
        app.buttons["chooseActivity"].tap()
        app.buttons["activity-swimming"].tap()
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, yd")
        app.buttons["chooseActivity"].tap()
        app.buttons["activity-cycling"].tap()
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, mi")
        app.buttons["Cancel"].tap()
        app.buttons["closeWorkoutCreation"].tap()
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<5 where !app.buttons["openWorkoutDefaults"].isHittable { app.swipeUp() }
        app.buttons["openWorkoutDefaults"].tap()
        app.buttons["defaultUnit-running"].tap()
        app.buttons["Kilometers"].tap()
        app.terminate()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, km")
        app.buttons["chooseActivity"].tap()
        app.buttons["activity-swimming"].tap()
        app.buttons["chooseActivity"].tap()
        app.buttons["activity-running"].tap()
        XCTAssertEqual(app.buttons["distanceUnits"].label, "Distance units, km")
    }

    @MainActor func testCreatePersistAndScheduleWorkout() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        let name = app.textFields["workoutName"]
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap(); name.press(forDuration: 1.1)
        if app.menuItems["Select All"].exists { app.menuItems["Select All"].tap() }
        // Clear using the current field value so simulator keyboard behavior is deterministic.
        let current = name.value as? String ?? ""
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "Morning swim")
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["Morning swim"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = ["--uitesting"]; app.launch()
        app.staticTexts["Morning swim"].tap()
        app.buttons["Choose a date"].tap()
        app.buttons["saveDate"].tap()
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.staticTexts["Morning swim"].waitForExistence(timeout: 5))
    }
    @MainActor func testSchedulePickerPresentsDateSheet() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        openLunchBreakSwim(in: app)
        app.buttons["saveExample"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Schedule"].tap()
        app.buttons["Schedule a workout"].tap()
        app.buttons["The lunch-break swim"].tap()
        XCTAssertTrue(app.buttons["saveDate"].waitForExistence(timeout: 5))
        app.buttons["saveDate"].tap()
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].waitForExistence(timeout: 5))
    }
    @MainActor func testExamplesAreAvailableWithoutSaving() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        XCTAssertTrue(app.staticTexts["The easy half hour"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Explore"].isSelected)
        let catalog = XCTAttachment(screenshot: app.screenshot())
        catalog.name = "Curated Explore workouts"; catalog.lifetime = .keepAlways; add(catalog)
        for name in ["Norwegian 4×4", "Classic 30/30", "Swim Pyramid", "Sweet Spot Intervals"] {
            revealExample(name, in: app)
        }
        app.staticTexts["Sweet Spot Intervals"].tap()
        XCTAssertTrue(app.buttons["saveExample"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["saveExample"].label, "Save to my workouts")
        let detail = XCTAttachment(screenshot: app.screenshot())
        detail.name = "Sweet Spot Intervals example"; detail.lifetime = .keepAlways; add(detail)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["Your workouts, ready to go"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Sweet Spot Intervals"].exists)
    }
    @MainActor func testExploreFiltersKeepRequestedOrderAndReachNewWorkouts() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        let filters = app.scrollViews["activityFilters"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 5))
        let filterIDs = filters.buttons.allElementsBoundByIndex.map(\.identifier).filter { $0.hasPrefix("activityFilter-") }
        XCTAssertEqual(filterIDs, ["activityFilter-all", "activityFilter-running", "activityFilter-cycling", "activityFilter-walking", "activityFilter-swimming", "activityFilter-strength", "activityFilter-hiit", "activityFilter-more"])
        for (activity, name) in [
            ("cycling", "Sweet Spot Intervals"),
            ("walking", "The everyday half-hour walk"),
            ("swimming", "Swim Pyramid"),
            ("strength", "A simple strength circuit"),
            ("hiit", "Classic 30/30")
        ] {
            selectActivityFilter(activity, in: app)
            XCTAssertTrue(app.buttons["activityFilter-\(activity)"].isSelected)
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
        }
        XCTAssertTrue(revealActivityFilter("more", in: app).isHittable)
        let filtersShot = XCTAttachment(screenshot: app.screenshot())
        filtersShot.name = "Explore HIIT filter"; filtersShot.lifetime = .keepAlways; add(filtersShot)
    }
    @MainActor func testCustomizingAnExampleKeepsTheOriginalTemplate() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        openLunchBreakSwim(in: app)
        app.buttons["Customize"].tap()
        let name = app.textFields["workoutName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        let current = name.value as? String ?? ""
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "My custom swim")
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["My custom swim"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Example workout"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["My custom swim"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Explore"].tap()
        openLunchBreakSwim(in: app)
        XCTAssertTrue(app.staticTexts["Example workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The lunch-break swim"].exists)
        XCTAssertFalse(app.staticTexts["My custom swim"].exists)
    }
    @MainActor func testStrengthCreationAndSettingsTab() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        for tab in ["Workouts", "Explore", "Schedule", "Settings"] { XCTAssertTrue(app.tabBars.buttons[tab].exists) }
        app.tabBars.buttons["Library"].tap()
        XCTAssertFalse(app.staticTexts["The lunch-break swim"].exists)
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        app.buttons["chooseActivity"].tap()
        XCTAssertTrue(app.buttons["activity-strength"].waitForExistence(timeout: 5))
        let activityShot = XCTAttachment(screenshot: app.screenshot()); activityShot.name = "Activity chooser"; activityShot.lifetime = .keepAlways; add(activityShot)
        app.buttons["activity-strength"].tap()
        XCTAssertFalse(app.buttons["distanceUnits"].exists)
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["New strength"].waitForExistence(timeout: 5))
        let savedShot = XCTAttachment(screenshot: app.screenshot()); savedShot.name = "Saved workouts"; savedShot.lifetime = .keepAlways; add(savedShot)
        app.staticTexts["New strength"].tap()
        XCTAssertTrue(app.buttons["Send to Watch"].exists)
        let detailShot = XCTAttachment(screenshot: app.screenshot()); detailShot.name = "Strength workout"; detailShot.lifetime = .keepAlways; add(detailShot)
    }
    @MainActor func testSamplesAndSwimDetail() throws {
        let app = XCUIApplication(); app.launchArguments = ["--uitesting", "--reset-library"]; app.launch()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 5))
        let libraryShot = XCTAttachment(screenshot: app.screenshot()); libraryShot.name = "Explore catalog"; libraryShot.lifetime = .keepAlways; add(libraryShot)
        openLunchBreakSwim(in: app)
        XCTAssertTrue(app.staticTexts["Example workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Send to Watch"].exists)
        let swimShot = XCTAttachment(screenshot: app.screenshot()); swimShot.name = "Swim workout"; swimShot.lifetime = .keepAlways; add(swimShot)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Drill of your choice"].exists)
    }
    @MainActor func testPhotoWorkoutCreationSourceReview() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createFromPhoto"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["uploadWorkoutSource"].exists)
        XCTAssertFalse(app.buttons["pasteWorkoutSource"].exists)
        XCTAssertTrue(app.buttons["Choose photo"].exists)
        XCTAssertTrue(app.buttons["Take photo"].exists)
        let source = app.textViews["workoutSourceText"]
        XCTAssertTrue(source.exists)
        source.tap(); source.typeText("Warmup 10 minutes. 6 x 400 meters, 90 seconds rest.")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Photo workout source review"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["cancelOnDeviceWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
    }

    @MainActor func testOnDeviceAIEntryAndCancelKeepManualEditor() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createWithAI"].tap()
        app.buttons["createWithAppleIntelligence"].tap()
        XCTAssertTrue(app.textFields["onDeviceWorkoutRequest"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["generateOnDeviceWorkout"].isEnabled)
        XCTAssertFalse(app.buttons["aiWorkoutType"].exists)
        XCTAssertFalse(app.segmentedControls["workoutAISourceMode"].exists)
        XCTAssertFalse(app.buttons["uploadWorkoutSource"].exists)
        XCTAssertFalse(app.textFields["Pool length"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "On-device workout creation"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["cancelOnDeviceWorkout"].tap()
        app.buttons["createManually"].tap()
        XCTAssertTrue(app.textFields["workoutName"].waitForExistence(timeout: 5))
        app.buttons["saveWorkout"].tap()
        XCTAssertTrue(app.staticTexts["New run"].waitForExistence(timeout: 5))
    }

    @MainActor func testWorkoutTypeAtTopWithAccessibilityTextSize() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createManually"].tap()
        let type = app.buttons["chooseActivity"]
        XCTAssertTrue(type.waitForExistence(timeout: 5))
        XCTAssertTrue(type.isHittable)
        XCTAssertEqual(type.label, "Activity")
        XCTAssertGreaterThanOrEqual(type.frame.height, 64)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Workout type at largest text size"; shot.lifetime = .keepAlways; add(shot)
        type.tap()
        let search = app.searchFields["Find an activity"]
        search.tap(); search.typeText("Strength")
        app.buttons["activity-strength"].tap()
        XCTAssertEqual(app.buttons["chooseActivity"].value as? String, "Strength")
    }

    @MainActor private func openLunchBreakSwim(in app: XCUIApplication) {
        selectActivityFilter("swimming", in: app)
        revealExample("The lunch-break swim", in: app)
        app.staticTexts["The lunch-break swim"].tap()
    }

    @MainActor private func selectActivityFilter(_ activity: String, in app: XCUIApplication) {
        revealActivityFilter(activity, in: app).tap()
    }

    @MainActor private func revealActivityFilter(_ activity: String, in app: XCUIApplication) -> XCUIElement {
        let filters = app.scrollViews["activityFilters"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 5))
        for _ in 0..<5 where !filters.isHittable { app.swipeDown() }
        let button = app.buttons["activityFilter-\(activity)"].firstMatch
        for _ in 0..<5 where !button.isHittable {
            if button.exists && button.frame.midX < filters.frame.minX { filters.swipeRight() }
            else { filters.swipeLeft() }
        }
        XCTAssertTrue(button.isHittable, "The \(activity) filter should be reachable by horizontal scrolling")
        return button
    }

    @MainActor private func revealExample(_ name: String, in app: XCUIApplication) {
        let title = app.staticTexts[name].firstMatch
        for _ in 0..<8 where !title.isHittable { app.swipeUp() }
        XCTAssertTrue(title.isHittable, "Explore should contain \(name)")
    }
}
