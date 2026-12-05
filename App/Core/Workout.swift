import Foundation

enum Sport: String, Codable, CaseIterable, Identifiable, Sendable {
    case swimming, running, cycling
    case strength, functionalStrength, hiit, core, mixedCardio, walking, hiking, rowing
    case elliptical, stairClimbing, jumpRope, yoga, pilates, boxing, kickboxing, dance, flexibility, cooldown, other
    var id: Self { self }
    var title: String {
        switch self {
        case .swimming: "Pool swim"
        case .running: "Run"
        case .cycling: "Ride"
        case .strength: "Strength"
        case .functionalStrength: "Functional strength"
        case .hiit: "HIIT"
        case .core: "Core"
        case .mixedCardio: "Mixed cardio"
        case .walking: "Walk"
        case .hiking: "Hike"
        case .rowing: "Row"
        case .elliptical: "Elliptical"
        case .stairClimbing: "Stair climber"
        case .jumpRope: "Jump rope"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .boxing: "Boxing"
        case .kickboxing: "Kickboxing"
        case .dance: "Cardio dance"
        case .flexibility: "Flexibility"
        case .cooldown: "Cooldown"
        case .other: "Other"
        }
    }
    var icon: String {
        switch self {
        case .swimming: "figure.pool.swim"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .strength: "figure.strengthtraining.traditional"
        case .functionalStrength: "figure.strengthtraining.functional"
        case .hiit: "figure.highintensity.intervaltraining"
        case .core: "figure.core.training"
        case .mixedCardio: "figure.mixed.cardio"
        case .walking: "figure.walk"
        case .hiking: "figure.hiking"
        case .rowing: "figure.rower"
        case .elliptical: "figure.elliptical"
        case .stairClimbing: "figure.stair.stepper"
        case .jumpRope: "figure.jumprope"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .boxing: "figure.boxing"
        case .kickboxing: "figure.kickboxing"
        case .dance: "figure.dance"
        case .flexibility: "figure.flexibility"
        case .cooldown: "figure.cooldown"
        case .other: "figure.mind.and.body"
        }
    }
    var defaultIndoor: Bool { ![.running, .cycling, .walking, .hiking].contains(self) }
    var defaultGoal: GoalKind { self == .swimming ? .distance : .time }
    var defaultWorkoutName: String { "New \(title.lowercased())" }
    var isStrength: Bool { [.strength, .functionalStrength, .core].contains(self) }
    // Portable validation is conservative; WorkoutKit checks the device's precise capabilities.
    var supportsDistance: Bool { [.swimming, .running, .cycling, .walking, .hiking, .rowing].contains(self) }
    var sampleRequest: String {
        if self == .swimming { return "A 1,500-yard pool swim with warmup, repeats, rest, and cooldown." }
        if isStrength { return "A 20-minute \(title.lowercased()) circuit with named exercises, timed work, and rest. Use open steps for rep instructions." }
        return "A 20-minute \(title.lowercased()) workout with warmup, timed intervals, recovery, and cooldown."
    }
}
enum DistanceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case meters, yards, kilometers, miles
    var id: Self { self }
    var symbol: String { switch self { case .meters: "m"; case .yards: "yd"; case .kilometers: "km"; case .miles: "mi" } }
    var foundation: UnitLength { switch self { case .meters: .meters; case .yards: .yards; case .kilometers: .kilometers; case .miles: .miles } }
}
struct WorkoutDefaults: Codable, Equatable, Sendable {
    var units: [String: DistanceUnit] = [:]
    var poolLength: Double = 25

    func unit(for sport: Sport) -> DistanceUnit {
        if let unit = units[sport.rawValue], sport != .swimming || [.yards, .meters].contains(unit) { return unit }
        return sport == .swimming ? .yards : sport == .rowing ? .meters : .miles
    }
}

enum GoalKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case distance, time, open, sendOff, energy
    var id: Self { self }
    var title: String { switch self { case .distance: "Distance"; case .time: "Time"; case .open: "Open"; case .sendOff: "Swim send-off"; case .energy: "Energy (kcal)" } }
}
enum StepRole: String, Codable, CaseIterable, Identifiable, Sendable {
    case work, recovery
    var id: Self { self }
}
struct WorkoutStepSpec: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = "Work"
    var role: StepRole = .work
    var goal: GoalKind = .distance
    var value: Double = 100
    var seconds: Double = 105
    var heartRateZone: Int? = nil
    var alert: AlertSpec? = nil
    var summary: String {
        switch goal {
        case .distance: return value.formatted(.number.precision(.fractionLength(0...2)))
        case .time: return Self.clock(value)
        case .open: return "Open"
        case .energy: return "\(value.formatted()) kcal"
        case .sendOff: return "\(value.formatted(.number.precision(.fractionLength(0...2)))) on \(Self.clock(seconds))"
        }
    }
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000 else { return "—" }
        let number = Int(seconds.rounded())
        return String(format: "%d:%02d", number / 60, number % 60)
    }
    func label(unit: DistanceUnit) -> String {
        switch goal {
        case .distance: "\(summary) \(unit.symbol)"
        case .sendOff: "\(value.formatted()) \(unit.symbol) on \(Self.clock(seconds))"
        default: summary
        }
    }
    init(id: UUID = UUID(), name: String = "Work", role: StepRole = .work, goal: GoalKind = .distance, value: Double = 100, seconds: Double = 105, heartRateZone: Int? = nil) {
        self.id = id; self.name = name; self.role = role; self.goal = goal; self.value = value; self.seconds = seconds; self.heartRateZone = heartRateZone
    }
    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["id", "name", "role", "goal", "value", "seconds", "heartRateZone", "alert"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Work"
        role = try c.decodeIfPresent(StepRole.self, forKey: .role) ?? .work
        goal = try c.decode(GoalKind.self, forKey: .goal)
        value = try c.decodeIfPresent(Double.self, forKey: .value) ?? 0
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0
        heartRateZone = try c.decodeIfPresent(Int.self, forKey: .heartRateZone)
        alert = try c.decodeIfPresent(AlertSpec.self, forKey: .alert)
    }
}
struct WorkoutBlock: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var repeats = 1
    var steps: [WorkoutStepSpec] = [WorkoutStepSpec()]
    init(id: UUID = UUID(), repeats: Int = 1, steps: [WorkoutStepSpec] = [WorkoutStepSpec()]) {
        self.id = id; self.repeats = repeats; self.steps = steps
    }
    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["id", "repeats", "steps"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        repeats = try c.decodeIfPresent(Int.self, forKey: .repeats) ?? 1
        steps = try c.decode([WorkoutStepSpec].self, forKey: .steps)
    }
}
struct WorkoutSpec: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = "New swim"
    var sport: Sport = .swimming
    var unit: DistanceUnit = .yards
    var indoor = true
    var poolLength: Double = 25
    var favorite = false
    var kind: WorkoutKind = .custom
    var location: WorkoutLocation?
    var swimmingLocation: SwimmingLocation = .pool
    var goal: WorkoutStepSpec?
    var pacerDistance: Double?
    var pacerTime: Double?
    var activities: [MultisportLeg] = []
    var warmup: WorkoutStepSpec?
    var blocks = [WorkoutBlock()]
    var cooldown: WorkoutStepSpec?
    var notes = ""
    var distance: Double {
        if kind == .pacer { return pacerDistance ?? 0 }
        if kind == .singleGoal { return goal.map { [.distance, .sendOff].contains($0.goal) ? $0.value : 0 } ?? 0 }
        let count: (WorkoutStepSpec) -> Double = { [.distance, .sendOff].contains($0.goal) ? $0.value : 0 }
        return (warmup.map(count) ?? 0) + blocks.reduce(0) { $0 + Double($1.repeats) * $1.steps.reduce(0) { $0 + count($1) } } + (cooldown.map(count) ?? 0)
    }
    var summary: String {
        if kind != .custom { return "\(kind.title) · \(kindSummary)" }
        let total = distance > 0 ? "\(distance.formatted(.number.precision(.fractionLength(0...2)))) \(unit.symbol)" : "Time-based"
        return "\(sport.title) · \(total)"
    }
    init() {}
    static func new(for sport: Sport = .running, defaults: WorkoutDefaults = .init()) -> WorkoutSpec {
        var workout = WorkoutSpec()
        workout.name = sport.defaultWorkoutName
        workout.sport = sport
        workout.indoor = sport.defaultIndoor
        workout.unit = defaults.unit(for: sport)
        workout.poolLength = defaults.poolLength
        workout.blocks = [.init(steps: [.init(goal: sport.defaultGoal, value: sport == .swimming ? defaults.poolLength * 4 : 60)])]
        return workout
    }
    mutating func changeDistanceUnit(to newUnit: DistanceUnit) {
        guard unit != newUnit else { return }
        let oldUnit = unit.foundation
        func convert(_ step: WorkoutStepSpec) -> WorkoutStepSpec {
            var copy = step
            if [.distance, .sendOff].contains(step.goal) {
                copy.value = Measurement(value: step.value, unit: oldUnit).converted(to: newUnit.foundation).value
            }
            return copy
        }
        goal = goal.map(convert)
        if let distance = pacerDistance { pacerDistance = Measurement(value: distance, unit: oldUnit).converted(to: newUnit.foundation).value }
        warmup = warmup.map(convert)
        cooldown = cooldown.map(convert)
        for index in blocks.indices { blocks[index].steps = blocks[index].steps.map(convert) }
        unit = newUnit
    }

    init(from decoder: Decoder) throws {
        try rejectUnknownFields(decoder, allowed: ["id", "name", "sport", "unit", "indoor", "poolLength", "favorite", "warmup", "blocks", "cooldown", "notes", "kind", "location", "swimmingLocation", "goal", "pacerDistance", "pacerTime", "activities"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        sport = try c.decode(Sport.self, forKey: .sport)
        unit = try c.decodeIfPresent(DistanceUnit.self, forKey: .unit) ?? (sport == .swimming ? .yards : .meters)
        indoor = try c.decodeIfPresent(Bool.self, forKey: .indoor) ?? sport.defaultIndoor
        poolLength = try c.decodeIfPresent(Double.self, forKey: .poolLength) ?? 25
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        warmup = try c.decodeIfPresent(WorkoutStepSpec.self, forKey: .warmup)
        blocks = try c.decodeIfPresent([WorkoutBlock].self, forKey: .blocks) ?? []
        cooldown = try c.decodeIfPresent(WorkoutStepSpec.self, forKey: .cooldown)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        kind = try c.decodeIfPresent(WorkoutKind.self, forKey: .kind) ?? .custom
        location = try c.decodeIfPresent(WorkoutLocation.self, forKey: .location)
        swimmingLocation = try c.decodeIfPresent(SwimmingLocation.self, forKey: .swimmingLocation) ?? .pool
        goal = try c.decodeIfPresent(WorkoutStepSpec.self, forKey: .goal)
        pacerDistance = try c.decodeIfPresent(Double.self, forKey: .pacerDistance)
        pacerTime = try c.decodeIfPresent(Double.self, forKey: .pacerTime)
        activities = try c.decodeIfPresent([MultisportLeg].self, forKey: .activities) ?? []
    }
    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 100 else { throw AppError.message("Give the workout a name of 1–100 characters.") }
        try validateKind()
        guard notes.count <= 4000, (kind != .custom || !blocks.isEmpty), blocks.count <= 50 else { throw AppError.message("Use 1–50 sets and notes under 4,000 characters.") }
        guard sport != .swimming || kind != .custom || (resolvedLocation == .indoor && swimmingLocation == .pool && [.meters, .yards].contains(unit) && poolLength.isFinite && poolLength > 0 && poolLength <= 100) else { throw AppError.message("Pool swims need yards or meters and a pool length between 1 and 100.") }
        if sport == .swimming && kind == .singleGoal && swimmingLocation == .pool {
            guard [.meters, .yards].contains(unit), poolLength.isFinite, poolLength > 0, poolLength <= 100 else { throw AppError.message("Pool swims need meters or yards and a positive pool length up to 100.") }
        }
        let all = blocks.flatMap(\.steps) + [warmup, cooldown, goal].compactMap { $0 }
        guard Set(blocks.map(\.id)).count == blocks.count, Set(all.map(\.id)).count == all.count else { throw AppError.message("Set and step IDs must be unique inside a workout.") }
        var expanded = 0
        for block in blocks {
            guard (1...100).contains(block.repeats), !block.steps.isEmpty, block.steps.count <= 50 else { throw AppError.message("Each set needs 1–50 steps and 1–100 repeats.") }
            expanded += block.repeats * block.steps.count
        }
        guard expanded <= 1000 else { throw AppError.message("Use at most 1,000 expanded steps per workout.") }
        for step in all {
            guard step.name.count <= 100 else { throw AppError.message("Step names must be at most 100 characters.") }
            guard step.goal == .open || (step.value.isFinite && step.value > 0 && step.value <= 100000) else { throw AppError.message("Time, distance and energy goals must be positive and no more than 100,000.") }
            try step.alert?.validate()
            guard step.alert == nil || step.heartRateZone == nil else { throw AppError.message("Use alert or legacy heartRateZone, not both.") }
            if let zone = step.heartRateZone, !(1...5).contains(zone) { throw AppError.message("Heart rate zones must be 1–5.") }
            if step.goal == .distance && kind == .custom && !sport.supportsDistance {
                throw AppError.message("\(sport.title) intervals use time or open goals. Put rep instructions in the step name.")
            }
            if step.goal == .sendOff {
                guard sport == .swimming, resolvedLocation == .indoor, swimmingLocation == .pool, step.seconds.isFinite, step.seconds > 0, step.seconds <= 86400 else { throw AppError.message("Send-offs need a pool swim and a positive interval of at most 24 hours.") }
            }
            if sport == .swimming && swimmingLocation == .pool && [.distance, .sendOff].contains(step.goal) {
                let lengths = step.value / poolLength
                guard abs(lengths - lengths.rounded()) < 0.00001 else { throw AppError.message("Swim distances must be whole lengths of your \(poolLength.formatted()) \(unit.symbol) pool.") }
            }
        }
    }
    func duplicate() -> WorkoutSpec {
        var copy = self; copy.id = UUID(); copy.name += " copy"
        return copy
    }
    static var examples: [WorkoutSpec] {
        // Legacy two-example import keeps its original order and independent copy identity.
        let templateIDs = ["74D01BD9-8B94-4DAF-936A-EEECBF4FF0C0", "C9F82026-1014-4000-8000-000000000005"]
        return templateIDs.compactMap { id in
            guard var copy = WorkoutCatalog.bundled.workouts.first(where: { $0.id.uuidString == id }) else { return nil }
            copy.id = UUID()
            copy.favorite = id == templateIDs.first
            return copy
        }
    }
}
enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

private struct JSONFieldKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
func rejectUnknownFields(_ decoder: Decoder, allowed: [String]) throws {
    let container = try decoder.container(keyedBy: JSONFieldKey.self)
    let unknown = container.allKeys.map(\.stringValue).filter { !allowed.contains($0) }.sorted()
    guard unknown.isEmpty else { throw AppError.message("Unsupported fields at \(ImportDiagnostics.path(decoder.codingPath)): \(unknown.joined(separator: ", ")). Remove them or use supported workout fields.") }
}
