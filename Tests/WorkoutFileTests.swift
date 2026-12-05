import XCTest
@testable import WatchWorkoutPro

@MainActor final class WorkoutFileTests: XCTestCase {
    private func packet(_ kind: CatalogPack.Kind = .collection) -> WorkoutCatalog {
        let workout = WorkoutSpec.examples[0]
        return .init(schemaVersion: 2, workouts: [workout], packs: [
            .init(kind: kind, name: "Screenshot examples", author: "", summary: "Sample targets",
                  slots: [.init(workoutID: workout.id, week: kind == .program ? 2 : 1,
                                weekday: kind == .program ? 3 : nil)])
        ])
    }
    private func json(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }
    private func reviewPack(_ text: String) throws -> WorkoutCatalog {
        guard case .pack(let packet) = try WorkoutFile.review(text) else {
            throw AppError.message("Expected a pack")
        }
        return packet
    }
    func testWorkoutBundlesStayWorkoutBundles() throws {
        let workouts = [WorkoutSpec.examples[0]]
        for version in [1, 2] {
            var bundle = WorkoutBundle(workouts: workouts); bundle.schemaVersion = version
            guard case .workouts(let result) = try WorkoutFile.review(json(bundle)) else {
                return XCTFail("Workout bundle was misclassified")
            }
            XCTAssertEqual(result.workouts, workouts)
        }
    }
    func testCollectionAndProgramFormatsAndLegacyPacks() throws {
        for kind in [CatalogPack.Kind.collection, .program] {
            for version in [1, 2] {
                var original = packet(kind); original.schemaVersion = version
                let result = try reviewPack("Here is the file:\n```json\n\(try json(original))\n```")
                XCTAssertEqual(result.packs, original.packs)
                XCTAssertEqual(result.workouts, original.workouts)
            }
        }
    }
    func testSavePacksPreservesIdentityAndDoesNotSchedule() throws {
        let store = LibraryStore(file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let collection = try reviewPack(json(packet()))
        try store.importPack(collection)
        try store.importPack(collection)
        XCTAssertEqual(store.collections.count, 1)
        XCTAssertEqual(store.collections[0].name, collection.packs[0].name)
        XCTAssertNotEqual(store.collections[0].workouts[0].id, collection.workouts[0].id)
        XCTAssertEqual(store.collections[0].workouts[0].blocks, collection.workouts[0].blocks)
        let program = try reviewPack(json(packet(.program)))
        try store.importPack(program)
        try store.importPack(program)
        XCTAssertEqual(store.state.programs?.count, 1)
        XCTAssertEqual(store.state.programs?.first?.packs, program.packs)
        XCTAssertTrue(store.state.workouts.isEmpty)
        XCTAssertTrue(store.state.schedule.isEmpty)
        XCTAssertTrue((store.state.programWeeks ?? []).isEmpty)
    }
    func testMalformedPacksNeverFallBackToLooseWorkouts() throws {
        var original = packet()
        original.packs[0].slots[0].workoutID = UUID()
        XCTAssertThrowsError(try WorkoutFile.review(json(original)))
        original = packet(); original.packs = []
        XCTAssertThrowsError(try WorkoutFile.review(json(original)))
        original = packet(); original.packs.append(packet().packs[0])
        XCTAssertThrowsError(try WorkoutFile.review(json(original)))
        original = packet(); var extra = original.workouts[0]; extra.id = UUID(); original.workouts.append(extra)
        XCTAssertThrowsError(try WorkoutFile.review(json(original)))
        XCTAssertThrowsError(try WorkoutFile.review("{\"schemaVersion\":2,\"workouts\":[],\"packs\":null}"))
    }
    func testUnknownPackAndSlotFieldsAreRejected() throws {
        let source = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json(packet(.program)).utf8)) as? [String: Any])
        for level in 0...2 {
            var object = source
            var packs = object["packs"] as! [[String: Any]]
            var slots = packs[0]["slots"] as! [[String: Any]]
            if level == 0 { object["scheduleNow"] = true }
            if level == 1 { packs[0]["startDate"] = "2026-11-09" }
            if level == 2 { slots[0]["dayOfWeek"] = 3 }
            packs[0]["slots"] = slots; object["packs"] = packs
            let text = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
            XCTAssertThrowsError(try WorkoutFile.review(text))
        }
    }
    func testShowcaseCollectionUsesTheActualImportDecoder() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "examples/screenshot-collection/Watch-Workout-Showcase.json"), encoding: .utf8)
        let result = try reviewPack(text)
        XCTAssertEqual(result.workouts.count, 14)
        XCTAssertEqual(result.packs.first?.kind, .collection)
        XCTAssertEqual(result.packs.first?.slots.count, 14)
    }
    func testPackSizeLimitAndUnsupportedVersion() throws {
        XCTAssertThrowsError(try WorkoutFile.review(String(repeating: " ", count: WorkoutFile.maximumBytes + 1)))
        var original = packet(); original.schemaVersion = 99
        XCTAssertThrowsError(try WorkoutFile.review(json(original)))
    }
}
