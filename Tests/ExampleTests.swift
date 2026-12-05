import XCTest
@testable import WatchWorkoutPro

final class ExampleTests: XCTestCase {
    func testBundledCatalogOffersValidWorkoutsAcrossNineSports() throws {
        let examples = WorkoutExamples.all
        XCTAssertGreaterThanOrEqual(examples.count, 36)
        XCTAssertEqual(examples.count, WorkoutCatalog.bundled.workouts.count)
        XCTAssertEqual(Set(examples.map(\.sport)), Set([Sport.swimming, .running, .cycling, .walking, .strength, .hiit, .core, .rowing, .mixedCardio]))
        for workout in examples {
            try workout.validate()
            XCTAssertFalse(workout.notes.isEmpty, workout.name)
            XCTAssertFalse(workout.favorite, workout.name)
            if workout.kind == .custom {
                XCTAssertNotNil(workout.warmup, workout.name)
                XCTAssertNotNil(workout.cooldown, workout.name)
            } else {
                XCTAssertEqual(workout.kind, .singleGoal, workout.name)
                XCTAssertNotNil(workout.goal, workout.name)
            }
        }
    }

    func testEveryOfferedTemplateCanConvertToAnAppleWorkout() {
        let availableSports = WorkoutCapabilities.availableSports
        for workout in WorkoutExamples.all where availableSports.contains(workout.sport) {
            XCTAssertNoThrow(try workout.applePlan(), workout.name)
        }
    }

    func testTemplateIdentifiersStayStableIndependentOfDisplayOrder() throws {
        let legacy = [
            "The lunch-break swim": "74D01BD9-8B94-4DAF-936A-EEECBF4FF0C0",
            "A relaxed 800": "C9F82026-1014-4000-8000-000000000002",
            "Take your time: technique": "C9F82026-1014-4000-8000-000000000003",
            "The easy half hour": "C9F82026-1014-4000-8000-000000000004",
            "Three-minute repeats": "C9F82026-1014-4000-8000-000000000005",
            "A little change of gear": "C9F82026-1014-4000-8000-000000000006",
            "A simple strength circuit": "C9F82026-1014-4000-8000-000000000007",
            "Twenty-minute interval mix": "C9F82026-1014-4000-8000-000000000008",
            "A short core circuit": "C9F82026-1014-4000-8000-000000000009",
            "Find your rowing rhythm": "C9F82026-1014-4000-8000-000000000010"
        ]
        for (name, identifier) in legacy {
            XCTAssertEqual(try workout(named: name).id.uuidString, identifier, name)
        }
        let additions = [
            "Couch to 5K: First Intervals", "Norwegian 4×4", "Yasso 800s", "Track Pyramid",
            "Fartlek Ladder", "Classic 400s", "Cruise Intervals", "Progression Run",
            "Tabata-style 20/10", "Classic 30/30", "40/20 Circuit", "Ascending Interval Ladder",
            "HIIT Pyramid", "EMOM 12", "Sweet Spot Intervals", "Over-Unders", "Threshold 2×20",
            "VO₂ Max 5×3", "Swim Pyramid", "Descending 100s", "Swim Send-Off Set",
            "Rowing Pyramid", "Rowing 500s", "Cindy", "Helen", "The everyday half-hour walk"
        ]
        for (offset, name) in additions.enumerated() {
            let identifier = String(format: "C9F82026-1014-4000-8000-%012d", 20001 + offset)
            XCTAssertEqual(try workout(named: name).id.uuidString, identifier, name)
        }
    }

    func testAllWorkoutSetAndStepIdentifiersAreGloballyUnique() {
        let examples = WorkoutExamples.all
        let blockIDs = examples.flatMap { $0.blocks.map(\.id) }
        let stepIDs = examples.flatMap { workout in
            workout.blocks.flatMap(\.steps).map(\.id) + [workout.warmup, workout.cooldown].compactMap { $0?.id }
        }
        let ids = examples.map(\.id) + blockIDs + stepIDs
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testLegacySwimDistancesArePreservedAndAllSwimsUseWholePoolLengths() throws {
        for (name, distance, unit) in [
            ("The lunch-break swim", 1500.0, DistanceUnit.yards),
            ("A relaxed 800", 800.0, .meters),
            ("Take your time: technique", 1200.0, .yards)
        ] {
            let swim = try workout(named: name)
            XCTAssertEqual(swim.distance, distance, name)
            XCTAssertEqual(swim.unit, unit, name)
        }
        for swim in WorkoutExamples.all where swim.sport == .swimming {
            XCTAssertEqual(swim.poolLength, 25, swim.name)
            for step in swim.blocks.flatMap(\.steps) + [swim.warmup, swim.cooldown].compactMap({ $0 }) where step.goal == .distance || step.goal == .sendOff {
                XCTAssertEqual(step.value.truncatingRemainder(dividingBy: swim.poolLength), 0, swim.name)
            }
        }
    }

    func testLegacyStrengthUsesManualOpenStepsAndTimedRest() throws {
        let strength = try workout(named: "A simple strength circuit")
        XCTAssertEqual(strength.blocks.count, 1)
        let circuit = try XCTUnwrap(strength.blocks.first)
        XCTAssertEqual(circuit.repeats, 3)
        let work = circuit.steps.filter { $0.role == .work }
        XCTAssertEqual(work.count, 3)
        XCTAssertTrue(work.allSatisfy { $0.goal == .open && $0.value == 0 && $0.name.contains("reps") })
        let rest = circuit.steps.filter { $0.role == .recovery }
        XCTAssertEqual(rest.count, 3)
        XCTAssertTrue(rest.allSatisfy { $0.goal == .time && $0.value == 60 })
        XCTAssertTrue(strength.notes.contains("manually"))
        XCTAssertEqual(strength.distance, 0)
    }

    func testLegacyTimedExamplesKeepTheirExactDurations() throws {
        let expected = [
            "The easy half hour": 1800.0,
            "Three-minute repeats": 2820.0,
            "A little change of gear": 2400.0,
            "Twenty-minute interval mix": 1200.0,
            "A short core circuit": 450.0,
            "Find your rowing rhythm": 1500.0
        ]
        for (name, duration) in expected {
            let example = try workout(named: name)
            XCTAssertTrue(allSteps(in: example).allSatisfy { $0.goal == .time }, name)
            XCTAssertEqual(allSteps(in: example).reduce(0) { $0 + $1.value }, duration, name)
            XCTAssertEqual(example.distance, 0, name)
        }
    }

    func testCouchTo5KAndNorwegianIntervalsKeepWorkAndRecoveryPrescriptions() throws {
        try assertMain("Couch to 5K: First Intervals", workGoal: .time, work: Array(repeating: 60, count: 8), recovery: Array(repeating: 90, count: 7))
        let firstRun = try workout(named: "Couch to 5K: First Intervals")
        XCTAssertEqual(firstRun.warmup?.value, 300)
        XCTAssertEqual(firstRun.cooldown?.value, 300)
        XCTAssertEqual(allSteps(in: firstRun).reduce(0) { $0 + $1.value }, 1710)
        try assertMain("Norwegian 4×4", workGoal: .time, work: Array(repeating: 240, count: 4), recovery: Array(repeating: 180, count: 3))
    }

    func testYassoHasTen800sAndManualEqualTimeRecoveries() throws {
        let yasso = try workout(named: "Yasso 800s")
        XCTAssertEqual(yasso.unit, .meters)
        try assertMain(yasso.name, workGoal: .distance, work: Array(repeating: 800, count: 10), recoveryGoal: .open, recovery: Array(repeating: 0, count: 9))
        XCTAssertTrue(yasso.notes.localizedCaseInsensitiveContains("manual"))
        XCTAssertTrue(yasso.notes.localizedCaseInsensitiveContains("time"))
    }

    func testRunningLaddersAndRepeatsKeepTheirMainSets() throws {
        try assertMain("Track Pyramid", workGoal: .distance, work: [200, 400, 800, 400, 200], recoveryGoal: .distance, recovery: Array(repeating: 200, count: 4))
        try assertMain("Fartlek Ladder", workGoal: .time, work: [60, 120, 180, 240, 180, 120, 60], recovery: Array(repeating: 60, count: 6))
        try assertMain("Classic 400s", workGoal: .distance, work: Array(repeating: 400, count: 8), recoveryGoal: .distance, recovery: Array(repeating: 200, count: 7))
        try assertMain("Cruise Intervals", workGoal: .time, work: Array(repeating: 300, count: 4), recovery: Array(repeating: 60, count: 3))
        try assertMain("Progression Run", workGoal: .time, work: [600, 600, 600], recovery: [])
        XCTAssertEqual(mainSteps(in: try workout(named: "Progression Run")).map(\.name), ["Easy run", "Steady run", "Comfortably hard run"])
    }

    func testHIITTimersDistinguishFullRoundsFromBetweenEffortRecoveries() throws {
        // These two formats include the final rest in their stated round duration.
        try assertMain("Tabata-style 20/10", workGoal: .time, work: Array(repeating: 20, count: 8), recovery: Array(repeating: 10, count: 8), endsWithRecovery: true)
        try assertMain("40/20 Circuit", workGoal: .time, work: Array(repeating: 40, count: 12), recovery: Array(repeating: 20, count: 12), endsWithRecovery: true)
        try assertMain("Classic 30/30", workGoal: .time, work: Array(repeating: 30, count: 10), recovery: Array(repeating: 30, count: 9))
        try assertMain("Ascending Interval Ladder", workGoal: .time, work: [20, 30, 40, 50, 60], recovery: Array(repeating: 30, count: 4))
        try assertMain("HIIT Pyramid", workGoal: .time, work: [20, 40, 60, 40, 20], recovery: Array(repeating: 30, count: 4))
    }

    func testEMOMUsesTwelveWholeMinuteWindows() throws {
        let emom = try workout(named: "EMOM 12")
        try assertMain(emom.name, workGoal: .time, work: Array(repeating: 60, count: 12), recovery: [])
        XCTAssertEqual(emom.blocks.count, 1)
        XCTAssertEqual(emom.blocks.first?.repeats, 4)
        XCTAssertEqual(emom.blocks.first?.steps.count, 3)
        XCTAssertTrue(mainSteps(in: emom).allSatisfy { $0.name.contains("then rest remainder") })
        XCTAssertTrue(emom.notes.contains("Repetitions and completion are not detected"))
    }

    func testCyclingPrescriptionsKeepIntervalsAndRecoveryBetweenSets() throws {
        try assertMain("Sweet Spot Intervals", workGoal: .time, work: Array(repeating: 600, count: 3), recovery: Array(repeating: 300, count: 2))
        try assertMain("Threshold 2×20", workGoal: .time, work: [1200, 1200], recovery: [300])
        try assertMain("VO₂ Max 5×3", workGoal: .time, work: Array(repeating: 180, count: 5), recovery: Array(repeating: 180, count: 4))
        try assertMain("Over-Unders", workGoal: .time, work: Array(repeating: [120.0, 60.0], count: 9).flatMap { $0 }, recovery: [300, 300])
        let overUnders = try workout(named: "Over-Unders")
        XCTAssertEqual(overUnders.blocks.count, 3)
        XCTAssertEqual(overUnders.blocks.map { block in block.steps.filter { $0.role == .work }.reduce(0) { $0 + $1.value } }, [540, 540, 540])
    }

    func testNewSwimSetsKeepDistancesEffortProgressionAndSendOffTiming() throws {
        try assertMain("Swim Pyramid", workGoal: .distance, work: [50, 100, 150, 200, 150, 100, 50], recovery: Array(repeating: 20, count: 6))
        try assertMain("Descending 100s", workGoal: .distance, work: Array(repeating: 100, count: 8), recovery: [20, 20, 20, 60, 20, 20, 20])
        let descending = try workout(named: "Descending 100s")
        XCTAssertEqual(mainSteps(in: descending).filter { $0.role == .work }.map(\.name), Array(repeating: ["Easy 100", "Steady 100", "Brisk 100", "Strong, controlled 100"], count: 2).flatMap { $0 })
        try assertMain("Swim Send-Off Set", workGoal: .sendOff, work: Array(repeating: 100, count: 8), recovery: [])
        let sendOff = try workout(named: "Swim Send-Off Set")
        XCTAssertTrue(mainSteps(in: sendOff).allSatisfy { $0.seconds == 120 })
        for name in ["Swim Pyramid", "Descending 100s", "Swim Send-Off Set"] {
            let swim = try workout(named: name)
            XCTAssertEqual(swim.distance, 1100, name)
            XCTAssertEqual(swim.unit, .meters, name)
        }
    }

    func testRowingDistanceInstructionsUseManualStepsAndTimedRecovery() throws {
        try assertMain("Rowing Pyramid", workGoal: .open, work: Array(repeating: 0, count: 7), recovery: Array(repeating: 60, count: 6))
        try assertMain("Rowing 500s", workGoal: .open, work: Array(repeating: 0, count: 6), recovery: Array(repeating: 120, count: 5))
        for (name, distances) in [
            ("Rowing Pyramid", [250, 500, 750, 1000, 750, 500, 250]),
            ("Rowing 500s", Array(repeating: 500, count: 6))
        ] {
            let row = try workout(named: name)
            XCTAssertEqual(mainSteps(in: row).filter { $0.role == .work }.map(\.name), distances.map { "Row · \($0) m · advance manually" }, name)
            XCTAssertEqual(row.distance, 0, name)
            XCTAssertEqual(row.unit, .meters, name)
            XCTAssertEqual(row.warmup?.goal, .time, name)
            XCTAssertEqual(row.cooldown?.goal, .time, name)
            XCTAssertTrue(row.notes.localizedCaseInsensitiveContains("manual"), name)
        }
    }

    func testCindyUsesOneAMRAPTimerAndHelenUsesManualSteps() throws {
        let cindy = try workout(named: "Cindy")
        XCTAssertEqual(cindy.sport, .strength)
        try assertMain(cindy.name, workGoal: .time, work: [1200], recovery: [])
        XCTAssertEqual(mainSteps(in: cindy).first?.name, "AMRAP · 5 pull-ups / 10 push-ups / 15 squats")
        XCTAssertTrue(cindy.notes.contains("Count rounds and repetitions yourself"))

        let helen = try workout(named: "Helen")
        XCTAssertEqual(helen.sport, .mixedCardio)
        XCTAssertEqual(helen.blocks.count, 1)
        XCTAssertEqual(helen.blocks.first?.repeats, 3)
        try assertMain(helen.name, workGoal: .open, work: Array(repeating: 0, count: 9), recovery: [])
        XCTAssertEqual(helen.blocks.first?.steps.map(\.name), ["Run · 400 m · advance manually", "Kettlebell swings · 21 reps", "Pull-ups · 12 reps"])
        XCTAssertEqual(helen.distance, 0)
        XCTAssertTrue(helen.notes.contains("advance each step manually"))
    }

    func testEverydayWalkHasThirtyMinutesOfTimedSteps() throws {
        let walk = try workout(named: "The everyday half-hour walk")
        XCTAssertEqual(walk.sport, .walking)
        XCTAssertTrue(allSteps(in: walk).allSatisfy { $0.goal == .time })
        XCTAssertEqual(allSteps(in: walk).map(\.value), [300, 1200, 300])
    }

    private func workout(named name: String, file: StaticString = #filePath, line: UInt = #line) throws -> WorkoutSpec {
        try XCTUnwrap(WorkoutExamples.all.first { $0.name == name }, "Missing template: \(name)", file: file, line: line)
    }

    private func mainSteps(in workout: WorkoutSpec) -> [WorkoutStepSpec] {
        workout.blocks.flatMap { block in Array(repeating: block.steps, count: block.repeats).flatMap { $0 } }
    }

    private func allSteps(in workout: WorkoutSpec) -> [WorkoutStepSpec] {
        [workout.warmup].compactMap { $0 } + mainSteps(in: workout) + [workout.cooldown].compactMap { $0 }
    }

    private func assertMain(_ name: String, workGoal: GoalKind, work: [Double], recoveryGoal: GoalKind = .time, recovery: [Double], endsWithRecovery: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        let steps = mainSteps(in: try workout(named: name, file: file, line: line))
        let workSteps = steps.filter { $0.role == .work }
        let recoverySteps = steps.filter { $0.role == .recovery }
        XCTAssertEqual(workSteps.map(\.value), work, name, file: file, line: line)
        XCTAssertTrue(workSteps.allSatisfy { $0.goal == workGoal }, name, file: file, line: line)
        XCTAssertEqual(recoverySteps.map(\.value), recovery, name, file: file, line: line)
        XCTAssertTrue(recoverySteps.allSatisfy { $0.goal == recoveryGoal }, name, file: file, line: line)
        XCTAssertEqual(steps.first?.role, .work, name, file: file, line: line)
        XCTAssertEqual(steps.last?.role, endsWithRecovery ? .recovery : .work, name, file: file, line: line)
    }
}
