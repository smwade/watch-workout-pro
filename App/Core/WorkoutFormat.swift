import Foundation

enum WorkoutKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case custom, singleGoal, pacer, swimBikeRun
    var id: Self { self }
    var title: String { switch self { case .custom: "Intervals"; case .singleGoal: "Single goal"; case .pacer: "Pacer"; case .swimBikeRun: "Multisport" } }
}
enum WorkoutLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case indoor, outdoor, unknown
    var id: Self { self }
}
enum SwimmingLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case pool, openWater, unknown
    var id: Self { self }
}
struct MultisportLeg: Codable, Equatable, Sendable {
    var sport: Sport = .swimming
    var location: WorkoutLocation = .outdoor
    var swimmingLocation: SwimmingLocation = .openWater
    init(sport: Sport = .swimming, location: WorkoutLocation = .outdoor, swimmingLocation: SwimmingLocation = .openWater) {
        self.sport = sport; self.location = location; self.swimmingLocation = swimmingLocation
    }
    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["sport", "location", "swimmingLocation"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sport = try c.decode(Sport.self, forKey: .sport)
        location = try c.decodeIfPresent(WorkoutLocation.self, forKey: .location) ?? .outdoor
        swimmingLocation = try c.decodeIfPresent(SwimmingLocation.self, forKey: .swimmingLocation) ?? .openWater
    }
    var summary: String { "\(sport.title) · \(sport == .swimming ? swimmingLocation.rawValue : location.rawValue)" }
}
enum AlertKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case heartRateZone, heartRateRange, speedThreshold, speedRange, cadenceThreshold, cadenceRange, powerThreshold, powerRange, powerZone
    var id: Self { self }
    var title: String {
        switch self {
        case .heartRateZone: "Heart rate zone"
        case .heartRateRange: "Heart rate range"
        case .speedThreshold: "Speed / pace threshold"
        case .speedRange: "Speed / pace range"
        case .cadenceThreshold: "Cadence threshold"
        case .cadenceRange: "Cadence range"
        case .powerThreshold: "Power threshold"
        case .powerRange: "Power range"
        case .powerZone: "Power zone"
        }
    }
    var isZone: Bool { self == .heartRateZone || self == .powerZone }
    var isRange: Bool { [.heartRateRange, .speedRange, .cadenceRange, .powerRange].contains(self) }
    var supportsAverage: Bool { [.speedThreshold, .speedRange, .powerThreshold, .powerRange].contains(self) }
    var units: [AlertUnit] {
        switch self {
        case .heartRateZone, .powerZone: []
        case .heartRateRange, .cadenceRange, .cadenceThreshold: [.countPerMinute]
        case .powerRange, .powerThreshold: [.watts]
        case .speedRange, .speedThreshold: [.metersPerSecond, .kilometersPerHour, .milesPerHour, .secondsPerKilometer, .secondsPerMile]
        }
    }
}
enum AlertMetric: String, Codable, CaseIterable, Identifiable, Sendable {
    case current, average
    var id: Self { self }
}
enum AlertUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case countPerMinute, watts, metersPerSecond, kilometersPerHour, milesPerHour, secondsPerKilometer, secondsPerMile
    var id: Self { self }
    var title: String {
        switch self {
        case .countPerMinute: "/min"
        case .watts: "W"
        case .metersPerSecond: "m/s"
        case .kilometersPerHour: "km/h"
        case .milesPerHour: "mph"
        case .secondsPerKilometer: "sec/km"
        case .secondsPerMile: "sec/mi"
        }
    }
}
struct AlertSpec: Codable, Equatable, Sendable {
    var kind: AlertKind
    var value: Double?
    var upper: Double?
    var zone: Int?
    var unit: AlertUnit?
    var metric: AlertMetric = .current
    init(kind: AlertKind, value: Double? = nil, upper: Double? = nil, zone: Int? = nil, unit: AlertUnit? = nil, metric: AlertMetric = .current) {
        self.kind = kind; self.value = value; self.upper = upper; self.zone = zone; self.unit = unit; self.metric = metric
    }
    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["kind", "value", "upper", "zone", "unit", "metric"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(AlertKind.self, forKey: .kind)
        value = try c.decodeIfPresent(Double.self, forKey: .value)
        upper = try c.decodeIfPresent(Double.self, forKey: .upper)
        zone = try c.decodeIfPresent(Int.self, forKey: .zone)
        unit = try c.decodeIfPresent(AlertUnit.self, forKey: .unit)
        metric = try c.decodeIfPresent(AlertMetric.self, forKey: .metric) ?? .current
    }
    static func example(_ kind: AlertKind) -> Self {
        if kind.isZone { return .init(kind: kind, zone: 2) }
        let value: Double = kind == .heartRateRange ? 140 : kind.units.contains(.watts) ? 200 : kind.units.contains(.countPerMinute) ? 80 : 3
        return .init(kind: kind, value: value, upper: kind.isRange ? value * 1.1 : nil, unit: kind.units.first)
    }
    func validate() throws {
        guard metric == .current || kind.supportsAverage else { throw AppError.message("Average is only supported for speed and power threshold/range alerts.") }
        if kind.isZone {
            guard let zone, (1...(kind == .heartRateZone ? 5 : 7)).contains(zone), value == nil, upper == nil, unit == nil else { throw AppError.message("Zone alerts need only a valid zone (heart rate 1–5, power 1–7).") }
        } else {
            guard zone == nil, let value, value.isFinite, value > 0, value <= 100000, let unit, kind.units.contains(unit) else { throw AppError.message("\(kind.title) needs a positive value and a compatible unit.") }
            if kind.isRange {
                guard let upper, upper.isFinite, upper >= value, upper <= 100000 else { throw AppError.message("Alert upper bound must be at least its lower bound and at most 100,000.") }
            } else if upper != nil { throw AppError.message("Only range alerts accept an upper bound.") }
        }
    }
    var summary: String {
        if let zone { return "\(kind.title) \(zone)" }
        return "\(kind.title): \(value?.formatted() ?? "—")\(upper.map { "–\($0.formatted())" } ?? "") \(unit?.title ?? "")\(metric == .average ? " average" : "")"
    }
}
extension WorkoutStepSpec {
    var targetSummary: String? { alert?.summary ?? heartRateZone.map { "Heart rate zone \($0)" } }
}
extension WorkoutSpec {
    var resolvedLocation: WorkoutLocation { location ?? (indoor ? .indoor : .outdoor) }
    var allSteps: [WorkoutStepSpec] { blocks.flatMap(\.steps) + [warmup, cooldown, goal].compactMap { $0 } }
    var kindSummary: String {
        switch kind {
        case .custom: return setPreview
        case .singleGoal: return goal?.label(unit: unit) ?? "Choose a goal"
        case .pacer: return "\((pacerDistance ?? 0).formatted()) \(unit.symbol) in \(WorkoutStepSpec.clock(pacerTime ?? 0))"
        case .swimBikeRun: return activities.map(\.summary).joined(separator: " → ")
        }
    }
    func validateKind() throws {
        func require(_ condition: Bool, _ message: String) throws { if !condition { throw AppError.message(message) } }
        switch kind {
        case .custom:
            try require(goal == nil && pacerDistance == nil && pacerTime == nil && activities.isEmpty, "Interval workouts cannot contain single-goal, pacer, or multisport fields.")
        case .singleGoal:
            try require(goal != nil && blocks.isEmpty && warmup == nil && cooldown == nil && pacerDistance == nil && pacerTime == nil && activities.isEmpty, "Single-goal workouts need goal and no interval, pacer, or multisport fields.")
            try require(goal?.alert == nil && goal?.heartRateZone == nil, "Apple single-goal workouts do not accept alerts. Use intervals for a goal with an alert.")
        case .pacer:
            try require(blocks.isEmpty && warmup == nil && cooldown == nil && goal == nil && activities.isEmpty, "Pacer workouts cannot contain intervals, a separate goal, or multisport activities.")
            try require(pacerDistance.map { $0.isFinite && $0 > 0 && $0 <= 100000 } == true && pacerTime.map { $0.isFinite && $0 > 0 && $0 <= 100000 } == true, "Pacer workouts need positive pacerDistance and pacerTime (seconds), at most 100,000 each.")
        case .swimBikeRun:
            try require(blocks.isEmpty && warmup == nil && cooldown == nil && goal == nil && pacerDistance == nil && pacerTime == nil, "Multisport workouts contain ordered activities, not interval goals.")
            try require((2...50).contains(activities.count) && activities.allSatisfy { [.swimming, .cycling, .running].contains($0.sport) }, "Multisport needs 2–50 swim, bike, or run activities. Apple also validates their order.")
        }
    }
}
