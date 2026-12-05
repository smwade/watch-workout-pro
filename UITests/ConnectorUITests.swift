import XCTest

final class ConnectorUITests: XCTestCase {
    @MainActor func testSettingsOmitsAISection() {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["replayIntro"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["AI"].exists)
        XCTAssertFalse(app.buttons["openAIImport"].exists)
        XCTAssertFalse(app.buttons["openMCPConnection"].exists)
    }
}
