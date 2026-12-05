import XCTest

final class ProgramCatalogUITests: XCTestCase {
  @MainActor func testManageOneActiveProgram() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--uitesting", "--reset-library"]
    app.launch()
    app.segmentedControls["exploreCategory"].buttons["Programs"].tap()
    app.buttons.containing(.staticText, identifier: "Pool rotation").firstMatch.tap()
    app.buttons["Save to my programs"].tap()
    app.alerts.buttons["OK"].tap()
    for _ in 0..<4 where !app.buttons["Add program to schedule"].isHittable { app.swipeUp() }
    app.buttons["Add program to schedule"].tap()
    app.alerts.buttons["OK"].tap()
    XCTAssertFalse(app.buttons["Add program to schedule"].exists)
    app.tabBars.buttons["Schedule"].tap()
    app.buttons["activeProgram"].tap()
    app.buttons["Shift remaining weeks"].tap()
    XCTAssertTrue(app.navigationBars["Shift program"].waitForExistence(timeout: 5))
    app.buttons["Apply shift"].tap()
    XCTAssertTrue(app.navigationBars["Pool rotation"].waitForExistence(timeout: 5))
    app.buttons["Stop program"].tap()
    app.sheets.buttons["Stop program"].tap()
    XCTAssertTrue(app.staticTexts["Program stopped"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    XCTAssertFalse(app.buttons["activeProgram"].exists)
    XCTAssertFalse(app.staticTexts["Any time this week"].exists)
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls["libraryCategory"].buttons["Programs"].tap()
    app.buttons.containing(.staticText, identifier: "Pool rotation").firstMatch.tap()
    for _ in 0..<4 where !app.buttons["Add program to schedule"].isHittable { app.swipeUp() }
    XCTAssertTrue(app.buttons["Add program to schedule"].exists)
  }

  @MainActor func testCreateAndEditPrivateProgram() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--uitesting", "--reset-library"]
    app.launch()
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls["libraryCategory"].buttons["Programs"].tap()
    app.buttons["Create program"].tap()
    let name = app.textFields["Program name"]
    name.tap()
    name.typeText("My training week")
    app.buttons["Choose workout"].tap()
    app.buttons["The easy half hour"].tap()
    app.buttons["Save"].tap()
    app.buttons.containing(.staticText, identifier: "My training week").firstMatch.tap()
    XCTAssertTrue(app.buttons["Share a copy"].exists)
    app.buttons["Edit program"].tap()
    XCTAssertEqual(name.value as? String, "My training week")
    app.buttons["Choose workout"].tap()
    app.buttons["The everyday half-hour walk"].tap()
    app.buttons["Save"].tap()
    XCTAssertTrue(app.staticTexts["The everyday half-hour walk"].waitForExistence(timeout: 5))
  }

  @MainActor func testOfflinePublicProgramStartsAndPersistsFlexibleSessions() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--uitesting", "--reset-library"]
    app.launch()
    app.tabBars.buttons["Explore"].tap()
    app.segmentedControls["exploreCategory"].buttons["Programs"].tap()
    let pool = app.buttons.containing(.staticText, identifier: "Pool rotation").firstMatch
    XCTAssertTrue(pool.waitForExistence(timeout: 5))
    pool.tap()
    XCTAssertTrue(app.buttons["Save to my programs"].waitForExistence(timeout: 5))
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = "Public program"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    app.buttons["Save to my programs"].tap()
    app.alerts.buttons["OK"].tap()
    let start = app.buttons["Add program to schedule"]
    for _ in 0..<3 where !start.isHittable { app.swipeUp() }
    start.tap()
    app.alerts.buttons["OK"].tap()
    app.tabBars.buttons["Schedule"].tap()
    XCTAssertFalse(app.segmentedControls["scheduleViewMode"].buttons["Programs"].exists)
    XCTAssertTrue(app.staticTexts["Any time this week"].exists)
    XCTAssertTrue(app.staticTexts["A relaxed 800"].waitForExistence(timeout: 5))
    app.buttons["Mark done"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Completed"].exists)
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls["libraryCategory"].buttons["Programs"].tap()
    XCTAssertTrue(app.staticTexts["Pool rotation"].exists)
  }
}

final class NavigationScreensUITests: XCTestCase {
  @MainActor func testEveryTabAndFirstClassPrograms() throws {
    let app = XCUIApplication()
    app.launchArguments = ["--uitesting", "--reset-library"]
    app.launch()
    XCTAssertTrue(app.segmentedControls["exploreCategory"].waitForExistence(timeout: 5))
    capture(app, "01-explore")
    app.openExploreWorkout("The easy half hour", sport: "running")
    app.buttons["saveExample"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.selectActivityFilter("all")
    app.segmentedControls["exploreCategory"].buttons["Programs"].tap()
    app.buttons.containing(.staticText, identifier: "Pool rotation").firstMatch.tap()
    app.buttons["Save to my programs"].tap()
    app.alerts.buttons["OK"].tap()
    for _ in 0..<4 where !app.buttons["Add program to schedule"].isHittable { app.swipeUp() }
    app.buttons["Add program to schedule"].tap()
    app.alerts.buttons["OK"].tap()
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.segmentedControls["exploreCategory"].buttons["Collections"].tap()
    capture(app, "02-explore-collections")
    app.buttons.containing(.staticText, identifier: "First laps").firstMatch.tap()
    for _ in 0..<4 where !app.buttons["Save to my collections"].isHittable { app.swipeUp() }
    app.buttons["Save to my collections"].tap()
    app.alerts.buttons["OK"].tap()
    app.tabBars.buttons["Library"].tap()
    app.segmentedControls["libraryCategory"].buttons["Collections"].tap()
    XCTAssertTrue(app.staticTexts["First laps"].waitForExistence(timeout: 5))
    capture(app, "03-library-collections")
    app.segmentedControls["libraryCategory"].buttons["Programs"].tap()
    XCTAssertTrue(app.staticTexts["Pool rotation"].waitForExistence(timeout: 5))
    capture(app, "04-library-programs")
    app.segmentedControls["libraryCategory"].buttons["Workouts"].tap()
    capture(app, "05-library")
    app.tabBars.buttons["Schedule"].tap()
    XCTAssertTrue(app.buttons["activeProgram"].waitForExistence(timeout: 5))
    capture(app, "06-schedule")
    XCTAssertFalse(app.segmentedControls["scheduleViewMode"].buttons["Programs"].exists)
    XCTAssertTrue(app.staticTexts["Any time this week"].exists)
    XCTAssertTrue(app.staticTexts["A relaxed 800"].waitForExistence(timeout: 5))
    capture(app, "07-schedule-programs")
    app.buttons["activeProgram"].tap()
    XCTAssertTrue(app.navigationBars["Pool rotation"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.element(boundBy: 0).tap()
    app.segmentedControls["scheduleViewMode"].buttons["Calendar"].tap()
    XCTAssertFalse(app.staticTexts["Any time this week"].exists)
    app.tabBars.buttons["Settings"].tap()
    capture(app, "08-settings")
  }
  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = name; screenshot.lifetime = .keepAlways; add(screenshot)
  }
}
