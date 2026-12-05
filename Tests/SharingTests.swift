import XCTest
import CoreImage
@testable import WatchWorkoutPro

final class SharingTests: XCTestCase {
    func testQRCodeDecodesToUniversalLinkAndSurvivesPNGExport() throws {
        for host in [WorkoutSharing.host, WorkoutSharing.previousHost, WorkoutSharing.legacyHost] {
            let url = URL(string: "https://\(host)/w/\(String(repeating: "a", count: 43))")!
            let image = try WorkoutQRCode.image(for: url)
            let png = try XCTUnwrap(image.pngData())
            let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: CIContext(), options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
            let decoded = detector.features(in: try XCTUnwrap(CIImage(data: png))) as? [CIQRCodeFeature]
            XCTAssertEqual(decoded?.first?.messageString, url.absoluteString)
        }
    }
    func testQRCodeRejectsLinksWithoutBrowserFallback() {
        for url in ["watchworkoutpro://share/", "https://evil.example/w/"] {
            XCTAssertThrowsError(try WorkoutQRCode.image(for: URL(string: url + String(repeating: "a", count: 43))!))
        }
    }
    func testBothUniversalAndBrowserFallbackLinksResolveSameToken() throws {
        let token = String(repeating: "a", count: 43)
        XCTAssertEqual(WorkoutSharing.baseURL.host, "wwp.pulshealth.com")
        XCTAssertEqual(try WorkoutSharing.token(from: URL(string: "https://workouts.pulshealth.com/w/\(token)")!), token)
        XCTAssertEqual(try WorkoutSharing.token(from: URL(string: "https://workouts.ordinaryrocket.com/w/\(token)")!), token)
        XCTAssertEqual(try WorkoutSharing.token(from: URL(string: "workouttowatch://share/\(token)")!), token)
        XCTAssertEqual(try WorkoutSharing.token(from: URL(string: "watchworkoutpro://share/\(token)")!), token)
    }
    func testUntrustedMalformedAndCredentialBearingLinksAreRejected() {
        let token = String(repeating: "a", count: 43)
        for link in [
            "https://workouts.pulshealth.com.evil.example/w/\(token)",
            "https://workouts.pulshealth.com/w/\(token)?server=evil.example",
            "https://evil.example/w/\(token)", "http://workouts.ordinaryrocket.com/w/\(token)",
            "https://workouts.ordinaryrocket.com/w/short", "workouttowatch://sync/\(token)",
            "https://user@workouts.ordinaryrocket.com/w/\(token)",
            "https://workouts.ordinaryrocket.com:443/w/\(token)",
            "https://workouts.ordinaryrocket.com/w/\(token)?server=evil.example",
            "https://workouts.ordinaryrocket.com/w/\(token)/workout.json"
        ] { XCTAssertThrowsError(try WorkoutSharing.token(from: URL(string: link)!)) }
    }
    @MainActor func testSavingSharedSnapshotIsIdempotentAndDoesNotReplaceOriginalOrSchedule() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let store = LibraryStore(file: file)
        let original = WorkoutSpec.examples[0]
        try store.save(original)
        var shared = original; shared.id = UUID(); shared.favorite = false
        try store.save(shared); try store.save(shared)
        XCTAssertEqual(store.state.workouts.count, 2)
        XCTAssertEqual(store.state.workouts.first { $0.id == original.id }, original)
        XCTAssertTrue(store.state.schedule.isEmpty)
        XCTAssertEqual(LibraryStore(file: file).state.workouts.count, 2)
    }
}
