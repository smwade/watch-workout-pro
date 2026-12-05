import XCTest
@testable import WatchWorkoutPro

final class AIHandoffTests: XCTestCase {
    private func reply(_ workouts: [WorkoutSpec] = [WorkoutSpec.examples[0]]) throws -> String {
        String(decoding: try JSONEncoder().encode(WorkoutBundle(workouts: workouts)), as: UTF8.self)
    }

    func testPromptIncludesPreferencesAndExecutableSchema() throws {
        let prompt = AIHandoff.prompt(request: "Six 100s with fixed rest", sport: .swimming, unit: .yards, poolLength: 25)
        for requirement in ["Six 100s with fixed rest", "Sport: swimming", "Distance unit: yards", "Pool length: 25", "schemaVersion", "heartRateZone", "sendOff", "UUID", "whole multiple", "not executable targets", "dates are chosen in the app"] {
            XCTAssertTrue(prompt.contains(requirement), "Missing \(requirement)")
        }
        // The literal example is itself a valid, complete import, not pseudo-JSON.
        let example = try XCTUnwrap(prompt.components(separatedBy: "\n").first { $0.hasPrefix("{\"schemaVersion\"") })
        let bundle = try AIHandoff.review(example)
        XCTAssertEqual(bundle.workouts.count, 1)
        XCTAssertEqual(bundle.workouts[0].blocks[0].steps[0].value, 300)
    }

    func testReviewPreservesEntireWorkoutIncludingIDsAndNotes() throws {
        var workout = WorkoutSpec.examples[0]
        workout.notes = "Drill: alternate catch-up and fingertip drag."
        workout.blocks[0].steps[0].heartRateZone = 2
        let reviewed = try AIHandoff.review(" \n\(try reply([workout]))\n ")
        XCTAssertEqual(reviewed.workouts, [workout])
    }

    func testReviewAcceptsOneMarkdownBlockWithExplanatoryWrapper() throws {
        let workout = WorkoutSpec.examples[0]
        let json = try reply([workout])
        XCTAssertEqual(try AIHandoff.review("Here is your workout:\n```json\n\(json)\n```\nEnjoy your swim.").workouts, [workout])
        XCTAssertEqual(try AIHandoff.review("```\n\(json)\n```").workouts, [workout])
    }

    func testRejectsAmbiguousBlocksAndTruncatedFences() throws {
        let json = try reply()
        for text in ["```json\n\(json)\n```\n```json\n\(json)\n```", "```json\n\(json)"] {
            XCTAssertThrowsError(try AIHandoff.review(text)) { error in
                XCTAssertTrue(error.localizedDescription.contains("code blocks"))
            }
        }
    }

    func testMalformedReplyExplainsTheHandoff() {
        for text in ["", "Here is a nice swim: 8 x 100", "{\"schemaVersion\":1,", "```python\nprint('hello')\n```"] {
            XCTAssertThrowsError(try AIHandoff.review(text)) { error in
                XCTAssertTrue(error.localizedDescription.contains("Invalid JSON") || error.localizedDescription.contains("This reply isn’t a workout file yet."))
            }
        }
    }

    func testUnknownFieldsAtEveryLevelAreRejectedWithoutDataLoss() throws {
        let workout = WorkoutSpec.examples[0]
        let data = try JSONEncoder().encode(WorkoutBundle(workouts: [workout]))
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for level in 0...3 {
            var envelope = original
            var workouts = try XCTUnwrap(envelope["workouts"] as? [[String: Any]])
            var blocks = try XCTUnwrap(workouts[0]["blocks"] as? [[String: Any]])
            var steps = try XCTUnwrap(blocks[0]["steps"] as? [[String: Any]])
            switch level {
            case 0: envelope["unsupportedTarget"] = "test"
            case 1: workouts[0]["unsupportedTarget"] = "test"
            case 2: blocks[0]["unsupportedTarget"] = "test"
            default: steps[0]["unsupportedTarget"] = "test"
            }
            blocks[0]["steps"] = steps
            workouts[0]["blocks"] = blocks
            envelope["workouts"] = workouts
            let json = String(decoding: try JSONSerialization.data(withJSONObject: envelope), as: UTF8.self)
            XCTAssertThrowsError(try AIHandoff.review(json)) { error in
                XCTAssertTrue(error.localizedDescription.contains("unsupportedTarget"))
            }
        }
    }

    func testInvalidWorkoutRetainsActionableValidationDetail() throws {
        var workout = WorkoutSpec.examples[0]
        workout.poolLength = 33
        XCTAssertThrowsError(try AIHandoff.review(reply([workout]))) { error in
            XCTAssertTrue(error.localizedDescription.contains(workout.name))
            XCTAssertTrue(error.localizedDescription.contains("whole lengths"))
        }
    }

    func testRejectsDuplicateIDsEmptyOversizedAndUnsupportedVersion() throws {
        let workout = WorkoutSpec.examples[0]
        XCTAssertThrowsError(try AIHandoff.review(reply([workout, workout])))
        XCTAssertThrowsError(try AIHandoff.review(reply([])))
        let many = (0..<101).map { _ in WorkoutSpec.examples[0] }
        XCTAssertThrowsError(try AIHandoff.review(reply(many)))
        XCTAssertThrowsError(try AIHandoff.review(String(repeating: " ", count: 1_000_001)))
        let json = try reply()
        XCTAssertThrowsError(try AIHandoff.review(json.replacingOccurrences(of: "\"schemaVersion\":2", with: "\"schemaVersion\":99")))
    }
}

final class OnDeviceWorkoutAITests: XCTestCase {
    func testInferenceUsesSourceBeforeSavedDefaults() {
        var defaults = WorkoutDefaults()
        defaults.units["running"] = .miles
        defaults.units["swimming"] = .meters
        defaults.poolLength = 50
        let rules = OnDeviceWorkoutAI.inferenceInstructions(defaults: defaults)
        XCTAssertTrue(rules.contains("Explicit details in the source or request take priority"))
        XCTAssertTrue(rules.contains("running=miles"))
        XCTAssertTrue(rules.contains("swimming=meters"))
        XCTAssertTrue(rules.contains("default pool length 50"))
        XCTAssertTrue(rules.contains("record meaningful assumptions in notes"))
    }

    func testInferredSettingsSurviveDraftReview() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Requires guided generation") }
        var generated = draft()
        generated.unit = "meters"; generated.poolLength = 50
        let result = try generated.workout()
        XCTAssertEqual(result.sport, .swimming)
        XCTAssertEqual(result.unit, .meters)
        XCTAssertEqual(result.poolLength, 50)
        XCTAssertEqual(result.indoor, true)
    }

    func testRequestBoundsAndWhitespace() throws {
        XCTAssertEqual(try OnDeviceWorkoutAI.validateRequest("  Easy 20-minute run\n"), "Easy 20-minute run")
        XCTAssertThrowsError(try OnDeviceWorkoutAI.validateRequest(" \n"))
        XCTAssertThrowsError(try OnDeviceWorkoutAI.validateRequest(String(repeating: "a", count: 1001)))
    }

    @available(iOS 26.0, *)
    private func draft() -> GeneratedWorkout {
        GeneratedWorkout(name: "Easy swim", sport: "swimming", unit: "yards", indoor: true, poolLength: 25,
                         warmup: nil, blocks: [GeneratedWorkoutBlock(repeats: 4, steps: [GeneratedWorkoutStep(name: "Easy", role: "work", goal: "distance", value: 100, seconds: 0)])], cooldown: nil, notes: "Comfortable effort.")
    }

    func testGeneratedDraftPreservesSettingsAndCreatesUniqueStepIDs() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Guided generation requires iOS 26.") }
        var context = WorkoutSpec.new(for: .swimming)
        context.unit = .meters; context.poolLength = 50; context.favorite = true
        var generated = draft()
        generated.blocks[0].steps.append(generated.blocks[0].steps[0])
        let result = try generated.workout(context: context)
        XCTAssertEqual(result.id, context.id)
        XCTAssertEqual(result.unit, .meters)
        XCTAssertEqual(result.poolLength, 50)
        XCTAssertTrue(result.favorite)
        XCTAssertEqual(result.distance, 800)
        XCTAssertEqual(Set(result.blocks[0].steps.map(\.id)).count, 2)
    }

    func testInvalidGeneratedPrescriptionsAreRejectedInsteadOfChanged() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Guided generation requires iOS 26.") }
        var generated = draft()
        generated.blocks[0].steps[0].value = 110
        XCTAssertThrowsError(try generated.workout()) // Not whole pool lengths.
        generated = draft(); generated.sport = "strength"
        XCTAssertThrowsError(try generated.workout()) // Distance is not a strength goal.
        generated = draft(); generated.blocks[0].steps[0].goal = "time"; generated.blocks[0].steps[0].value = 0
        XCTAssertThrowsError(try generated.workout())
    }

    @MainActor func testUnavailableGenerationDoesNotMutateLibrary() async throws {
        guard OnDeviceWorkoutAI.unavailableMessage != nil else { throw XCTSkip("Model is available on this device.") }
        let before = LibraryStore.shared.state.workouts
        do {
            _ = try await OnDeviceWorkoutAI.generate(request: "An easy run")
            XCTFail("Unavailable models must not generate.")
        } catch {
            XCTAssertEqual(error.localizedDescription, OnDeviceWorkoutAI.unavailableMessage)
        }
        XCTAssertEqual(LibraryStore.shared.state.workouts, before)
    }
    @MainActor func testAvailableModelGeneratesValidatedDraftWithoutSaving() async throws {
        if let reason = OnDeviceWorkoutAI.unavailableMessage { throw XCTSkip(reason) }
        let before = LibraryStore.shared.state.workouts
        let result = try await OnDeviceWorkoutAI.generate(request: "An easy 10-minute outdoor run. One timed step for 600 seconds, no warmup or cooldown.")
        XCTAssertEqual(result.sport, .running)
        try result.validate()
        _ = try result.applePlan()
        XCTAssertFalse(result.blocks.isEmpty)
        XCTAssertEqual(LibraryStore.shared.state.workouts, before)
    }

}
