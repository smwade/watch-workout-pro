import Foundation

/// Collection workouts are snapshots with their own IDs, never references into the personal library.
struct WorkoutCollection: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var workouts: [WorkoutSpec] = []
    var cloud: CollectionCloudLocation?
    var sourcePackID: UUID?

    var canContribute: Bool { cloud?.canContribute ?? true }
    var isOwner: Bool { cloud?.isOwner ?? true }
    var subtitle: String {
        if let cloud { return cloud.isShared ? "Shared · \(cloud.memberCount) members" : "In iCloud" }
        return "Only on this device"
    }
    static func validatedName(_ text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80 else { throw AppError.message("Give your collection a name of 1–80 characters.") }
        return name
    }
    static func snapshot(_ workout: WorkoutSpec) throws -> WorkoutSpec {
        try workout.validate()
        var copy = workout
        copy.id = UUID()
        copy.favorite = false
        return copy
    }
}

struct CollectionCloudLocation: Codable, Equatable, Sendable {
    var zoneName: String
    var ownerName: String
    var isOwner: Bool
    var isShared: Bool
    var canContribute: Bool
    var memberCount: Int
    var containerIdentifier: String? = nil
}

extension LibraryStore {
    var collections: [WorkoutCollection] { (state.collections ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    func collection(_ id: UUID) -> WorkoutCollection? { state.collections?.first { $0.id == id } }

    @discardableResult func createCollection(name: String) throws -> WorkoutCollection {
        let collection = WorkoutCollection(name: try WorkoutCollection.validatedName(name))
        try saveCollection(collection)
        return collection
    }
    func saveCollection(_ collection: WorkoutCollection) throws {
        _ = try WorkoutCollection.validatedName(collection.name)
        guard Set(collection.workouts.map(\.id)).count == collection.workouts.count else { throw AppError.message("Collection workouts need unique IDs.") }
        for workout in collection.workouts { try workout.validate() }
        var next = state
        var collections = next.collections ?? []
        if let index = collections.firstIndex(where: { $0.id == collection.id }) { collections[index] = collection }
        else { collections.append(collection) }
        next.collections = collections
        try commit(next)
    }
    func removeCollection(_ id: UUID) throws {
        var next = state
        next.collections?.removeAll { $0.id == id }
        try commit(next)
    }
    /// Only a complete remote refresh may replace the cloud cache. Local collections are preserved.
    func replaceCloudCollections(_ collections: [WorkoutCollection], account: String) throws {
        var next = state
        let remoteIDs = Set(collections.map(\.id))
        next.collections = (next.collections ?? []).filter { $0.cloud == nil && !remoteIDs.contains($0.id) } + collections
        next.collectionCloudAccount = account
        try commit(next)
    }
    @discardableResult func savePersonalCopy(_ workout: WorkoutSpec) throws -> WorkoutSpec {
        let copy = try WorkoutCollection.snapshot(workout)
        try save(copy)
        return copy
    }
}
