import XCTest

final class SharingUITests: XCTestCase {
    @MainActor func testSharingExplainsVisibilityAndOffersLinkAndFile() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Explore"].tap()
        app.openExploreWorkout("The lunch-break swim", sport: "swimming")
        let share = app.buttons["shareWorkout"]
        for _ in 0..<5 where !share.isHittable { app.swipeUp() }
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.staticTexts["Better together"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shareWorkoutLink"].exists)
        XCTAssertTrue(app.buttons["createWorkoutQRCode"].exists)
        XCTAssertTrue(app.buttons["Share a workout file"].exists)
        XCTAssertTrue(app.staticTexts["Anyone with the link or code can view this workout and its notes."].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Workout sharing"; screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
