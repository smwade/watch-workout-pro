import Foundation
import WorkoutKit
import HealthKit

extension WorkoutSpec {
    func applePlan(id: UUID? = nil) throws -> WorkoutPlan {
        try validate()
        let activity = sport.healthKitActivity
        let location = resolvedLocation.apple
        switch kind {
        case .singleGoal:
            let appleGoal = goal!.appleGoal(unit: unit)
            guard SingleGoalWorkout.supportsActivity(activity), SingleGoalWorkout.supportsGoal(appleGoal, activity: activity, location: location) else { throw AppError.message("Apple Workout does not support this single goal for this activity and location.") }
            return WorkoutPlan(.goal(SingleGoalWorkout(activity: activity, location: location, swimmingLocation: swimmingLocation.apple, goal: appleGoal)), id: id ?? self.id)
        case .pacer:
            guard PacerWorkout.supportsActivity(activity) else { throw AppError.message("Apple Workout does not support a pacer for this activity.") }
            return WorkoutPlan(.pacer(PacerWorkout(activity: activity, location: location, distance: .init(value: pacerDistance!, unit: unit.foundation), time: .init(value: pacerTime!, unit: .seconds))), id: id ?? self.id)
        case .swimBikeRun:
            let legs = activities.map(\.apple)
            guard SwimBikeRunWorkout.supportsActivityOrdering(legs) else { throw AppError.message("Apple Workout does not support this multisport activity order. Adjust the swim/bike/run legs.") }
            return WorkoutPlan(.swimBikeRun(SwimBikeRunWorkout(activities: legs, displayName: name)), id: id ?? self.id)
        case .custom: break
        }
        guard CustomWorkout.supportsActivity(activity) else { throw AppError.message("Apple Workout does not support custom intervals for this activity.") }
        func convert(_ spec: WorkoutStepSpec) throws -> WorkoutStep {
            let goal = spec.appleGoal(unit: unit)
            guard CustomWorkout.supportsGoal(goal, activity: activity, location: location) else { throw AppError.message("Apple Workout does not support the goal in ‘\(spec.name)’ for this activity.") }
            let alert: (any WorkoutAlert)? = try spec.alert?.appleAlert() ?? spec.heartRateZone.map { HeartRateZoneAlert(zone: $0) }
            if let alert, !CustomWorkout.supportsAlert(alert, activity: activity, location: location) { throw AppError.message("Apple Workout does not support \(spec.targetSummary ?? "this alert") in ‘\(spec.name)’ for this activity and location.") }
            return WorkoutStep(goal: goal, alert: alert, displayName: spec.name)
        }
        let converted = try blocks.map { block in
            IntervalBlock(steps: try block.steps.map { spec in IntervalStep(spec.role == .work ? .work : .recovery, step: try convert(spec)) }, iterations: block.repeats)
        }
        let workout = CustomWorkout(activity: activity, location: location, displayName: name, warmup: try warmup.map(convert), blocks: converted, cooldown: try cooldown.map(convert))
        return WorkoutPlan(.custom(workout), id: id ?? self.id)
    }
}
@MainActor protocol WorkoutScheduling: AnyObject {
    var supported: Bool { get }
    var limit: Int { get }
    func authorized(requestPermission: Bool) async -> Bool
    func workouts() async -> [ScheduledWorkoutPlan]
    func schedule(_ plan: WorkoutPlan, at date: DateComponents) async
    func remove(_ plan: WorkoutPlan, at date: DateComponents) async
}
@MainActor final class SystemWorkoutScheduler: WorkoutScheduling {
    var supported: Bool { WorkoutScheduler.isSupported }
    var limit: Int { WorkoutScheduler.maxAllowedScheduledWorkoutCount }
    nonisolated func authorized(requestPermission: Bool) async -> Bool {
        if requestPermission { return await WorkoutScheduler.shared.requestAuthorization() == .authorized }
        return await WorkoutScheduler.shared.authorizationState == .authorized
    }
    func workouts() async -> [ScheduledWorkoutPlan] { await WorkoutScheduler.shared.scheduledWorkouts }
    func schedule(_ plan: WorkoutPlan, at date: DateComponents) async { await WorkoutScheduler.shared.schedule(plan, at: date) }
    func remove(_ plan: WorkoutPlan, at date: DateComponents) async { await WorkoutScheduler.shared.remove(plan, at: date) }
}
@MainActor @Observable final class AppleWorkoutService {
    static let shared = AppleWorkoutService()
    var busy = false
    var message: String?
    private let scheduler: any WorkoutScheduling
    private var pending = false
    private var pendingPermission = false
    init(scheduler: any WorkoutScheduling = SystemWorkoutScheduler()) { self.scheduler = scheduler }
    // Queue another pass if editing or an intent arrives while Apple is responding.
    func sync(_ store: LibraryStore, requestPermission: Bool = false) async {
        pending = true
        pendingPermission = pendingPermission || requestPermission
        guard !busy else { return }
        busy = true; defer { busy = false }
        while pending {
            pending = false
            let permission = pendingPermission
            pendingPermission = false
            await reconcile(store, requestPermission: permission)
        }
    }
    private func reconcile(_ store: LibraryStore, requestPermission: Bool) async {
        guard scheduler.supported else {
            message = "Apple Workout scheduling needs a compatible paired Apple Watch. Your workouts and dates are saved on this iPhone."
            return
        }
        guard await scheduler.authorized(requestPermission: requestPermission) else {
            message = "Allow workout scheduling to send your saved dates to Apple Workout. You can change access in Settings."
            return
        }
        // Persist each state change against the latest library; await points may allow editing.
        let removals = store.state.removals
        for entry in removals {
            guard let plan = try? entry.workout.applePlan(id: entry.id) else { continue }
            await scheduler.remove(plan, at: components(entry.date))
            let remaining = await scheduler.workouts()
            if !remaining.contains(where: { $0.plan.id == entry.id && sameDay($0.date, entry.date) }) {
                var next = store.state; next.removals.removeAll { $0.id == entry.id }
                do { try store.commit(next) } catch { message = error.localizedDescription; return }
            }
        }
        let today = Calendar.current.startOfDay(for: Date())
        let entries = store.state.schedule.sorted { $0.date < $1.date }
        for entry in entries {
            guard store.state.schedule.contains(where: { $0.id == entry.id }) else { continue }
            var status = entry.status; var published = false; var complete = entry.complete
            let existing = await scheduler.workouts()
            if let match = existing.first(where: { $0.plan.id == entry.id && sameDay($0.date, entry.date) }) {
                published = true; complete = match.complete
                status = complete ? "Completed in Apple Workout" : "Scheduled with Apple"
            } else if complete {
                status = "Completed in Apple Workout"
            } else if entry.date < today {
                status = "Past date · completion unavailable"
            } else if existing.count >= scheduler.limit {
                status = "Saved · Apple’s schedule is full"
            } else {
                do {
                    let plan = try entry.workout.applePlan(id: entry.id)
                    await scheduler.schedule(plan, at: components(entry.date))
                    let result = await scheduler.workouts()
                    published = result.contains { $0.plan.id == entry.id && sameDay($0.date, entry.date) }
                    status = published ? "Scheduled with Apple" : "Saved · Apple has not confirmed scheduling; retry"
                } catch { status = "Cannot send: \(error.localizedDescription)" }
            }
            var next = store.state
            if let index = next.schedule.firstIndex(where: { $0.id == entry.id }),
               next.schedule[index].status != status || next.schedule[index].published != published || next.schedule[index].complete != complete {
                next.schedule[index].status = status; next.schedule[index].published = published; next.schedule[index].complete = complete
                do { try store.commit(next) } catch { message = error.localizedDescription; return }
            }
        }
        message = nil
    }
    private func components(_ date: Date) -> DateComponents { Calendar.current.dateComponents([.year, .month, .day], from: date) }
    private func sameDay(_ components: DateComponents, _ date: Date) -> Bool {
        guard let candidate = Calendar.current.date(from: components) else { return false }
        return Calendar.current.isDate(candidate, inSameDayAs: date)
    }
}
