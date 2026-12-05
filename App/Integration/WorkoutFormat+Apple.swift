import Foundation
import HealthKit
import WorkoutKit

extension WorkoutLocation {
    var apple: HKWorkoutSessionLocationType { switch self { case .indoor: .indoor; case .outdoor: .outdoor; case .unknown: .unknown } }
}
extension SwimmingLocation {
    var apple: HKWorkoutSwimmingLocationType { switch self { case .pool: .pool; case .openWater: .openWater; case .unknown: .unknown } }
}
extension MultisportLeg {
    var apple: SwimBikeRunWorkout.Activity {
        switch sport { case .swimming: .swimming(swimmingLocation.apple); case .cycling: .cycling(location.apple); default: .running(location.apple) }
    }
}
extension WorkoutStepSpec {
    func appleGoal(unit: DistanceUnit) -> WorkoutGoal {
        switch goal {
        case .distance: .distance(value, unit.foundation)
        case .time: .time(value, .seconds)
        case .energy: .energy(value, .kilocalories)
        case .open: .open
        case .sendOff: .poolSwimDistanceWithTime(.init(value: value, unit: unit.foundation), .init(value: seconds, unit: .seconds))
        }
    }
}
extension AlertSpec {
    func appleAlert() throws -> any WorkoutAlert {
        try validate()
        let metric: WorkoutAlertMetric = self.metric == .average ? .average : .current
        let lower = value ?? 0, upper = upper ?? lower
        switch kind {
        case .heartRateZone: return HeartRateZoneAlert(zone: zone!)
        case .powerZone: return PowerZoneAlert(zone: zone!)
        case .heartRateRange: return HeartRateRangeAlert.heartRate(lower...upper)
        case .cadenceThreshold: return CadenceThresholdAlert.cadence(lower)
        case .cadenceRange: return CadenceRangeAlert.cadence(lower...upper)
        case .powerThreshold: return PowerThresholdAlert.power(lower, unit: .watts, metric: metric)
        case .powerRange: return PowerRangeAlert.power(lower...upper, unit: .watts, metric: metric)
        case .speedThreshold, .speedRange:
            func speed(_ value: Double) -> Double {
                switch unit! {
                case .secondsPerKilometer: 1000 / value
                case .secondsPerMile: 1609.344 / value
                case .kilometersPerHour: value / 3.6
                case .milesPerHour: value * 1609.344 / 3600
                default: value
                }
            }
            let a = speed(lower), b = speed(upper)
            if kind == .speedThreshold { return SpeedThresholdAlert.speed(a, unit: .metersPerSecond, metric: metric) }
            return SpeedRangeAlert.speed(min(a, b)...max(a, b), unit: .metersPerSecond, metric: metric)
        }
    }
}
