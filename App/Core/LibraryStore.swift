import Foundation
import Observation

struct ScheduleEntry: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var workout: WorkoutSpec
    var date: Date
    var status = "Waiting to schedule with Apple"
    var published = false
    var complete = false
}
struct LibraryState: Codable, Sendable {
    var workouts: [WorkoutSpec] = []
    var schedule: [ScheduleEntry] = []
    var removals: [ScheduleEntry] = []
    var defaults: WorkoutDefaults?
    var connector: ConnectorLibraryState?
    var lifetimeUsage: LifetimeUsage?
    var collections: [WorkoutCollection]?
    var programs: [WorkoutCatalog]?
    var programWeeks: [ProgramWeek]?
    var collectionCloudAccount: String?
}
struct WorkoutBundle: Codable, Sendable {
    var schemaVersion = 2
    var workouts: [WorkoutSpec]
    init(workouts: [WorkoutSpec]) { self.workouts = workouts }
    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["schemaVersion", "workouts"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        workouts = try c.decode([WorkoutSpec].self, forKey: .workouts)
    }
}
@MainActor @Observable final class LibraryStore {
    static let shared = LibraryStore()
    private(set) var state = LibraryState()
    var loadError: String?
    private let file: URL
    let now: () -> Date
    let calendar: Calendar
    /// Legacy libraries seed the totals from records still available on this device.
    var lifetimeUsage: LifetimeUsage {
        state.lifetimeUsage ?? LifetimeUsage(
            workoutsCreated: state.workouts.count,
            sessionsScheduled: Set((state.schedule + state.removals).map(\.id)).count)
    }
    init(file: URL? = nil, now: @escaping () -> Date = { Date() }, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
        let testing = ProcessInfo.processInfo.arguments.contains("--uitesting")
        self.file = file ?? (testing ? URL.applicationSupportDirectory.appending(path: "WatchWorkoutPro-UITests/library.json") : URL.applicationSupportDirectory.appending(path: "WatchWorkoutPro/library.json"))
        if testing && ProcessInfo.processInfo.arguments.contains("--reset-library") { try? FileManager.default.removeItem(at: self.file) }
        do {
            if file == nil && !testing {
                try Self.migrateLibrary(from: URL.applicationSupportDirectory.appending(path: "WorkoutToWatch/library.json"), to: self.file)
            }
            if FileManager.default.fileExists(atPath: self.file.path) {
                state = try JSONDecoder().decode(LibraryState.self, from: Data(contentsOf: self.file))
            }
        } catch { loadError = "Your library could not be read. It has not been overwritten. \(error.localizedDescription)" }
    }
    static func migrateLibrary(from legacy: URL, to destination: URL) throws {
        guard !FileManager.default.fileExists(atPath: destination.path), FileManager.default.fileExists(atPath: legacy.path) else { return }
        let data = try Data(contentsOf: legacy)
        // Validate before copying; keep the original as a recoverable backup.
        _ = try JSONDecoder().decode(LibraryState.self, from: data)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func commit(_ next: LibraryState) throws {
        guard loadError == nil else { throw AppError.message(loadError!) }
        var next = next
        next.lifetimeUsage = usage(after: next)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(next)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        state = next
    }
    var workoutDefaults: WorkoutDefaults { state.defaults ?? .init() }
    func saveDefaults(_ defaults: WorkoutDefaults) throws {
        guard defaults.poolLength.isFinite, defaults.poolLength > 0, defaults.poolLength <= 100 else {
            throw AppError.message("Choose a pool length between 1 and 100.")
        }
        var next = state
        next.defaults = defaults
        try commit(next)
    }
    func newWorkout() -> WorkoutSpec { .new(defaults: workoutDefaults) }

    func save(_ workout: WorkoutSpec) throws {
        try workout.validate()
        var next = state
        if let index = next.workouts.firstIndex(where: { $0.id == workout.id }) { next.workouts[index] = workout }
        else { next.workouts.append(workout) }
        try commit(next)
    }
    func delete(_ workout: WorkoutSpec) throws {
        var next = state; next.workouts.removeAll { $0.id == workout.id }; try commit(next)
    }
    func addExamples() throws {
        var next = state
        next.workouts.append(contentsOf: WorkoutSpec.examples)
        try commit(next)
    }
    @discardableResult func importJSON(_ text: String) throws -> [WorkoutSpec] {
        guard text.utf8.count <= 1_000_000 else { throw AppError.message("Import files must be under 1 MB.") }
        let bundle: WorkoutBundle
        do { bundle = try JSONDecoder().decode(WorkoutBundle.self, from: Data(text.utf8)) }
        catch { throw AppError.message(ImportDiagnostics.describe(error)) }
        guard [1, 2].contains(bundle.schemaVersion), !bundle.workouts.isEmpty, bundle.workouts.count <= 100 else { throw AppError.message("Use schemaVersion 1 or 2 with 1–100 workouts.") }
        guard Set(bundle.workouts.map(\.id)).count == bundle.workouts.count else { throw AppError.message("Each workout in an import needs a unique ID.") }
        for workout in bundle.workouts { try workout.validate() }
        var next = state
        for workout in bundle.workouts {
            if let index = next.workouts.firstIndex(where: { $0.id == workout.id }) { next.workouts[index] = workout }
            else { next.workouts.append(workout) }
        }
        try commit(next)
        return bundle.workouts
    }
    func exportJSON(_ workouts: [WorkoutSpec]) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(WorkoutBundle(workouts: workouts)), as: UTF8.self)
    }
    @discardableResult func schedule(_ workout: WorkoutSpec, on date: Date, weekly: Bool = false) throws -> [ScheduleEntry] {
        try workout.validate()
        let day = calendar.startOfDay(for: date)
        guard day >= calendar.startOfDay(for: now()) else { throw AppError.message("Choose today or a future date.") }
        var next = state; var added: [ScheduleEntry] = []
        for week in 0..<(weekly ? 4 : 1) {
            let target = calendar.date(byAdding: .day, value: week * 7, to: day)!
            if let existing = next.schedule.first(where: { $0.workout.id == workout.id && calendar.isDate($0.date, inSameDayAs: target) }) {
                added.append(existing)
            } else {
                let entry = ScheduleEntry(workout: workout, date: target)
                next.schedule.append(entry); added.append(entry)
            }
        }
        try commit(next); return added
    }
    func removeEntry(_ id: UUID) throws {
        var next = state
        if let entry = next.schedule.first(where: { $0.id == id }) {
            next.removals.append(entry)
            next.schedule.removeAll { $0.id == id }
        }
        try commit(next)
    }
    func moveEntry(_ id: UUID, to date: Date) throws {
        let day = calendar.startOfDay(for: date)
        guard day >= calendar.startOfDay(for: now()) else { throw AppError.message("Choose today or a future date.") }
        var next = state
        guard let index = next.schedule.firstIndex(where: { $0.id == id }) else { throw AppError.message("Scheduled workout not found.") }
        let old = next.schedule[index]
        guard !next.schedule.contains(where: { $0.id != id && $0.workout.id == old.workout.id && calendar.isDate($0.date, inSameDayAs: day) }) else { throw AppError.message("This workout is already scheduled on that day.") }
        if calendar.isDate(old.date, inSameDayAs: day) { return }
        next.removals.append(old)
        next.schedule[index] = ScheduleEntry(workout: old.workout, date: day)
        try commit(next)
    }
    /// Count additions even if other records are deleted in the same transaction.
    /// Replacing a scheduled snapshot (a move or connector revision) is the same session.
    private func usage(after next: LibraryState) -> LifetimeUsage {
        var usage = lifetimeUsage
        let existingWorkouts = Set(state.workouts.map(\.id))
        usage.workoutsCreated += next.workouts.filter { !existingWorkouts.contains($0.id) }.count
        let existingSessions = Set(state.schedule.map(\.id))
        let nextSessions = Set(next.schedule.map(\.id))
        let retiredIDs = Set(next.removals.map(\.id))
        var replacements: [UUID: Int] = [:]
        for old in state.schedule where !nextSessions.contains(old.id) && retiredIDs.contains(old.id) {
            replacements[old.workout.id, default: 0] += 1
        }
        for entry in next.schedule where !existingSessions.contains(entry.id) {
            if replacements[entry.workout.id, default: 0] > 0 {
                replacements[entry.workout.id, default: 0] -= 1
            } else { usage.sessionsScheduled += 1 }
        }
        return usage
    }
    /// Save the workout and optional schedule entry in one disk write.
    @discardableResult func saveSmartWorkout(_ workout: WorkoutSpec, generationID: UUID, on date: Date? = nil) throws -> ScheduleEntry? {
        try workout.validate()
        var next = state
        if let index = next.workouts.firstIndex(where: { $0.id == workout.id }) { next.workouts[index] = workout }
        else { next.workouts.append(workout) }
        var entry: ScheduleEntry?
        if let date {
            let day = calendar.startOfDay(for: date)
            guard day >= calendar.startOfDay(for: now()) else { throw AppError.message("Choose today or a future date.") }
            if let existing = next.schedule.first(where: { $0.workout.id == workout.id && calendar.isDate($0.date, inSameDayAs: day) }) {
                entry = existing
            } else {
                let added = ScheduleEntry(workout: workout, date: day)
                next.schedule.append(added); entry = added
            }
        }
        try commit(next)
        return entry
    }

}
