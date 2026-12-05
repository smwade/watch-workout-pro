import AppIntents
import Foundation

struct WorkoutEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Saved workout"
    static let defaultQuery = WorkoutEntityQuery()
    var id: UUID
    var name: String
    var sport: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(sport)") }
    init(_ workout: WorkoutSpec) { id = workout.id; name = workout.name; sport = workout.sport.title }
}
struct WorkoutEntityQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [UUID]) async throws -> [WorkoutEntity] {
        LibraryStore.shared.state.workouts.filter { identifiers.contains($0.id) }.map(WorkoutEntity.init)
    }
    @MainActor func suggestedEntities() async throws -> [WorkoutEntity] { LibraryStore.shared.state.workouts.map(WorkoutEntity.init) }
    @MainActor func entities(matching string: String) async throws -> [WorkoutEntity] {
        LibraryStore.shared.state.workouts.filter { $0.name.localizedCaseInsensitiveContains(string) }.map(WorkoutEntity.init)
    }
}
/// The returned entity can feed Schedule workout in a user-created Shortcut.
struct CreateWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Create workout with Apple Intelligence"
    static let description = IntentDescription("Generate a workout on this device, review a summary, and confirm before saving. Requires iOS 26 with on-device intelligence available. Include activity, units and pool length in the description. Optionally choose a date to schedule it too.")
    @Parameter(title: "Workout description", requestValueDialog: "What workout would you like? Include your activity and any pool settings.") var request: String
    @Parameter(title: "Schedule date") var date: Date?
    static var parameterSummary: some ParameterSummary {
        Summary("Create a workout from \(\.$request)") { \.$date }
    }
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<WorkoutEntity> & ProvidesDialog {
        if let date, Calendar.current.startOfDay(for: date) < Calendar.current.startOfDay(for: Date()) {
            throw AppError.message("Choose today or a future date.")
        }
        let store = LibraryStore.shared
        let generationID = UUID()
        let spec = try await OnDeviceWorkoutAI.generate(request: request)
        let steps = spec.kind != .custom ? spec.kindSummary : ([spec.warmup].compactMap { $0 }.map { "Warmup: \($0.name), \($0.label(unit: spec.unit))" }
            + spec.blocks.map { block in "\(block.repeats) × " + block.steps.map { "\($0.name), \($0.label(unit: spec.unit))" }.joined(separator: "; ") }
            + [spec.cooldown].compactMap { $0 }.map { "Cooldown: \($0.name), \($0.label(unit: spec.unit))" }).joined(separator: ". ")
        let action = date.map { "Save and schedule for \($0.formatted(date: .abbreviated, time: .omitted))?" } ?? "Save this workout?"
        try await requestConfirmation(dialog: "\(spec.name). \(spec.summary). \(steps). \(spec.notes) \(action)")
        let entryID = try store.saveSmartWorkout(spec, generationID: generationID, on: date)?.id
        if let entryID {
            await AppleWorkoutService.shared.sync(store)
            let status = store.state.schedule.first { $0.id == entryID }?.status ?? "Saved locally"
            return .result(value: WorkoutEntity(spec), dialog: "Saved \(spec.name). \(status).")
        }
        return .result(value: WorkoutEntity(spec), dialog: "Saved \(spec.name). You can schedule it with Schedule workout.")
    }
}
struct ImportWorkoutsIntent: AppIntent {
    static let title: LocalizedStringResource = "Import workouts"
    static let description = IntentDescription("Save workouts from Watch Workout Pro version 2 JSON (version 1 imports also supported). Reusing a workout ID updates it. Does not schedule workouts.")
    @Parameter(title: "Workout JSON") var json: String
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let store = LibraryStore.shared
        let workouts = try store.importJSON(json)
        return .result(value: try store.exportJSON(workouts))
    }
}
struct ListWorkoutsIntent: AppIntent {
    static let title: LocalizedStringResource = "List saved workouts"
    static let description = IntentDescription("Return all saved workouts as version 2 JSON (version 1 imports also supported), including stable workout IDs.")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: try LibraryStore.shared.exportJSON(LibraryStore.shared.state.workouts))
    }
}
struct GetWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Get workout"
    @Parameter(title: "Workout") var workout: WorkoutEntity
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let store = LibraryStore.shared
        guard let spec = store.state.workouts.first(where: { $0.id == workout.id }) else { throw AppError.message("Workout not found.") }
        return .result(value: try store.exportJSON([spec]))
    }
}
struct ScheduleWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Schedule workout"
    static var parameterSummary: some ParameterSummary { Summary("Schedule \(\.$workout) on \(\.$date)") }
    static let description = IntentDescription("Save a workout on a date and try sending it to the Workout app on your paired watch if scheduling is already authorized. Returns the entry ID and status. Does not start a recording.")
    @Parameter(title: "Workout") var workout: WorkoutEntity
    @Parameter(title: "Date", requestValueDialog: "What date should I schedule it for?") var date: Date
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = LibraryStore.shared
        guard let spec = store.state.workouts.first(where: { $0.id == workout.id }) else { throw AppError.message("Workout not found.") }
        let entries = try store.schedule(spec, on: date)
        await AppleWorkoutService.shared.sync(store)
        let result = entries.compactMap { added in store.state.schedule.first { $0.id == added.id } }
        return .result(value: String(decoding: try JSONEncoder.scheduleEncoder.encode(result), as: UTF8.self), dialog: "Added \(spec.name) to your schedule for \(date.formatted(date: .abbreviated, time: .omitted)). \(result.first?.status ?? "Saved locally").")
    }
}
struct ListScheduleIntent: AppIntent {
    static let title: LocalizedStringResource = "List scheduled workouts"
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: String(decoding: try JSONEncoder.scheduleEncoder.encode(LibraryStore.shared.state.schedule.sorted { $0.date < $1.date }), as: UTF8.self))
    }
}
struct RemoveScheduledWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove scheduled workout"
    static let description = IntentDescription("Remove a dated session by its schedule entry UUID. Removal from your paired watch may wait until scheduling is available. The saved library workout is kept.")
    @Parameter(title: "Schedule entry ID") var scheduleID: String
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let id = UUID(uuidString: scheduleID), LibraryStore.shared.state.schedule.contains(where: { $0.id == id }) else { throw AppError.message("Schedule entry not found. Use List scheduled workouts to find the entry ID.") }
        try LibraryStore.shared.removeEntry(id)
        await AppleWorkoutService.shared.sync(LibraryStore.shared)
        return .result(value: LibraryStore.shared.state.removals.contains { $0.id == id } ? "Removed locally; Apple removal pending." : "Removed from schedule.")
    }
}
extension JSONEncoder {
    static var scheduleEncoder: JSONEncoder {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}
struct WorkoutShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CreateWorkoutIntent(), phrases: ["Create a workout in \(.applicationName)", "Make a workout with \(.applicationName)"], shortTitle: "Create with AI", systemImageName: "sparkles")
        AppShortcut(intent: ScheduleWorkoutIntent(), phrases: ["Schedule a workout in \(.applicationName)", "Schedule \(\.$workout) in \(.applicationName)"], shortTitle: "Schedule workout", systemImageName: "calendar.badge.plus")
        AppShortcut(intent: ListWorkoutsIntent(), phrases: ["Show my workouts in \(.applicationName)"], shortTitle: "My workouts", systemImageName: "square.stack")
        AppShortcut(intent: ListScheduleIntent(), phrases: ["Show my schedule in \(.applicationName)"], shortTitle: "My schedule", systemImageName: "calendar")
    }
}
