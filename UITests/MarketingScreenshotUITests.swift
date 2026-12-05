import XCTest

/// Captures current native UI for the App Store artwork without generating or saving a workout.
final class MarketingScreenshotUITests: XCTestCase {
    @MainActor func testCaptureAppleIntelligenceAndSourceEntry() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createWithAI"].tap()
        app.buttons["createWithAppleIntelligence"].tap()
        XCTAssertTrue(app.textFields["onDeviceWorkoutRequest"].waitForExistence(timeout: 5))
        let ai = XCTAttachment(screenshot: app.screenshot())
        ai.name = "Marketing Apple Intelligence"
        ai.lifetime = .keepAlways
        add(ai)
        app.buttons["cancelOnDeviceWorkout"].tap()
        app.buttons["createFromPhoto"].tap()
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        let source = XCTAttachment(screenshot: app.screenshot())
        source.name = "Marketing Photo"
        source.lifetime = .keepAlways
        add(source)
    }
}
