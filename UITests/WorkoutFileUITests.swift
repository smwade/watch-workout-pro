import XCTest

final class WorkoutFileUITests: XCTestCase {
    @MainActor func testCollectionImportsThroughGeneralImport() throws {
        try importPack(kind: "collection", category: "Collections")
    }
    @MainActor func testProgramImportsThroughGeneralImport() throws {
        try importPack(kind: "program", category: "Programs")
    }
    @MainActor private func importPack(kind: String, category: String) throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--reset-library"]
        app.launch()
        app.tabBars.buttons["Library"].tap()
        app.buttons["createWorkout"].tap()
        app.buttons["createFromImport"].tap()
        let weekday = kind == "program" ? ",\"weekday\":3" : ""
        let text = """
        {"schemaVersion":2,"workouts":[{"id":"C816D33B-63A8-4D52-BCCA-C8F15B3BF70E","name":"Zone 2 sample","sport":"running","blocks":[{"steps":[{"name":"Easy","goal":"time","value":300,"alert":{"kind":"heartRateZone","zone":2}}]}]}],"packs":[{"id":"15DD773D-75E9-4468-9BE2-45DE81036712","kind":"\(kind)","name":"Imported \(kind)","slots":[{"id":"008B4530-413D-493D-AE73-462E1C55EF32","workoutID":"C816D33B-63A8-4D52-BCCA-C8F15B3BF70E","week":1\(weekday)}]}]}
        """
        app.pasteImport(text)
        XCTAssertFalse(app.textViews["importJSON"].exists)
        let review = app.buttons["reviewImportPack"]
        for _ in 0..<5 where !review.isHittable { app.swipeUp() }
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save 1 workout"].exists)
        review.tap()
        let save = app.buttons["Save to my \(category.lowercased())"]
        for _ in 0..<5 where !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Import \(kind) review"; capture.lifetime = .keepAlways; add(capture)
        save.tap()
        XCTAssertTrue(app.segmentedControls["libraryCategory"].waitForExistence(timeout: 5))
        app.segmentedControls["libraryCategory"].buttons[category].tap()
        XCTAssertTrue(app.staticTexts["Imported \(kind)"].waitForExistence(timeout: 5))
        app.terminate(); app.launchArguments = ["--uitesting"]; app.launch()
        app.tabBars.buttons["Library"].tap()
        app.segmentedControls["libraryCategory"].buttons[category].tap()
        XCTAssertTrue(app.staticTexts["Imported \(kind)"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertFalse(app.buttons["activeProgram"].exists)
    }
}
