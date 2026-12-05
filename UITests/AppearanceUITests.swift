import XCTest

// Run in both appearances using `xcrun simctl ui <device> appearance light|dark`.
// Launch arguments alone do not reliably override iOS Simulator appearance.
final class AppearanceUITests: XCTestCase {
    @MainActor func testThemeSelectionPersistsAcrossScreensAndRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let themeLink = app.buttons["openColorTheme"]
        XCTAssertTrue(themeLink.waitForExistence(timeout: 5))
        XCTAssertLessThan(themeLink.frame.minY, app.buttons["leaveReview"].frame.minY)
        capture(app, "Settings - Preferences above Help")
        themeLink.tap()
        for theme in ["ocean", "forest", "rose", "standard"] {
            app.buttons["colorTheme-\(theme)"].tap()
            XCTAssertEqual(app.buttons["colorTheme-\(theme)"].value as? String, "Selected")
            capture(app, "Color theme - \(theme)")
        }
        app.buttons["colorTheme-ocean"].tap()
        app.tabBars.buttons["Explore"].tap()
        capture(app, "Ocean - Explore")
        app.openExploreWorkout("The easy half hour", sport: "running")
        capture(app, "Ocean - Workout detail")
        app.terminate()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["openColorTheme"].tap()
        XCTAssertEqual(app.buttons["colorTheme-ocean"].value as? String, "Selected")
        for theme in ["ocean", "forest", "rose", "standard"] {
            app.buttons["colorTheme-\(theme)"].tap()
            capture(app, "Color theme after relaunch - \(theme)")
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["openAppIcon"].tap()
        for icon in ["standard", "ocean", "forest", "rose"] {
            XCTAssertTrue(app.buttons["appIcon-\(icon)"].exists)
        }
        capture(app, "App icon choices")
    }

    @MainActor func testSystemIconRequestConfirmsSelectionOrShowsRecoverableError() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["openAppIcon"].tap()
        let ocean = app.buttons["appIcon-ocean"]
        ocean.tap()
        let error = app.alerts["Couldn’t change app icon"]
        if error.waitForExistence(timeout: 5) {
            capture(app, "System icon request - Error feedback")
            app.alerts.buttons["OK"].tap()
            XCTAssertEqual(app.buttons["appIcon-standard"].value as? String, "Selected")
            XCTAssertTrue(ocean.isEnabled)
        } else {
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            if system.alerts.firstMatch.exists { system.alerts.buttons.firstMatch.tap() }
            XCTAssertTrue(ocean.waitForValue("Selected"))
            capture(app, "Ocean icon confirmed by iOS")
            app.terminate(); app.launch()
            app.tabBars.buttons["Settings"].tap()
            app.buttons["openAppIcon"].tap()
            XCTAssertEqual(ocean.value as? String, "Selected")
            app.buttons["appIcon-standard"].tap()
            if system.alerts.firstMatch.waitForExistence(timeout: 2) { system.alerts.buttons.firstMatch.tap() }
            XCTAssertTrue(app.buttons["appIcon-standard"].waitForValue("Selected"))
        }
    }

    @MainActor func testGradientAndPaintIconsCanBeSelectedAndRestored() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["openAppIcon"].tap()
        for name in ["aurora", "sunset", "brushwork", "spectrum"] {
            let choice = app.buttons["appIcon-\(name)"]
            for _ in 0..<5 where !choice.isHittable { app.swipeUp() }
            XCTAssertTrue(choice.isHittable)
        }
        capture(app, "Gradient and paint icon designs")
        let aurora = app.buttons["appIcon-aurora"]
        for _ in 0..<5 where !aurora.isHittable { app.swipeDown() }
        aurora.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.alerts.firstMatch.waitForExistence(timeout: 5) { system.alerts.buttons.firstMatch.tap() }
        XCTAssertFalse(app.alerts["Couldn’t change app icon"].exists)
        XCTAssertTrue(aurora.waitForValue("Selected"))
        capture(app, "Aurora icon selected")
        app.terminate(); app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["openAppIcon"].tap()
        for _ in 0..<5 where !aurora.isHittable { app.swipeUp() }
        XCTAssertEqual(aurora.value as? String, "Selected")
        let original = app.buttons["appIcon-standard"]
        for _ in 0..<5 where !original.isHittable { app.swipeDown() }
        original.tap()
        if system.alerts.firstMatch.waitForExistence(timeout: 5) { system.alerts.buttons.firstMatch.tap() }
        XCTAssertTrue(original.waitForValue("Selected"))
    }

    @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
        // Let native list redraws finish before recording visual evidence.
        Thread.sleep(forTimeInterval: 0.4)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}

private extension XCUIElement {
    func waitForValue(_ expected: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: self)
        return XCTWaiter.wait(for: [expectation], timeout: 10) == .completed
    }
}
