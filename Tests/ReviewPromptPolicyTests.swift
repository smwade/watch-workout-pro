import XCTest
@testable import WatchWorkoutPro

final class ReviewPromptPolicyTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    private func eligible(_ history: ReviewPromptPolicy.History, count: Int = 2, schedule: [ScheduleEntry] = [], version: String = "1.2", days: Double = 2) -> Bool {
        ReviewPromptPolicy.eligible(history: history, workoutsCreated: count, schedule: schedule, version: version, now: start.addingTimeInterval(days * day), calendar: calendar)
    }
    func testSecondWorkoutRequiresReturningAfterTheFirstDay() {
        let history = ReviewPromptPolicy.History(firstUse: start)
        XCTAssertFalse(eligible(history, days: 0.5))
        XCTAssertFalse(eligible(history, count: 1))
        XCTAssertTrue(eligible(history))
    }
    func testSchedulingMustBeCompletedOrConfirmedOnAnEarlierDay() {
        let history = ReviewPromptPolicy.History(firstUse: start)
        var entry = ScheduleEntry(workout: WorkoutSpec.new(for: .running), date: start.addingTimeInterval(day))
        XCTAssertFalse(eligible(history, count: 1, schedule: [entry]))
        entry.published = true
        XCTAssertTrue(eligible(history, count: 1, schedule: [entry]))
        entry.date = start.addingTimeInterval(3 * day)
        XCTAssertFalse(eligible(history, count: 1, schedule: [entry]))
        entry.complete = true
        XCTAssertTrue(eligible(history, count: 1, schedule: [entry]))
    }
    func testCooldownVersionCapAndManualReviewSuppressRepeats() {
        var history = ReviewPromptPolicy.History(firstUse: start)
        history.requests = [start.addingTimeInterval(day)]
        history.lastVersion = "1.1"
        XCTAssertFalse(eligible(history, days: 50))
        XCTAssertTrue(eligible(history, days: 100))
        history.lastVersion = "1.2"
        XCTAssertFalse(eligible(history, days: 100))
        history.lastVersion = "1.1"
        history.requests = [1, 100, 200].map { start.addingTimeInterval(Double($0) * day) }
        XCTAssertFalse(eligible(history, days: 300))
        history.requests = []
        history.openedReviewPage = true
        XCTAssertFalse(eligible(history))
    }
    func testHistoryPersistsAndFirstUseDoesNotMoveOnRelaunch() throws {
        let name = "ReviewPromptTests-\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        ReviewPromptPolicy.recordFirstUse(defaults: defaults, now: start)
        ReviewPromptPolicy.recordFirstUse(defaults: defaults, now: start.addingTimeInterval(day))
        XCTAssertEqual(ReviewPromptPolicy.history(defaults: defaults, now: .now).firstUse, start)
        ReviewPromptPolicy.recordRequest(defaults: defaults, version: "1.2", now: start.addingTimeInterval(2 * day))
        XCTAssertEqual(ReviewPromptPolicy.history(defaults: defaults, now: .now).lastVersion, "1.2")
        ReviewPromptPolicy.recordReviewPageOpened(defaults: defaults)
        XCTAssertTrue(ReviewPromptPolicy.history(defaults: defaults, now: .now).openedReviewPage)
    }
}
