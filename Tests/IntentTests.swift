import XCTest
import AppIntents
@testable import WatchWorkoutPro

final class IntentTests: XCTestCase {
    @MainActor func testAIImportQueryAndGetReturnStructuredWorkout() async throws {
        let store = LibraryStore.shared
        let previous = store.state
        defer { try? store.commit(previous) }
        let workout = WorkoutSpec.examples[0]
        // Lifetime allowances survive clearing the library. Exercise an update so
        // this shared-store intent test also works on a previously used simulator.
        var fixture = previous
        if !fixture.workouts.contains(where: { $0.id == workout.id }) {
            var existing = workout
            existing.name = "Before intent import"
            fixture.workouts.append(existing)
        }
        try store.commit(fixture)
        let creationsBeforeImport = store.lifetimeUsage.workoutsCreated
        var intent = ImportWorkoutsIntent()
        intent.json = try store.exportJSON([workout])
        let imported = try await intent.perform()
        let output = try XCTUnwrap(imported.value)
        let bundle = try JSONDecoder().decode(WorkoutBundle.self, from: Data(output.utf8))
        XCTAssertEqual(bundle.workouts.first?.id, workout.id)
        XCTAssertEqual(store.state.workouts.first(where: { $0.id == workout.id })?.name, workout.name)
        _ = try await intent.perform()
        XCTAssertEqual(store.state.workouts.filter { $0.id == workout.id }.count, 1)
        XCTAssertEqual(store.lifetimeUsage.workoutsCreated, creationsBeforeImport)
        let entities = try await WorkoutEntityQuery().entities(for: [workout.id])
        XCTAssertEqual(entities.count, 1)
        var get = GetWorkoutIntent(); get.workout = try XCTUnwrap(entities.first)
        let result = try await get.perform()
        XCTAssertEqual(result.value, output)
        let listed = try await ListWorkoutsIntent().perform()
        XCTAssertTrue(try XCTUnwrap(listed.value).contains(workout.id.uuidString))
    }
    @MainActor func testAICreationRejectsPastScheduleDateBeforeSaving() async throws {
        let store = LibraryStore.shared
        let before = store.state
        var intent = CreateWorkoutIntent()
        intent.request = "Easy pool swim"
        intent.date = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        do {
            _ = try await intent.perform()
            XCTFail("A past date must be rejected.")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Choose today or a future date.")
        }
        XCTAssertEqual(store.state.workouts, before.workouts)
        XCTAssertEqual(store.state.schedule, before.schedule)
    }

}
