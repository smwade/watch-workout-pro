import XCTest
@testable import WatchWorkoutPro

@MainActor final class FreeAccessTests: XCTestCase {
    func testExistingLibraryCanSaveAndRepeatPastFormerLimits() throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = LibraryStore(file: file)
        for _ in 0..<4 { try store.save(store.newWorkout()) }
        let reopened = LibraryStore(file: file)
        for _ in 0..<3 {
            try reopened.saveSmartWorkout(reopened.newWorkout(), generationID: UUID())
        }
        XCTAssertEqual(reopened.state.workouts.count, 7)
        XCTAssertEqual(try reopened.schedule(reopened.state.workouts[0], on: Date(), weekly: true).count, 4)
    }
}
