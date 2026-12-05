import Foundation

enum WorkoutPreviewStyle: String, CaseIterable, Identifiable {
    case effortBlocks, measuredBlocks, rhythmBars, effortRibbon, phaseBeads, workoutSignature
    var id: Self { self }
    static let preferenceKey = "workoutPreviewStyle"
    var title: String {
        switch self {
        case .effortBlocks: "Effort blocks"
        case .measuredBlocks: "Measured blocks"
        case .rhythmBars: "Rhythm bars"
        case .effortRibbon: "Effort ribbon"
        case .phaseBeads: "Phase beads"
        case .workoutSignature: "Workout signature"
        }
    }
    var detail: String {
        switch self {
        case .effortBlocks: "Rounded blocks follow step length and suggest the workout’s effort."
        case .measuredBlocks: "Step lengths set the widths; work and recovery have consistent heights."
        case .rhythmBars: "Even spacing emphasizes repetition and the shape of ladders."
        case .effortRibbon: "A continuous outline follows the workout’s changing effort."
        case .phaseBeads: "Soft, evenly spaced marks show work and recovery; open steps are hollow."
        case .workoutSignature: "The main set in miniature, with exercise bars grouped into rounds."
        }
    }
}

enum WorkoutPreviewPreferences {
    static var defaults: UserDefaults {
        ProcessInfo.processInfo.arguments.contains("--uitesting")
            ? UserDefaults(suiteName: "WatchWorkoutPro-UITests")! : .standard
    }
}

/// A visual prescription summary, not an estimate of measured effort or elapsed time.
struct WorkoutPreviewData {
    enum Basis: String { case time = "Time", distance = "Main-set distance", mixed = "Distance-led sequence", sequence = "Step sequence" }
    struct Segment {
        var weight: Double
        var effort: Double
        var recovery: Bool
        var open: Bool
        var group: Int
    }
    struct Mark {
        var x: Double
        var width: Double
        var height: Double
        var recovery: Bool
        var open: Bool
    }
    let segments: [Segment]
    let signature: [Segment]
    let basis: Basis

    init(workout: WorkoutSpec) {
        struct Step {
            var spec: WorkoutStepSpec
            var recovery = false
            var group = 0
        }
        var main: [Step] = []
        switch workout.kind {
        case .singleGoal:
            if let goal = workout.goal { main = [.init(spec: goal)] }
        case .pacer:
            main = [.init(spec: .init(name: "Pacer", goal: .time, value: workout.pacerTime ?? 1))]
        case .swimBikeRun:
            main = workout.activities.enumerated().map { index, leg in
                .init(spec: .init(name: leg.sport.title, goal: .open), group: index)
            }
        case .custom:
            var group = 0
            for block in workout.blocks {
                for _ in 0..<max(0, min(block.repeats, 100)) {
                    main += block.steps.map { .init(spec: $0, recovery: $0.role == .recovery, group: group) }
                    group += 1
                }
            }
        }
        let distanceSteps = main.filter { [.distance, .sendOff].contains($0.spec.goal) }
        let hasDistance = !distanceSteps.isEmpty
        let hasOpen = main.contains { $0.spec.goal == .open }
        let hasTime = main.contains { $0.spec.goal == .time }
        let resolvedBasis: Basis = hasOpen ? .sequence : hasDistance ? (hasTime ? .mixed : .distance) : main.allSatisfy { $0.spec.goal == .time } ? .time : .sequence
        basis = resolvedBasis
        var full = main
        if !hasDistance && workout.kind == .custom {
            if let warmup = workout.warmup { full.insert(.init(spec: warmup, recovery: true, group: -1), at: 0) }
            if let cooldown = workout.cooldown { full.append(.init(spec: cooldown, recovery: true, group: -2)) }
        }
        let maximumRep = main.filter { !$0.recovery }.map { Self.repLength($0.spec) }.max() ?? 1
        let shapeByLength = ["pyramid", "ladder"].contains { workout.name.localizedCaseInsensitiveContains($0) }
        func effort(_ item: Step) -> Double {
            if item.recovery { return item.spec.role == .recovery ? 0.18 : 0.26 }
            if let alert = item.spec.alert, alert.kind.isZone, let zone = alert.zone {
                let maximum = alert.kind == .powerZone ? 7.0 : 5.0
                return 0.2 + 0.7 * Double(zone) / maximum
            }
            if let zone = item.spec.heartRateZone { return 0.2 + 0.14 * Double(zone) }
            if shapeByLength { return 0.3 + 0.58 * Self.repLength(item.spec) / max(1, maximumRep) }
            let name = item.spec.name.lowercased()
            if ["above threshold", "hard,", "hard run", "strong", "threshold effort"].contains(where: name.contains) { return 0.9 }
            if ["comfortably hard", "brisk", "below threshold", "sustained", "quicker", "controlled run", "controlled 400", "controlled 800"].contains(where: name.contains) { return 0.73 }
            if name.contains("steady") { return 0.58 }
            if ["easy", "comfortable", "smooth", "conversational", "drill"].contains(where: name.contains) { return 0.4 }
            return 0.66
        }
        let meanDistance = distanceSteps.map { Self.positive($0.spec.value) }.reduce(0, +) / Double(max(1, distanceSteps.count))
        func segment(_ item: Step) -> Segment {
            let weight: Double
            if hasOpen || resolvedBasis == .sequence { weight = 1 }
            else if hasDistance { weight = [.distance, .sendOff].contains(item.spec.goal) ? Self.positive(item.spec.value) : meanDistance * 0.14 }
            else { weight = Self.positive(item.spec.value) }
            return .init(weight: weight, effort: min(0.95, max(0.1, effort(item))), recovery: item.recovery, open: item.spec.goal == .open, group: item.group)
        }
        segments = full.map(segment)
        let works = main.filter { !$0.recovery }
        let grouped = Dictionary(grouping: works, by: \.group)
        let cluster = grouped.count > 1 && grouped.values.contains { $0.count > 1 }
        let varySignature = ["pyramid", "ladder", "progression", "descending", "over-under"].contains { workout.name.localizedCaseInsensitiveContains($0) }
        signature = works.map {
            var value = segment($0)
            value.weight = 1
            value.effort = works.count == 1 ? 0.42 : cluster ? 0.58 : varySignature ? 0.27 + value.effort * 0.75 : 0.76
            return value
        }
    }

    private static func positive(_ value: Double) -> Double { value.isFinite && value > 0 ? value : 1 }
    private static func repLength(_ step: WorkoutStepSpec) -> Double {
        if step.goal != .open { return positive(step.value) }
        // Some rowing prescriptions deliberately use open goals with distance cues.
        let parts = step.name.split(whereSeparator: { !$0.isNumber && $0 != "." })
        return parts.first.flatMap { Double($0) }.map(positive) ?? 1
    }

    /// Aggregate dense sequences across their entire extent rather than dropping later steps.
    func displayedSegments(style: WorkoutPreviewStyle, maximum: Int = 160) -> [Segment] {
        let values = style == .workoutSignature ? signature : segments
        let limit = max(3, maximum)
        guard values.count > limit else { return values }
        let middle = Array(values.dropFirst().dropLast()), bins = limit - 2
        var result = [values[0]]
        for i in 0..<bins {
            let part = middle[(i * middle.count / bins)..<((i + 1) * middle.count / bins)]
            let weight = part.reduce(0) { $0 + $1.weight }
            result.append(.init(weight: weight, effort: part.reduce(0) { $0 + $1.weight * $1.effort } / weight,
                                recovery: part.allSatisfy(\.recovery), open: part.allSatisfy(\.open), group: part.first!.group))
        }
        result.append(values[values.count - 1])
        return result
    }

    func marks(style: WorkoutPreviewStyle, width: Double, compact: Bool) -> [Mark] {
        guard width.isFinite, width > 0 else { return [] }
        let values = displayedSegments(style: style, maximum: max(3, min(160, Int(width))))
        guard !values.isEmpty else { return [] }
        let even = [.rhythmBars, .phaseBeads, .workoutSignature].contains(style)
        let grouped = Dictionary(grouping: values, by: \.group)
        let clusters = style == .workoutSignature && grouped.count > 1 && grouped.values.contains { $0.count > 1 }
        let desiredGap = style == .effortRibbon ? 0 : compact ? 1.5 : 3.0
        let gaps = values.indices.map { i in
            i == 0 ? 0 : clusters && values[i].group != values[i - 1].group ? desiredGap * 2.6 : desiredGap
        }
        let gapTotal = gaps.reduce(0, +), gapScale = gapTotal > 0 ? min(1, width * 0.28 / gapTotal) : 1
        let available = width - gapTotal * gapScale
        let total = even ? Double(values.count) : values.reduce(0) { $0 + $1.weight }
        var x = 0.0
        return values.indices.map { i in
            let s = values[i]
            x += gaps[i] * gapScale
            let w = available * (even ? 1 : s.weight) / total
            let height: Double
            switch style {
            case .measuredBlocks: height = s.recovery ? 0.25 : 0.72
            case .phaseBeads: height = s.recovery ? 0.17 : 0.53
            default: height = s.effort
            }
            let mark = Mark(x: x, width: w, height: height, recovery: s.recovery, open: s.open)
            x += w
            return mark
        }
    }
}
