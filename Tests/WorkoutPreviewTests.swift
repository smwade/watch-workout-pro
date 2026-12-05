import XCTest
@testable import WatchWorkoutPro

final class WorkoutPreviewTests: XCTestCase {
    private func example(_ name: String) throws -> WorkoutSpec {
        try XCTUnwrap(WorkoutExamples.all.first { $0.name == name })
    }
    func testEffortBlocksUseDurationWidthsAndProgressionHeights() throws {
        let steady = WorkoutPreviewData(workout: try example("The easy half hour"))
        let marks = steady.marks(style: .effortBlocks, width: 320, compact: false)
        XCTAssertEqual(marks.count, 3)
        XCTAssertEqual(marks[1].width / marks[0].width, 4, accuracy: 0.0001)
        let progression = WorkoutPreviewData(workout: try example("Progression Run"))
        let effort = progression.marks(style: .effortBlocks, width: 320, compact: false)
        XCTAssertLessThan(effort[1].height, effort[2].height)
        XCTAssertLessThan(effort[2].height, effort[3].height)
        let measured = progression.marks(style: .measuredBlocks, width: 320, compact: false)
        XCTAssertEqual(measured[1].height, measured[3].height)
    }
    func testAllCatalogWorkoutsRenderAllStylesAtListAndDetailSizes() {
        for workout in WorkoutExamples.all {
            let data = WorkoutPreviewData(workout: workout)
            for style in WorkoutPreviewStyle.allCases {
                for width in [48.0, 116, 320, 700] {
                    let marks = data.marks(style: style, width: width, compact: width <= 116)
                    XCTAssertFalse(marks.isEmpty, "\(workout.name): \(style)")
                    for mark in marks {
                        XCTAssertTrue(mark.x.isFinite && mark.width.isFinite && mark.height.isFinite)
                        XCTAssertGreaterThan(mark.width, 0)
                        XCTAssertGreaterThan(mark.height, 0)
                        XCTAssertGreaterThanOrEqual(mark.x, 0)
                        XCTAssertLessThanOrEqual(mark.x + mark.width, width + 0.0001)
                    }
                    XCTAssertEqual(marks.last!.x + marks.last!.width, width, accuracy: 0.0001)
                }
            }
        }
    }
    func testLongSequencesIncludeFinalRepetitionsAndCooldown() {
        var workout = WorkoutSpec.new(for: .running)
        workout.warmup = .init(goal: .time, value: 300)
        workout.blocks = [.init(repeats: 100, steps: [.init(goal: .time, value: 30), .init(role: .recovery, goal: .time, value: 10)])]
        workout.cooldown = .init(goal: .time, value: 600)
        let data = WorkoutPreviewData(workout: workout)
        XCTAssertEqual(data.segments.count, 202)
        let condensed = data.displayedSegments(style: .effortBlocks, maximum: 30)
        XCTAssertEqual(condensed.count, 30)
        XCTAssertEqual(condensed.first!.weight, 300)
        XCTAssertEqual(condensed.last!.weight, 600)
        XCTAssertEqual(condensed.reduce(0) { $0 + $1.weight }, 4900, accuracy: 0.001)
        XCTAssertEqual(data.signature.count, 100)
    }
    func testStrengthSignatureGroupsExercisesByRound() throws {
        let data = WorkoutPreviewData(workout: try example("A simple strength circuit"))
        XCTAssertEqual(data.signature.count, 9)
        XCTAssertEqual(Set(data.signature.map(\.group)).count, 3)
        let marks = data.marks(style: .workoutSignature, width: 320, compact: false)
        let within = marks[1].x - marks[0].x - marks[0].width
        let between = marks[3].x - marks[2].x - marks[2].width
        XCTAssertGreaterThan(between, within * 2)
        XCTAssertEqual(data.basis, .sequence)
    }
    func testDistancePreviewDoesNotTreatTimedWarmupAsMetres() throws {
        let data = WorkoutPreviewData(workout: try example("Track Pyramid"))
        XCTAssertEqual(data.basis, .distance)
        XCTAssertEqual(data.segments.count, 9)
        XCTAssertEqual(data.segments.reduce(0) { $0 + $1.weight }, 2800)
    }
    func testOtherWorkoutKindsAndEmptyDraftsHaveSafeGeometry() {
        var workout = WorkoutSpec.new(for: .running)
        workout.kind = .pacer
        workout.pacerTime = 1200
        XCTAssertEqual(WorkoutPreviewData(workout: workout).segments.count, 1)
        workout.kind = .swimBikeRun
        workout.activities = [.init(sport: .swimming), .init(sport: .cycling), .init(sport: .running)]
        XCTAssertEqual(WorkoutPreviewData(workout: workout).segments.count, 3)
        workout.kind = .custom
        workout.blocks = []
        XCTAssertTrue(WorkoutPreviewData(workout: workout).marks(style: .effortBlocks, width: 116, compact: true).isEmpty)
    }
}
