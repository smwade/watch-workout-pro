import XCTest
import WorkoutKit
@testable import WatchWorkoutPro

@MainActor final class FakeScheduler: WorkoutScheduling {
    var supported = true
    var limit = 15
    var allowed = true
    var entries: [ScheduledWorkoutPlan] = []
    var publishCount = 0
    var onSchedule: (() async -> Void)?
    func authorized(requestPermission: Bool) async -> Bool { allowed }
    func workouts() async -> [ScheduledWorkoutPlan] { entries }
    func schedule(_ plan: WorkoutPlan, at date: DateComponents) async {
        publishCount += 1
        let callback = onSchedule; onSchedule = nil
        await callback?()
        entries.append(ScheduledWorkoutPlan(plan, date: date))
    }
    func remove(_ plan: WorkoutPlan, at date: DateComponents) async { entries.removeAll { $0.plan.id == plan.id && Calendar.current.date(from: $0.date) == Calendar.current.date(from: date) } }
}
final class SchedulingTests: XCTestCase {
    @MainActor func testDeletionDuringPublicationDrainsQueuedRemoval() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        let entry = try store.schedule(WorkoutSpec.examples[1], on: Date())[0]
        let fake = FakeScheduler(); let service = AppleWorkoutService(scheduler: fake)
        fake.onSchedule = {
            try! store.removeEntry(entry.id)
            await service.sync(store)
        }
        await service.sync(store)
        XCTAssertEqual(fake.publishCount, 1)
        XCTAssertTrue(fake.entries.isEmpty, "An in-flight publication must be removed in the queued pass")
        XCTAssertTrue(store.state.schedule.isEmpty)
        XCTAssertTrue(store.state.removals.isEmpty)
    }
    @MainActor func testRepeatedSyncPublishesAllFourWeeksWithoutAnAppDateCutoff() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        try store.schedule(WorkoutSpec.examples[1], on: Date(), weekly: true)
        let fake = FakeScheduler(); let service = AppleWorkoutService(scheduler: fake)
        await service.sync(store); await service.sync(store)
        XCTAssertEqual(fake.publishCount, 4)
        XCTAssertEqual(store.state.schedule.filter(\.published).count, 4)
    }
    @MainActor func testCapacityDoesNotClaimPublication() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        try store.schedule(WorkoutSpec.examples[1], on: Date())
        let fake = FakeScheduler(); fake.limit = 0
        await AppleWorkoutService(scheduler: fake).sync(store)
        XCTAssertEqual(fake.publishCount, 0)
        XCTAssertFalse(store.state.schedule[0].published)
        XCTAssertEqual(store.state.schedule[0].status, "Saved · Apple’s schedule is full")
    }
    @MainActor func testDistantDatesUseAppleCapacityAndRetryWhenSpaceReturns() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        let distant = Calendar.current.date(byAdding: .year, value: 1, to: Date())!
        try store.schedule(WorkoutSpec.examples[1], on: distant, weekly: true)
        let fake = FakeScheduler(); fake.limit = 2
        let service = AppleWorkoutService(scheduler: fake)
        await service.sync(store)
        XCTAssertEqual(fake.publishCount, 2)
        XCTAssertEqual(store.state.schedule.filter(\.published).count, 2)
        XCTAssertEqual(store.state.schedule.filter { $0.status == "Saved · Apple’s schedule is full" }.count, 2)
        fake.limit = 4
        await service.sync(store)
        XCTAssertEqual(fake.publishCount, 4)
        XCTAssertTrue(store.state.schedule.allSatisfy(\.published))
    }
    @MainActor func testCompletedSessionIsNotRepublishedWhenAppleNoLongerReturnsIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryStore(file: directory.appending(path: "library.json"))
        try store.schedule(WorkoutSpec.examples[1], on: Date())
        var next = store.state; next.schedule[0].complete = true; try store.commit(next)
        let fake = FakeScheduler()
        await AppleWorkoutService(scheduler: fake).sync(store)
        XCTAssertEqual(fake.publishCount, 0)
        XCTAssertTrue(store.state.schedule[0].complete)
    }
    func testManualSchedulesAndRemovalsRequestRefreshWithoutMCP() {
        let now = Date()
        var state = LibraryState()
        XCTAssertFalse(WorkoutRefreshPolicy.needsRefresh(state, connectorConnected: false, now: now))
        XCTAssertTrue(WorkoutRefreshPolicy.needsRefresh(state, connectorConnected: true, now: now))
        state.schedule = [ScheduleEntry(workout: WorkoutSpec.examples[1], date: now)]
        XCTAssertTrue(WorkoutRefreshPolicy.needsRefresh(state, connectorConnected: false, now: now))
        state.schedule[0].complete = true
        XCTAssertFalse(WorkoutRefreshPolicy.needsRefresh(state, connectorConnected: false, now: now))
        state.schedule = []
        state.removals = [ScheduleEntry(workout: WorkoutSpec.examples[1], date: now)]
        XCTAssertTrue(WorkoutRefreshPolicy.needsRefresh(state, connectorConnected: false, now: now))
    }
    func testSwimSendOffConvertsWithoutChangingFixedRest() throws {
        let spec = WorkoutSpec.examples[0]
        let plan = try spec.applePlan()
        guard case .custom(let custom) = plan.workout else { return XCTFail("Expected intervals") }
        XCTAssertEqual(custom.blocks[0].steps[1].step.goal, .time(15, .seconds))
        XCTAssertEqual(custom.blocks[1].steps[0].step.goal, .poolSwimDistanceWithTime(.init(value: 100, unit: .yards), .init(value: 105, unit: .seconds)))
        XCTAssertEqual(custom.blocks[1].iterations, 8)
    }
}
