import XCTest

final class OnboardingUITests: XCTestCase {
    @MainActor func testWalkthroughCompletionAndReplay() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "--show-intro", "--reset-intro", "-AppleInterfaceStyle", "Light"]
        app.launch()
        XCTAssertTrue(app.staticTexts["introTitle0"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "uses Apple HealthKit")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Open Apple’s Workout app")).firstMatch.exists)
        capture(app, "Intro 1 - Find your workout on Apple Watch")
        let firstButtonFrame = app.buttons["nextIntro"].frame
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["introTitle1"].waitForExistence(timeout: 5))
        capture(app, "Intro 2 - Create with AI")
        XCTAssertEqual(app.buttons["nextIntro"].frame.minY, firstButtonFrame.minY, accuracy: 1)
        app.buttons["nextIntro"].tap()
        XCTAssertTrue(app.staticTexts["introTitle2"].waitForExistence(timeout: 5))
        capture(app, "Intro 3 - Sharing and collections")
        XCTAssertFalse(app.buttons["introUpgrade"].exists)
        app.swipeRight()
        XCTAssertTrue(app.staticTexts["introTitle1"].waitForExistence(timeout: 5))
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["introTitle2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["finishIntro"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["finishIntro"].label, "Get started")
        XCTAssertEqual(app.buttons["finishIntro"].frame.minY, firstButtonFrame.minY, accuracy: 1)
        XCTAssertEqual(app.buttons["finishIntro"].frame.height, firstButtonFrame.height, accuracy: 1)
        app.buttons["finishIntro"].tap()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.otherElements["remaining-workouts"].exists)
        XCTAssertFalse(app.staticTexts["Find a session to make your own."].exists)
        app.tabBars.buttons["Library"].tap()
        XCTAssertFalse(app.otherElements["remaining-workouts"].exists)
        app.tabBars.buttons["Explore"].tap()
        capture(app, "New library - Allowance hidden")
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        app.buttons["saveExample"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(app.otherElements["remaining-workouts"].exists)
        capture(app, "Partial free usage - Counter remains hidden")
        app.terminate()
        app.launchArguments = ["--uitesting", "--show-intro"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["skipIntro"].exists)
        XCTAssertFalse(app.otherElements["remaining-workouts"].exists)
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<4 where !app.buttons["replayIntro"].isHittable { app.swipeUp() }
        app.buttons["replayIntro"].tap()
        XCTAssertTrue(app.staticTexts["introTitle0"].waitForExistence(timeout: 5))
        app.buttons["skipIntro"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    @MainActor func testSkipPersistsAndSettingsHasNoUpgrade() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "--show-intro", "--reset-intro", "-AppleInterfaceStyle", "Dark"]
        app.launch()
        XCTAssertTrue(app.buttons["skipIntro"].waitForExistence(timeout: 5))
        capture(app, "Intro - Dark appearance")
        app.buttons["skipIntro"].tap()
        XCTAssertTrue(app.navigationBars["Explore"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["allowanceUpgrade"].exists)
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        app.buttons["saveExample"].tap()
        app.buttons["Choose a date"].tap()
        app.buttons["saveDate"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.buttons["allowanceUpgrade"].exists)
        XCTAssertFalse(app.buttons["openPro"].exists)
        app.terminate()
        app.launchArguments = ["--uitesting", "--show-intro"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["skipIntro"].exists)
    }
    @MainActor func testLargeTextKeepsNavigationAccessible() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library", "--show-intro", "--reset-intro", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["nextIntro"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["nextIntro"].isHittable)
        for _ in 0..<2 { app.buttons["nextIntro"].tap() }
        XCTAssertFalse(app.buttons["introUpgrade"].exists)
        XCTAssertTrue(app.buttons["finishIntro"].isHittable)
        app.buttons["finishIntro"].tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertFalse(app.otherElements["remaining-workouts"].exists)
    }
    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
