import XCTest
import CloudKit
@testable import WatchWorkoutPro

final class CollectionTests: XCTestCase {
    func testCancelledCloudOperationsDoNotShowFailureAlerts() {
        XCTAssertNil(CollectionSync.errorMessage(for: CancellationError()))
        XCTAssertNil(CollectionSync.errorMessage(for: CKError(.operationCancelled)))
        XCTAssertNil(CollectionSync.errorMessage(for: URLError(.cancelled)))
        let cancelled = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: ["zone": CKError(.operationCancelled)]])
        XCTAssertNil(CollectionSync.errorMessage(for: cancelled))
        let wrapped = NSError(domain: "CollectionTest", code: 1, userInfo: [NSUnderlyingErrorKey: CKError(.operationCancelled)])
        XCTAssertNil(CollectionSync.errorMessage(for: wrapped))
    }
    func testRealCloudFailuresStillShowErrorsIncludingMixedPartialFailures() {
        XCTAssertNotNil(CollectionSync.errorMessage(for: CKError(.networkUnavailable)))
        XCTAssertNotNil(CollectionSync.errorMessage(for: CKError(.permissionFailure)))
        let mixed = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [
            "cancelled": CKError(.operationCancelled), "denied": CKError(.permissionFailure)
        ]])
        XCTAssertNotNil(CollectionSync.errorMessage(for: mixed))
    }
    @MainActor func testCancelledRefreshPreservesCachedCollectionsAndReleasesBusyState() async throws {
        let store = store()
        var collection = try store.createCollection(name: "Cached collection")
        collection.cloud = .init(zoneName: "collection-test", ownerName: "owner", isOwner: false, isShared: true, canContribute: true, memberCount: 2)
        try store.saveCollection(collection)
        let sync = CollectionSync()
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await sync.refresh(store)
                XCTFail("Cancelled refresh should stop before contacting iCloud")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
        }
        await task.value
        XCTAssertEqual(store.collections, [collection])
        XCTAssertFalse(sync.busy)
        XCTAssertNil(sync.error)
    }

    @MainActor private func store() -> LibraryStore {
        LibraryStore(file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "library.json"))
    }
    @MainActor func testExistingLibraryLoadsWithoutCollectionsAndCollectionsPersist() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "library.json")
        try Data("{\"workouts\":[],\"schedule\":[],\"removals\":[]}".utf8).write(to: file)
        let store = LibraryStore(file: file)
        XCTAssertNil(store.loadError)
        XCTAssertTrue(store.collections.isEmpty)
        let collection = try store.createCollection(name: "  Swim buddies  ")
        XCTAssertEqual(collection.name, "Swim buddies")
        let restored = LibraryStore(file: file)
        XCTAssertEqual(restored.collections, [collection])
        XCTAssertThrowsError(try restored.createCollection(name: " \n "))
        XCTAssertThrowsError(try restored.createCollection(name: String(repeating: "x", count: 81)))
    }
    @MainActor func testContributionsAndPersonalCopiesAreIndependentOfLibraryAndSchedule() async throws {
        let store = store()
        let sync = CollectionSync()
        var source = WorkoutSpec.examples[0]
        try store.save(source)
        let scheduled = try store.schedule(source, on: Date())[0]
        let collection = try store.createCollection(name: "Swim buddies")
        try await sync.add([source], to: collection.id, store: store)
        let shared = try XCTUnwrap(store.collection(collection.id)?.workouts.first)
        XCTAssertNotEqual(shared.id, source.id)
        XCTAssertFalse(shared.favorite)
        source.name = "Edited personal swim"
        try store.save(source)
        XCTAssertEqual(store.collection(collection.id)?.workouts.first?.name, "The lunch-break swim")
        var personal = try store.savePersonalCopy(shared)
        XCTAssertNotEqual(personal.id, shared.id)
        personal.name = "My version"
        try store.save(personal)
        try await sync.removeWorkout(shared, from: collection.id, store: store)
        XCTAssertTrue(try XCTUnwrap(store.collection(collection.id)).workouts.isEmpty)
        XCTAssertEqual(store.state.workouts.count, 2)
        XCTAssertEqual(store.state.schedule.first, scheduled)
        try await sync.rename(collection.id, name: "Swim club", store: store)
        XCTAssertEqual(store.collection(collection.id)?.name, "Swim club")
        try await sync.remove(collection.id, store: store)
        XCTAssertTrue(store.collections.isEmpty)
        XCTAssertEqual(store.state.workouts.count, 2)
        XCTAssertEqual(store.state.schedule.first, scheduled)
    }
    @MainActor func testCloudCacheReplacementPreservesLocalCollectionsAndPersonalData() throws {
        let store = store()
        let local = try store.createCollection(name: "Local")
        try store.save(WorkoutSpec.examples[0])
        var remote = WorkoutCollection(name: "Friends")
        remote.cloud = .init(zoneName: "collection-test", ownerName: "owner", isOwner: false, isShared: true, canContribute: true, memberCount: 3)
        try store.replaceCloudCollections([remote], account: "one")
        XCTAssertEqual(store.collections.count, 2)
        remote.name = "Renamed by owner"
        try store.replaceCloudCollections([remote], account: "one")
        XCTAssertEqual(store.collection(remote.id)?.name, "Renamed by owner")
        try store.replaceCloudCollections([], account: "two")
        XCTAssertEqual(store.collections, [local])
        XCTAssertEqual(store.state.workouts.count, 1)
        XCTAssertEqual(store.state.collectionCloudAccount, "two")
    }
    @MainActor func testReadOnlyMemberCannotContributeOrRenameAndInvalidAddsAreAtomic() async throws {
        let store = store()
        let sync = CollectionSync()
        var collection = try store.createCollection(name: "Read only")
        collection.cloud = .init(zoneName: "collection-test", ownerName: "owner", isOwner: false, isShared: true, canContribute: false, memberCount: 2)
        try store.saveCollection(collection)
        do { try await sync.add([WorkoutSpec.examples[0]], to: collection.id, store: store); XCTFail("Read-only member added a workout") } catch {}
        do { try await sync.rename(collection.id, name: "Changed", store: store); XCTFail("Member renamed collection") } catch {}
        XCTAssertEqual(store.collection(collection.id), collection)
        let local = try store.createCollection(name: "Local")
        var invalid = WorkoutSpec.examples[0]; invalid.blocks = []
        do { try await sync.add([WorkoutSpec.examples[0], invalid], to: local.id, store: store); XCTFail("Invalid batch was saved") } catch {}
        XCTAssertTrue(try XCTUnwrap(store.collection(local.id)).workouts.isEmpty)
        XCTAssertFalse(sync.busy)
    }
    @MainActor func testCloudWorkoutRoundTripRejectsMismatchedIDsAndInvalidPayloads() throws {
        let workout = try WorkoutCollection.snapshot(WorkoutSpec.examples[0])
        let zone = CKRecordZone.ID(zoneName: "test", ownerName: CKCurrentUserDefaultName)
        let record = try CollectionSync.workoutRecord(workout, zone: zone)
        XCTAssertEqual(try CollectionSync.decodeWorkout(record), workout)
        var mismatch = workout; mismatch.id = UUID()
        record["payload"] = try JSONEncoder().encode(mismatch) as CKRecordValue
        XCTAssertThrowsError(try CollectionSync.decodeWorkout(record))
        record["payload"] = Data("broken".utf8) as CKRecordValue
        XCTAssertThrowsError(try CollectionSync.decodeWorkout(record))
    }
}
