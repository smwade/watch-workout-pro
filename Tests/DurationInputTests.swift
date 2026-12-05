import XCTest
@testable import WatchWorkoutPro

final class DurationInputTests: XCTestCase {
    func testUnboundedKeyboardInputCannotOverflow() {
        XCTAssertLessThanOrEqual(DurationInput.replacingMinutes(Int.max, in: 105, limit: 100000), 100000)
        XCTAssertEqual(DurationInput.replacingMinutes(Int.min, in: 105, limit: 100000), 45)
        XCTAssertEqual(DurationInput.replacingSeconds(Int.max, in: .greatestFiniteMagnitude, limit: 86400), 86400)
        XCTAssertEqual(DurationInput.bounded(.infinity, limit: 86400), 0)
    }
    func testMinuteAndSecondEditingKeepsTheOtherComponent() {
        XCTAssertEqual(DurationInput.replacingMinutes(2, in: 105, limit: 86400), 165)
        XCTAssertEqual(DurationInput.replacingSeconds(30, in: 105, limit: 86400), 90)
    }
}
