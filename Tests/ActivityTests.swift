import XCTest
import HealthKit
import WorkoutKit
@testable import WatchWorkoutPro

final class ActivityTests: XCTestCase {
    func testCreationDefaultsAndOverrides() throws {
        let run = WorkoutSpec.new()
        XCTAssertEqual(run.sport, .running)
        XCTAssertEqual(run.unit, .miles)
        XCTAssertFalse(run.indoor)
        XCTAssertEqual(WorkoutSpec.new(for: .cycling).unit, .miles)
        XCTAssertEqual(WorkoutSpec.new(for: .walking).unit, .miles)
        XCTAssertEqual(WorkoutSpec.new(for: .swimming).unit, .yards)
        var defaults = WorkoutDefaults()
        defaults.units[Sport.running.rawValue] = .kilometers
        defaults.units[Sport.swimming.rawValue] = .meters
        defaults.poolLength = 50
        XCTAssertEqual(WorkoutSpec.new(defaults: defaults).unit, .kilometers)
        let swim = WorkoutSpec.new(for: .swimming, defaults: defaults)
        XCTAssertEqual(swim.unit, .meters)
        XCTAssertEqual(swim.poolLength, 50)
        XCTAssertEqual(swim.distance, 200)
        try swim.validate()
    }

    func testUnitChangesPreserveDistanceAndLeaveTimeAlone() {
        var workout = WorkoutSpec.new()
        workout.warmup = .init(goal: .distance, value: 1)
        workout.cooldown = .init(goal: .distance, value: 0.5)
        workout.blocks = [.init(repeats: 3, steps: [.init(goal: .distance, value: 2), .init(goal: .time, value: 60)])]
        workout.changeDistanceUnit(to: .meters)
        XCTAssertEqual(workout.warmup!.value, 1609.344, accuracy: 0.001)
        XCTAssertEqual(workout.cooldown!.value, 804.672, accuracy: 0.001)
        XCTAssertEqual(workout.blocks[0].steps[0].value, 3218.688, accuracy: 0.001)
        XCTAssertEqual(workout.blocks[0].steps[1].value, 60)
        workout.changeDistanceUnit(to: .miles)
        XCTAssertEqual(workout.distance, 7.5, accuracy: 0.00001)
        var swim = WorkoutSpec.examples[0]
        swim.changeDistanceUnit(to: .meters)
        XCTAssertEqual(swim.blocks[1].steps[0].value, 91.44, accuracy: 0.001)
        XCTAssertEqual(swim.blocks[1].steps[0].seconds, 105)
    }

    @MainActor func testDefaultsPersistAndOldLibrariesStillLoad() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "library.json")
        try Data("{\"workouts\":[],\"schedule\":[],\"removals\":[]}".utf8).write(to: file)
        let store = LibraryStore(file: file)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.newWorkout().unit, .miles)
        let existing = WorkoutSpec.examples[0]
        try store.save(existing)
        var defaults = store.workoutDefaults
        defaults.units[Sport.running.rawValue] = .kilometers
        try store.saveDefaults(defaults)
        let restored = LibraryStore(file: file)
        XCTAssertEqual(restored.newWorkout().unit, .kilometers)
        XCTAssertEqual(restored.state.workouts[0], existing)
    }

    func testStrengthAndIntervalActivityMappingsAreSpecific() {
        XCTAssertEqual(Sport.strength.healthKitActivity, .traditionalStrengthTraining)
        XCTAssertEqual(Sport.functionalStrength.healthKitActivity, .functionalStrengthTraining)
        XCTAssertEqual(Sport.hiit.healthKitActivity, .highIntensityIntervalTraining)
        XCTAssertEqual(Sport.core.healthKitActivity, .coreTraining)
        XCTAssertEqual(Sport.rowing.healthKitActivity, .rowing)
        XCTAssertEqual(Set(Sport.allCases.map { $0.healthKitActivity.rawValue }).count, Sport.allCases.count)
    }

    func testOriginalSportRawValuesAreStable() {
        XCTAssertEqual([Sport.swimming.rawValue, Sport.running.rawValue, Sport.cycling.rawValue], ["swimming", "running", "cycling"])
        XCTAssertEqual(Set(Sport.allCases.map(\.rawValue)).count, Sport.allCases.count)
    }

    func testAllActivitiesRoundTripAndStartWithValidDefaults() throws {
        for sport in Sport.allCases {
            let workout = WorkoutSpec.new(for: sport)
            try workout.validate()
            XCTAssertEqual(workout.sport, sport)
            XCTAssertEqual(workout.indoor, sport.defaultIndoor)
            XCTAssertEqual(workout, try JSONDecoder().decode(WorkoutSpec.self, from: JSONEncoder().encode(workout)))
            XCTAssertEqual(workout.blocks[0].steps[0].goal, sport.defaultGoal)
        }
    }

    func testImportedActivityUsesAppropriateLocationDefault() throws {
        for sport in Sport.allCases {
            let json = """
            {"id":"B7846613-8762-434D-BED4-CC81B5FE487F","name":"Workout","sport":"\(sport.rawValue)","blocks":[{"steps":[{"goal":"time","value":60}]}]}
            """
            let workout = try JSONDecoder().decode(WorkoutSpec.self, from: Data(json.utf8))
            XCTAssertEqual(workout.indoor, sport.defaultIndoor)
            try workout.validate()
        }
    }

    func testStationaryActivitiesRejectDistanceAndNonSwimsRejectSendOff() {
        for sport in Sport.allCases {
            var workout = WorkoutSpec.new(for: sport)
            workout.blocks[0].steps[0].goal = .distance
            if !sport.supportsDistance { XCTAssertThrowsError(try workout.validate(), sport.rawValue) }
            workout.blocks[0].steps[0].goal = .sendOff
            workout.blocks[0].steps[0].value = 100
            if sport != .swimming { XCTAssertThrowsError(try workout.validate(), sport.rawValue) }
        }
    }

    func testNamedOpenStrengthStepsPreserveRepInstructions() throws {
        var workout = WorkoutSpec.new(for: .strength)
        workout.blocks = [.init(repeats: 3, steps: [
            .init(name: "Squat · 8 reps", goal: .open),
            .init(name: "Rest", role: .recovery, goal: .time, value: 60)
        ])]
        try workout.validate()
        XCTAssertEqual(workout.distance, 0)
        let decoded = try JSONDecoder().decode(WorkoutSpec.self, from: JSONEncoder().encode(workout))
        XCTAssertEqual(decoded.blocks[0].steps[0].name, "Squat · 8 reps")
    }

    func testRuntimeActivityAndGoalCapabilitiesMatchWorkoutKit() throws {
        XCTAssertEqual(WorkoutCapabilities.availableSports, Sport.allCases.filter { CustomWorkout.supportsActivity($0.healthKitActivity) })
        for sport in Sport.allCases {
            let goals = WorkoutCapabilities.goals(for: sport, indoor: sport.defaultIndoor)
            print("WORKOUT_CAPABILITY \(sport.rawValue): supported=\(WorkoutCapabilities.availableSports.contains(sport)); goals=\(goals.map(\.rawValue)); heartRate=\(WorkoutCapabilities.supportsHeartRate(for: sport, indoor: sport.defaultIndoor))")
            if !sport.supportsDistance { XCTAssertFalse(goals.contains(.distance)) }
            if sport != .swimming { XCTAssertFalse(goals.contains(.sendOff)) }
            for kind in [GoalKind.time, .open] where goals.contains(kind) {
                var workout = WorkoutSpec.new(for: sport)
                workout.blocks[0].steps[0].goal = kind
                let plan = try workout.applePlan()
                XCTAssertEqual(plan.id, workout.id)
            }
        }
    }

    func testOutdoorSwimDoesNotOfferPoolSendOff() {
        XCTAssertFalse(WorkoutCapabilities.goals(for: .swimming, indoor: false).contains(.sendOff))
    }
}
