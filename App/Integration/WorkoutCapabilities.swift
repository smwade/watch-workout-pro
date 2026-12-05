import HealthKit
import WorkoutKit

extension Sport {
    var healthKitActivity: HKWorkoutActivityType {
        switch self {
        case .swimming: .swimming
        case .running: .running
        case .cycling: .cycling
        case .strength: .traditionalStrengthTraining
        case .functionalStrength: .functionalStrengthTraining
        case .hiit: .highIntensityIntervalTraining
        case .core: .coreTraining
        case .mixedCardio: .mixedCardio
        case .walking: .walking
        case .hiking: .hiking
        case .rowing: .rowing
        case .elliptical: .elliptical
        case .stairClimbing: .stairClimbing
        case .jumpRope: .jumpRope
        case .yoga: .yoga
        case .pilates: .pilates
        case .boxing: .boxing
        case .kickboxing: .kickboxing
        case .dance: .cardioDance
        case .flexibility: .flexibility
        case .cooldown: .cooldown
        case .other: .other
        }
    }
}

enum WorkoutCapabilities {
    static func sports(for kind: WorkoutKind) -> [Sport] {
        Sport.allCases.filter { sport in
            switch kind {
            case .custom: CustomWorkout.supportsActivity(sport.healthKitActivity)
            case .singleGoal: SingleGoalWorkout.supportsActivity(sport.healthKitActivity)
            case .pacer: PacerWorkout.supportsActivity(sport.healthKitActivity)
            case .swimBikeRun: [.swimming, .cycling, .running].contains(sport)
            }
        }
    }
    static var availableSports: [Sport] {
        Sport.allCases.filter { CustomWorkout.supportsActivity($0.healthKitActivity) }
    }

    static func goals(for sport: Sport, indoor: Bool) -> [GoalKind] {
        guard CustomWorkout.supportsActivity(sport.healthKitActivity) else { return [] }
        let location: HKWorkoutSessionLocationType = indoor ? .indoor : .outdoor
        return GoalKind.allCases.filter { kind in
            let goal: WorkoutGoal
            switch kind {
            case .distance:
                guard sport.supportsDistance else { return false }
                goal = .distance(100, .meters)
            case .energy: goal = .energy(100, .kilocalories)
            case .time: goal = .time(60, .seconds)
            case .open: goal = .open
            case .sendOff:
                guard sport == .swimming, indoor else { return false }
                goal = .poolSwimDistanceWithTime(.init(value: 100, unit: .meters), .init(value: 120, unit: .seconds))
            }
            return CustomWorkout.supportsGoal(goal, activity: sport.healthKitActivity, location: location)
        }
    }

    static func alerts(for sport: Sport, indoor: Bool) -> [AlertKind] {
        AlertKind.allCases.filter { kind in
            guard let alert = try? AlertSpec.example(kind).appleAlert() else { return false }
            return CustomWorkout.supportsAlert(alert, activity: sport.healthKitActivity, location: indoor ? .indoor : .outdoor)
        }
    }

    static func supportsHeartRate(for sport: Sport, indoor: Bool) -> Bool {
        CustomWorkout.supportsActivity(sport.healthKitActivity) && CustomWorkout.supportsAlert(
            HeartRateZoneAlert(zone: 2), activity: sport.healthKitActivity, location: indoor ? .indoor : .outdoor
        )
    }
}
