import XCTest
@testable import WatchWorkoutPro

final class WorkoutTests: XCTestCase {
    @MainActor func testLibraryRenameCopiesExistingDataWithoutOverwritingNewLibrary() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = directory.appending(path: "WorkoutToWatch/library.json")
        let renamed = directory.appending(path: "WatchWorkoutPro/library.json")
        let original = LibraryStore(file: legacy)
        try original.save(WorkoutSpec.examples[0])
        let data = try Data(contentsOf: legacy)
        try LibraryStore.migrateLibrary(from: legacy, to: renamed)
        XCTAssertEqual(try Data(contentsOf: renamed), data)
        XCTAssertEqual(try Data(contentsOf: legacy), data)
        let migrated = LibraryStore(file: renamed)
        try migrated.save(WorkoutSpec.examples[1])
        try LibraryStore.migrateLibrary(from: legacy, to: renamed)
        XCTAssertEqual(LibraryStore(file: renamed).state.workouts.count, 2)
    }
    func testSwimExampleCountsRepeatedDistanceButNotRest() throws {
        let swim = WorkoutSpec.examples[0]
        try swim.validate()
        XCTAssertEqual(swim.distance, 1500)
        XCTAssertEqual(swim.blocks[1].steps[0].goal, .sendOff)
        XCTAssertEqual(swim.blocks[1].steps[0].seconds, 105)
    }
    func testRejectsInvalidPoolLengthsAndSendOffOnRun() {
        var swim = WorkoutSpec.examples[0]
        swim.poolLength = 33
        XCTAssertThrowsError(try swim.validate())
        var run = WorkoutSpec.examples[1]
        run.blocks[0].steps[0].goal = .sendOff
        XCTAssertThrowsError(try run.validate())
    }
    func testRejectsZeroRepeatsAndDuplicateStepIDs() {
        var workout = WorkoutSpec.examples[0]
        workout.blocks[0].repeats = 0
        XCTAssertThrowsError(try workout.validate())
        workout = WorkoutSpec.examples[0]
        workout.blocks[0].steps.append(workout.blocks[0].steps[0])
        XCTAssertThrowsError(try workout.validate())
    }
    func testMinimalJSONDecodesDefaultsAndUnknownGoalFails() throws {
        let id = UUID()
        let json = """
        {"schemaVersion":1,"workouts":[{"id":"\(id)","name":"Quick swim","sport":"swimming","blocks":[{"steps":[{"goal":"distance","value":100}]}]}]}
        """
        let bundle = try JSONDecoder().decode(WorkoutBundle.self, from: Data(json.utf8))
        try bundle.workouts[0].validate()
        XCTAssertEqual(bundle.workouts[0].unit, .yards)
        XCTAssertEqual(bundle.workouts[0].blocks[0].repeats, 1)
        XCTAssertThrowsError(try JSONDecoder().decode(WorkoutBundle.self, from: Data(json.replacingOccurrences(of: "distance", with: "reps").utf8)))
    }
    func testUnsupportedAIPrescriptionIsRejectedInsteadOfDiscarded() throws {
        let json = """
        {"schemaVersion":1,"workouts":[{"id":"74D01BD9-8B94-4DAF-936A-EEECBF4FF0C0","name":"Run","sport":"running","blocks":[{"steps":[{"goal":"time","value":100,"pace":"5:00/km"}]}]}]}
        """
        XCTAssertThrowsError(try JSONDecoder().decode(WorkoutBundle.self, from: Data(json.utf8))) { error in
            XCTAssertTrue(error.localizedDescription.contains("pace"))
        }
    }
    @MainActor func testAtomicImportUpsertPersistenceAndScheduleSnapshots() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "library.json")
        let store = LibraryStore(file: file)
        var swim = WorkoutSpec.examples[0]
        let json = try store.exportJSON([swim])
        try store.importJSON(json); try store.importJSON(json)
        XCTAssertEqual(store.state.workouts.count, 1)
        let first = try store.schedule(swim, on: Date())[0]
        XCTAssertEqual(try store.schedule(swim, on: Date())[0].id, first.id)
        swim.name = "Updated name"; try store.importJSON(store.exportJSON([swim]))
        XCTAssertEqual(store.state.schedule[0].workout.name, "The lunch-break swim")
        var invalid = swim.duplicate(); invalid.blocks = []
        XCTAssertThrowsError(try store.importJSON(store.exportJSON([swim.duplicate(), invalid])))
        XCTAssertEqual(store.state.workouts.count, 1)
        let restored = LibraryStore(file: file)
        XCTAssertEqual(restored.state.workouts[0].name, "Updated name")
        XCTAssertEqual(restored.state.schedule[0].id, first.id)
        try restored.removeEntry(first.id)
        XCTAssertTrue(restored.state.schedule.isEmpty)
        XCTAssertEqual(restored.state.removals[0].id, first.id)
    }
    @MainActor func testWeeklyDatesAndMoveQueueOldSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        let entries = try store.schedule(WorkoutSpec.examples[0], on: Date(), weekly: true)
        XCTAssertEqual(entries.count, 4)
        let date = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        try store.moveEntry(entries[0].id, to: date)
        XCTAssertEqual(store.state.schedule.count, 4)
        XCTAssertEqual(store.state.removals.first?.id, entries[0].id)
        XCTAssertFalse(store.state.schedule.contains { $0.id == entries[0].id })
    }
    @MainActor func testUnreadableLibraryIsNotOverwritten() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = Data("broken data".utf8); try bytes.write(to: file)
        let store = LibraryStore(file: file)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.save(WorkoutSpec.examples[0]))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }
}
