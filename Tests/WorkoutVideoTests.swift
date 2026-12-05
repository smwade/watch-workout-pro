import XCTest
import UniformTypeIdentifiers
import Speech
@testable import WatchWorkoutPro

final class WorkoutVideoTests: XCTestCase {
    func testVideoLimitsRejectInvalidMetadataWithoutTruncating() throws {
        try WorkoutVideoReader.validate(size: 1000, duration: 180)
        for duration in [0, -1, 180.1, .infinity, .nan] {
            XCTAssertThrowsError(try WorkoutVideoReader.validate(size: 1000, duration: duration))
        }
        for size in [0, WorkoutVideoReader.maximumBytes + 1] {
            XCTAssertThrowsError(try WorkoutVideoReader.validate(size: size, duration: 10))
        }
    }

    func testEvidenceChannelsAreLabeledAndEmptyChannelsOmitted() {
        XCTAssertEqual(WorkoutVideoReader.combine(spoken: " ", visual: ""), "")
        XCTAssertEqual(WorkoutVideoReader.combine(spoken: "Run 20 minutes", visual: "[1s] Rest 90 seconds"),
                       "Spoken instructions:\nRun 20 minutes\n\nOn-screen text:\n[1s] Rest 90 seconds")
    }

    func testSilentVideoExtractsActualFramesAndDeduplicatesOverlay() async throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("Video extraction requires iOS 26.") }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "workout-overlay", withExtension: "mp4"))
        let result = try await WorkoutVideoReader.read(url)
        XCTAssertTrue(result.instructions.contains("400"), result.instructions)
        XCTAssertTrue(result.instructions.contains("90"), result.instructions)
        XCTAssertEqual(result.instructions.components(separatedBy: "400").count - 1, 1)
        XCTAssertTrue(result.warnings.contains(where: { $0.contains("no audio track") }))
    }

    func testVideoSpeechWhenOnDeviceAssetsAreInstalled() async throws {
        guard #available(iOS 26.0, *), SpeechTranscriber.isAvailable,
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier.replacingOccurrences(of: "_", with: "-") == "en-US" }) else {
            throw XCTSkip("Live speech check needs an available on-device transcriber with installed en-US assets.")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "workout-speech", withExtension: "mp4"))
        let result = try await WorkoutVideoReader.read(url, locale: Locale(identifier: "en-US"))
        XCTAssertTrue(result.instructions.contains("Spoken instructions:"), result.warnings.joined(separator: "\n"))
        XCTAssertTrue(result.instructions.lowercased().contains("minutes"), result.instructions)
        XCTAssertTrue(result.instructions.contains("On-screen text:"), result.instructions)
    }

}
