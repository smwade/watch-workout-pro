import Foundation

/// A single import route for portable workouts and named collection/program packs.
/// Version 1 catalog files and version 1/2 workout bundles remain readable.
enum WorkoutFile {
    static let maximumBytes = 4_000_000
    case workouts(WorkoutBundle)
    case pack(WorkoutCatalog)

    static func review(_ text: String) throws -> Self {
        guard text.utf8.count <= maximumBytes else {
            throw AppError.message("Import files must be under 4 MB.")
        }
        let json = try AIHandoff.jsonText(text)
        let data = Data(json.utf8)
        let object: [String: Any]
        do {
            guard let dictionary = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw AppError.message("Use a JSON object with schemaVersion and workouts, plus packs for a collection or program.")
            }
            object = dictionary
        } catch let error as AppError { throw error }
        catch { throw AppError.message(ImportDiagnostics.describe(error)) }
        // Presence, rather than successful decoding, determines the format. A malformed
        // pack must never fall back to importing its workouts and lose its structure.
        if object.keys.contains("packs") {
            do {
                let packet = try WorkoutCatalog.decode(data)
                guard packet.packs.count == 1 else {
                    throw AppError.message("Import one collection or program per file.")
                }
                let references = Set(packet.packs[0].slots.map(\.workoutID))
                guard references == Set(packet.workouts.map(\.id)) else {
                    throw AppError.message("Every workout in this file must belong to its collection or program.")
                }
                return .pack(packet)
            } catch let error as AppError { throw error }
            catch { throw AppError.message(ImportDiagnostics.describe(error)) }
        }
        return .workouts(try AIHandoff.review(json))
    }
}

extension LibraryStore {
    /// Save a named pack without enrolling a program or scheduling any workouts.
    func importPack(_ packet: WorkoutCatalog) throws {
        _ = try packet.validated()
        guard packet.packs.count == 1, let pack = packet.packs.first else {
            throw AppError.message("Import one collection or program per file.")
        }
        if pack.kind == .program {
            try keepProgram(packet)
        } else if !collections.contains(where: { $0.sourcePackID == pack.id }) {
            let byID = Dictionary(uniqueKeysWithValues: packet.workouts.map { ($0.id, $0) })
            let copies = try pack.slots.map { try WorkoutCollection.snapshot(byID[$0.workoutID]!) }
            try saveCollection(.init(name: pack.name, workouts: copies, sourcePackID: pack.id))
        }
    }
}
