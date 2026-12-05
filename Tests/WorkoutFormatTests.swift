import XCTest
import WorkoutKit
@testable import WatchWorkoutPro

final class WorkoutFormatTests: XCTestCase {
    func testLegacyImportStillDecodesAsCustom() throws {
        let json = """
        {"schemaVersion":1,"workouts":[{"id":"B7AA7E96-61F0-47A4-9EAE-84E986A1B873","name":"Legacy","sport":"running","blocks":[{"steps":[{"goal":"time","value":300,"heartRateZone":2}]}]}]}
        """
        let workout = try XCTUnwrap(AIHandoff.review(json).workouts.first)
        XCTAssertEqual(workout.kind, .custom)
        let plan = try workout.applePlan()
        guard case .custom(let custom) = plan.workout else { return XCTFail("Wrong Apple type") }
        XCTAssertEqual((custom.blocks[0].steps[0].step.alert as? HeartRateZoneAlert)?.zone, 2)
    }
    func testAllAppleWorkoutTypesAndPortableRoundTrip() throws {
        var single = WorkoutSpec.new(for: .running)
        single.kind = .singleGoal; single.blocks = []; single.goal = .init(goal: .energy, value: 200)
        guard case .goal(let appleSingle) = try single.applePlan().workout else { return XCTFail("Wrong single-goal type") }
        XCTAssertEqual(appleSingle.goal, .energy(200, .kilocalories))
        var pacer = WorkoutSpec.new(for: .running)
        pacer.kind = .pacer; pacer.blocks = []; pacer.unit = .kilometers; pacer.pacerDistance = 5; pacer.pacerTime = 1500
        guard case .pacer(let applePacer) = try pacer.applePlan().workout else { return XCTFail("Wrong pacer type") }
        XCTAssertEqual(applePacer.distance.value, 5)
        XCTAssertEqual(applePacer.time.value, 1500)
        var multi = WorkoutSpec.new(for: .swimming)
        multi.kind = .swimBikeRun; multi.blocks = []; multi.activities = [.init(), .init(sport: .cycling), .init(sport: .running)]
        guard case .swimBikeRun(let appleMulti) = try multi.applePlan().workout else { return XCTFail("Wrong multisport type") }
        XCTAssertEqual(appleMulti.activities, multi.activities.map(\.apple))
        let workouts = [single, pacer, multi]
        let json = String(decoding: try JSONEncoder().encode(WorkoutBundle(workouts: workouts)), as: UTF8.self)
        XCTAssertEqual(try AIHandoff.review(json).workouts, workouts)
    }
    func testEveryAlertConvertsAndPaceRangeReversesBounds() throws {
        for kind in AlertKind.allCases {
            let alert = AlertSpec.example(kind)
            try alert.validate()
            _ = try alert.appleAlert()
            XCTAssertEqual(try JSONDecoder().decode(AlertSpec.self, from: JSONEncoder().encode(alert)), alert)
        }
        let spec = AlertSpec(kind: .speedRange, value: 300, upper: 360, unit: .secondsPerKilometer, metric: .average)
        let alert = try XCTUnwrap(spec.appleAlert() as? SpeedRangeAlert)
        XCTAssertEqual(alert.target.lowerBound.value, 1000 / 360, accuracy: 0.00001)
        XCTAssertEqual(alert.target.upperBound.value, 1000 / 300, accuracy: 0.00001)
        XCTAssertEqual(alert.metric, .average)
        let power = try XCTUnwrap(AlertSpec(kind: .powerThreshold, value: 250, unit: .watts, metric: .average).appleAlert() as? PowerThresholdAlert)
        XCTAssertEqual(power.metric, .average)
    }
    func testInvalidCombinationsFailWithoutDroppingPrescription() throws {
        for spec in [AlertSpec(kind: .heartRateRange, value: 155, upper: 140, unit: .countPerMinute),
                     AlertSpec(kind: .powerZone, zone: 8),
                     AlertSpec(kind: .cadenceThreshold, value: 90, unit: .watts),
                     AlertSpec(kind: .heartRateZone, zone: 2, metric: .average),
                     AlertSpec(kind: .speedThreshold, value: 0, unit: .secondsPerMile)] {
            XCTAssertThrowsError(try spec.appleAlert())
        }
        var workout = WorkoutSpec.new(for: .running)
        workout.blocks[0].steps[0].heartRateZone = 2
        workout.blocks[0].steps[0].alert = .example(.powerZone)
        XCTAssertThrowsError(try workout.validate())
        workout.kind = .pacer; workout.pacerDistance = 5; workout.pacerTime = 1500
        XCTAssertThrowsError(try workout.validate()) // Interval data cannot be silently discarded.
        workout.kind = .singleGoal; workout.blocks = []; workout.pacerDistance = nil; workout.pacerTime = nil
        workout.goal = .init(goal: .time, value: 300, heartRateZone: 2)
        XCTAssertThrowsError(try workout.validate())
    }
    func testDiagnosticsIdentifyMissingFieldAndWrongType() throws {
        let prefix = "{\"schemaVersion\":2,\"workouts\":[{\"id\":\"B7AA7E96-61F0-47A4-9EAE-84E986A1B873\",\"sport\":\"running\","
        XCTAssertThrowsError(try AIHandoff.review(prefix + "\"blocks\":[] }]}")) { error in
            XCTAssertTrue(error.localizedDescription.contains("$.workouts[0].name"))
        }
        XCTAssertThrowsError(try AIHandoff.review(prefix + "\"name\":\"Run\",\"blocks\":[{\"steps\":[{\"goal\":\"time\",\"value\":\"five\"}]}]}]}")) { error in
            XCTAssertTrue(error.localizedDescription.contains("$.workouts[0].blocks[0].steps[0].value"))
        }
    }
    @MainActor func testFailedBatchLeavesLibraryUnchanged() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = LibraryStore(file: file)
        var valid = WorkoutSpec.new(for: .running); valid.name = "Valid"
        var invalid = valid; invalid.id = UUID(); invalid.kind = .pacer
        let json = String(decoding: try JSONEncoder().encode(WorkoutBundle(workouts: [valid, invalid])), as: UTF8.self)
        XCTAssertThrowsError(try store.importJSON(json))
        XCTAssertTrue(store.state.workouts.isEmpty)
    }
}
