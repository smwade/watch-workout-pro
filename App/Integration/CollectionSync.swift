import CloudKit
import Observation
import SwiftUI
import UIKit

@MainActor @Observable final class CollectionSync {
    static let shared = CollectionSync()
    static let containerIdentifier = "iCloud.com.ordinaryrocket.watchworkoutpro"
    static let legacyContainerIdentifier = "iCloud.com.ordinaryrocket.workouttowatch"
    @ObservationIgnored private lazy var container = CKContainer(identifier: CollectionSync.containerIdentifier)
    @ObservationIgnored private lazy var legacyContainer = CKContainer(identifier: CollectionSync.legacyContainerIdentifier)
    private(set) var busy = false
    var error: String?

    // Scene/view tasks are cancelled routinely when the app loses focus or navigates.
    // CloudKit can wrap that cancellation in a partial failure or underlying error.
    nonisolated static func errorMessage(for error: Error) -> String? {
        if error is CancellationError { return nil }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return nil }
        if let cloudError = error as? CKError {
            if cloudError.code == .operationCancelled { return nil }
            if cloudError.code == .partialFailure {
                guard let failures = cloudError.partialErrorsByItemID, !failures.isEmpty else {
                    return error.localizedDescription
                }
                return failures.values.allSatisfy({ errorMessage(for: $0) == nil }) ? nil : error.localizedDescription
            }
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error,
           errorMessage(for: underlying) == nil { return nil }
        return error.localizedDescription
    }

    private func start() throws {
        guard !busy else { throw AppError.message("Wait for the current collection update to finish.") }
        busy = true
    }
    private func account() async throws -> String {
        guard try await container.accountStatus() == .available else {
            throw AppError.message("Sign in to iCloud in Settings to share collections.")
        }
        return try await container.userRecordID().recordName
    }
    private func checkAccount(_ store: LibraryStore) async throws -> String {
        let account = try await account()
        if let previous = store.state.collectionCloudAccount, previous != account {
            throw AppError.message("Your iCloud account has changed. Refresh collections before making changes.")
        }
        return account
    }
    private func database(_ location: CollectionCloudLocation) -> CKDatabase {
        let source = container(for: location)
        return location.isOwner ? source.privateCloudDatabase : source.sharedCloudDatabase
    }
    private func container(for location: CollectionCloudLocation) -> CKContainer {
        location.containerIdentifier == Self.containerIdentifier ? container : legacyContainer
    }
    private func zoneID(_ location: CollectionCloudLocation) -> CKRecordZone.ID {
        .init(zoneName: location.zoneName, ownerName: location.ownerName)
    }
    static func rootRecord(_ collection: WorkoutCollection, zone: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: "WorkoutCollection", recordID: .init(recordName: "collection", zoneID: zone))
        record["collectionID"] = collection.id.uuidString as CKRecordValue
        record["name"] = collection.name as CKRecordValue
        return record
    }
    static func workoutRecord(_ workout: WorkoutSpec, zone: CKRecordZone.ID) throws -> CKRecord {
        try workout.validate()
        let payload = try JSONEncoder().encode(workout)
        guard payload.count <= 900_000 else { throw AppError.message("This workout is too large to share through iCloud.") }
        let record = CKRecord(recordType: "CollectionWorkout", recordID: .init(recordName: workout.id.uuidString, zoneID: zone))
        record["payload"] = payload as CKRecordValue
        return record
    }
    static func decodeWorkout(_ record: CKRecord) throws -> WorkoutSpec {
        guard let payload = record["payload"] as? Data, payload.count <= 900_000 else { throw AppError.message("A shared workout could not be read.") }
        let workout = try JSONDecoder().decode(WorkoutSpec.self, from: payload)
        guard workout.id.uuidString == record.recordID.recordName else { throw AppError.message("A shared workout has an invalid ID.") }
        try workout.validate()
        return workout
    }
    private func save(_ records: [CKRecord], in database: CKDatabase) async throws {
        let result = try await database.modifyRecords(saving: records, deleting: [], atomically: true)
        for value in result.saveResults.values { _ = try value.get() }
    }
    private func fetchCollection(zone: CKRecordZone, owner: Bool, container: CKContainer) async throws -> WorkoutCollection? {
        let database = owner ? container.privateCloudDatabase : container.sharedCloudDatabase
        var records: [CKRecord.ID: CKRecord] = [:]
        var token: CKServerChangeToken?
        var more = true
        while more {
            let changes = try await database.recordZoneChanges(inZoneWith: zone.zoneID, since: token)
            for (id, result) in changes.modificationResultsByID { records[id] = try result.get().record }
            for deletion in changes.deletions { records.removeValue(forKey: deletion.recordID) }
            token = changes.changeToken
            more = changes.moreComing
        }
        // An interrupted initial upload may have created an empty zone. It is not a collection yet.
        guard let root = records.values.first(where: { $0.recordType == "WorkoutCollection" }) else { return nil }
        guard let idText = root["collectionID"] as? String, let id = UUID(uuidString: idText),
              let name = root["name"] as? String else { throw AppError.message("An iCloud collection could not be read. Your saved collections have been kept.") }
        let share = records.values.compactMap { $0 as? CKShare }.first
        let location = CollectionCloudLocation(zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName,
            isOwner: owner, isShared: share != nil,
            canContribute: owner || share?.currentUserParticipant?.permission == .readWrite,
            memberCount: share?.participants.count ?? 1, containerIdentifier: container.containerIdentifier)
        return WorkoutCollection(id: id, name: try WorkoutCollection.validatedName(name),
            workouts: try records.values.filter { $0.recordType == "CollectionWorkout" }.map(Self.decodeWorkout).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, cloud: location)
    }
    func refresh(_ store: LibraryStore) async throws {
        try Task.checkCancellation()
        guard !busy else { return }
        try start(); defer { busy = false }
        let account = try await account()
        var collections: [WorkoutCollection] = []
        for source in [container, legacyContainer] {
            for owner in [true, false] {
                let database = owner ? source.privateCloudDatabase : source.sharedCloudDatabase
                let zones = try await database.allRecordZones()
                for zone in zones where zone.zoneID.zoneName.hasPrefix("collection-") {
                    guard var collection = try await fetchCollection(zone: zone, owner: owner, container: source),
                          !collections.contains(where: { $0.id == collection.id }) else { continue }
                    // Unshared owned collections can move without changing anybody's access.
                    // Existing private shares stay in their original container to preserve membership.
                    if source.containerIdentifier == Self.legacyContainerIdentifier, owner, collection.cloud?.isShared == false {
                        let targetZone = CKRecordZone(zoneName: zone.zoneID.zoneName)
                        _ = try await container.privateCloudDatabase.save(targetZone)
                        guard collection.workouts.count <= 199 else { throw AppError.message("This collection is too large to migrate to the new iCloud container.") }
                        let records = [Self.rootRecord(collection, zone: targetZone.zoneID)] + (try collection.workouts.map { try Self.workoutRecord($0, zone: targetZone.zoneID) })
                        try await save(records, in: container.privateCloudDatabase)
                        collection.cloud = .init(zoneName: targetZone.zoneID.zoneName, ownerName: targetZone.zoneID.ownerName,
                            isOwner: true, isShared: false, canContribute: true, memberCount: 1, containerIdentifier: Self.containerIdentifier)
                    }
                    collections.append(collection)
                }
            }
        }
        try Task.checkCancellation()
        try store.replaceCloudCollections(collections, account: account)
    }
    func add(_ workouts: [WorkoutSpec], to id: UUID, store: LibraryStore) async throws {
        try start(); defer { busy = false }
        guard var collection = store.collection(id), collection.canContribute else { throw AppError.message("You have view-only access to this collection.") }
        let copies = try workouts.map(WorkoutCollection.snapshot)
        guard !copies.isEmpty else { return }
        guard collection.workouts.count + copies.count <= 199 else {
            throw AppError.message("A collection can hold up to 199 workouts. Create another collection for more sessions.")
        }
        if let cloud = collection.cloud {
            _ = try await checkAccount(store)
            try await save(copies.map { try Self.workoutRecord($0, zone: zoneID(cloud)) }, in: database(cloud))
        }
        collection.workouts.append(contentsOf: copies)
        try store.saveCollection(collection)
    }
    func removeWorkout(_ workout: WorkoutSpec, from id: UUID, store: LibraryStore) async throws {
        try start(); defer { busy = false }
        guard var collection = store.collection(id), collection.canContribute else { throw AppError.message("You have view-only access to this collection.") }
        if let cloud = collection.cloud {
            _ = try await checkAccount(store)
            _ = try await database(cloud).deleteRecord(withID: .init(recordName: workout.id.uuidString, zoneID: zoneID(cloud)))
        }
        collection.workouts.removeAll { $0.id == workout.id }
        try store.saveCollection(collection)
    }
    func rename(_ id: UUID, name: String, store: LibraryStore) async throws {
        try start(); defer { busy = false }
        let name = try WorkoutCollection.validatedName(name)
        guard var collection = store.collection(id), collection.isOwner else { throw AppError.message("Only the owner can rename this collection.") }
        if let cloud = collection.cloud {
            _ = try await checkAccount(store)
            let record = try await database(cloud).record(for: .init(recordName: "collection", zoneID: zoneID(cloud)))
            record["name"] = name as CKRecordValue
            var records = [record]
            if cloud.isShared {
                do {
                    let share = try await database(cloud).record(for: .init(recordName: CKRecordNameZoneWideShare, zoneID: zoneID(cloud)))
                    share[CKShare.SystemFieldKey.title] = name as CKRecordValue
                    records.append(share)
                } catch let error as CKError where error.code == .unknownItem { /* Sharing was stopped on another device. */ }
            }
            try await save(records, in: database(cloud))
        }
        collection.name = name
        try store.saveCollection(collection)
    }
    func remove(_ id: UUID, store: LibraryStore) async throws {
        try start(); defer { busy = false }
        guard let collection = store.collection(id) else { return }
        if let cloud = collection.cloud {
            _ = try await checkAccount(store)
            if cloud.isOwner { _ = try await database(cloud).deleteRecordZone(withID: zoneID(cloud)) }
            else { _ = try await database(cloud).deleteRecord(withID: .init(recordName: CKRecordNameZoneWideShare, zoneID: zoneID(cloud))) }
        }
        try store.removeCollection(id)
    }
    func sharing(_ id: UUID, store: LibraryStore) async throws -> CollectionShare {
        try start(); defer { busy = false }
        let account = try await checkAccount(store)
        guard var collection = store.collection(id) else { throw AppError.message("Collection not found.") }
        if collection.cloud == nil {
            let zone = CKRecordZone(zoneName: "collection-\(id.uuidString)")
            _ = try await container.privateCloudDatabase.save(zone)
            // Publish the complete collection atomically. A failed upload cannot expose a partial library.
            guard collection.workouts.count <= 199 else { throw AppError.message("A shared collection can hold up to 199 workouts.") }
            let records = [Self.rootRecord(collection, zone: zone.zoneID)] + (try collection.workouts.map { try Self.workoutRecord($0, zone: zone.zoneID) })
            // Fetch existing records on retry, preserving their change tags after an interrupted local save.
            let existing = try await container.privateCloudDatabase.records(for: records.map(\.recordID))
            let upload = try records.map { record -> CKRecord in
                guard let result = existing[record.recordID] else { return record }
                switch result {
                case .success(let saved):
                    for key in record.allKeys() { saved[key] = record[key] }
                    return saved
                case .failure(let error):
                    if let error = error as? CKError, error.code == .unknownItem { return record }
                    throw error
                }
            }
            try await save(upload, in: container.privateCloudDatabase)
            collection.cloud = .init(zoneName: zone.zoneID.zoneName, ownerName: zone.zoneID.ownerName, isOwner: true, isShared: false, canContribute: true, memberCount: 1, containerIdentifier: Self.containerIdentifier)
            var next = store.state
            next.collectionCloudAccount = account
            try store.commit(next)
            try store.saveCollection(collection)
        }
        let cloud = collection.cloud!
        let database = database(cloud)
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID(cloud))
        let share: CKShare
        do {
            guard let existing = try await database.record(for: shareID) as? CKShare else { throw AppError.message("Collection invitation could not be read.") }
            share = existing
        } catch let error as CKError where error.code == .unknownItem && cloud.isOwner {
            let created = CKShare(recordZoneID: zoneID(cloud))
            created[CKShare.SystemFieldKey.title] = collection.name as CKRecordValue
            created.publicPermission = .none
            try await save([created], in: database)
            guard let saved = try await database.record(for: shareID) as? CKShare else { throw AppError.message("Collection invitation could not be read.") }
            share = saved
        }
        collection.cloud?.isShared = true
        collection.cloud?.memberCount = share.participants.count
        try store.saveCollection(collection)
        return CollectionShare(share: share, container: container(for: cloud), title: collection.name)
    }
    func accept(_ metadata: CKShare.Metadata) async {
        do {
            guard [Self.containerIdentifier, Self.legacyContainerIdentifier].contains(metadata.containerIdentifier) else { throw AppError.message("This invitation belongs to a different app.") }
            let source = metadata.containerIdentifier == Self.containerIdentifier ? container : legacyContainer
            _ = try await source.accept(metadata)
            while busy { try await Task.sleep(for: .milliseconds(250)) }
            try await refresh(LibraryStore.shared)
        } catch { self.error = Self.errorMessage(for: error) }
    }
}

struct CollectionShare: Identifiable {
    let id = UUID()
    let share: CKShare
    let container: CKContainer
    let title: String
}
struct CollectionSharingSheet: UIViewControllerRepresentable {
    let item: CollectionShare
    let onChange: () -> Void
    let onError: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: item.share, container: item.container)
        controller.delegate = context.coordinator
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        return controller
    }
    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}
    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let parent: CollectionSharingSheet
        init(_ parent: CollectionSharingSheet) { self.parent = parent }
        func itemTitle(for csc: UICloudSharingController) -> String? { parent.item.title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            if let message = CollectionSync.errorMessage(for: error) { parent.onError(message) }
        }
        func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) { parent.onChange() }
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { parent.onChange() }
    }
}

final class CollectionAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = CollectionSceneDelegate.self
        return config
    }
}
final class CollectionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata { Task { await CollectionSync.shared.accept(metadata) } }
    }
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Task { await CollectionSync.shared.accept(metadata) }
    }
}
