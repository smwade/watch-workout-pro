import XCTest
@testable import WatchWorkoutPro

final class ScheduleCalendarTests: XCTestCase {
    private func calendar(firstWeekday: Int = 1, zone: String = "America/Los_Angeles") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testLeapFebruaryContainsAllDaysAndWholeWeeks() {
        let calendar = calendar()
        let grid = ScheduleCalendar.days(in: date(2024, 2, 17, calendar: calendar), calendar: calendar)
        XCTAssertEqual(grid.count % 7, 0)
        XCTAssertEqual(grid.compactMap { $0 }.count, 29)
        XCTAssertEqual(calendar.component(.day, from: grid.compactMap { $0 }.last!), 29)
        XCTAssertEqual(grid.prefix(4).filter { $0 == nil }.count, 4)
    }

    func testFirstWeekdayChangesGridAlignment() {
        let sunday = calendar(firstWeekday: 1)
        let monday = calendar(firstWeekday: 2)
        let first = date(2026, 3, 1, calendar: sunday)
        let sundayGrid = ScheduleCalendar.days(in: first, calendar: sunday)
        let mondayGrid = ScheduleCalendar.days(in: first, calendar: monday)
        XCTAssertNotNil(sundayGrid[0])
        XCTAssertTrue(mondayGrid.prefix(6).allSatisfy { $0 == nil })
        XCTAssertNotNil(mondayGrid[6])
    }

    func testGridStaysWithinMonthAcrossYearBoundary() {
        let calendar = calendar()
        let december = date(2026, 12, 31, calendar: calendar)
        let start = ScheduleCalendar.monthStart(containing: december, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: start), 1)
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: start)!
        let grid = ScheduleCalendar.days(in: nextMonth, calendar: calendar).compactMap { $0 }
        XCTAssertEqual(grid.count, 31)
        XCTAssertTrue(grid.allSatisfy { calendar.component(.year, from: $0) == 2027 && calendar.component(.month, from: $0) == 1 })
    }

    func testEntryGroupingUsesLocalDayAndRetainsMultipleWorkouts() {
        let calendar = calendar()
        let morning = date(2026, 10, 14, hour: 7, calendar: calendar)
        let evening = date(2026, 10, 14, hour: 23, calendar: calendar)
        let nextMorning = date(2026, 10, 15, hour: 1, calendar: calendar)
        let first = ScheduleEntry(workout: WorkoutSpec(), date: morning)
        let second = ScheduleEntry(workout: WorkoutSpec(), date: evening)
        let next = ScheduleEntry(workout: WorkoutSpec(), date: nextMorning)
        XCTAssertEqual(ScheduleCalendar.entries([next, second, first], on: morning, calendar: calendar).map(\.id), [first.id, second.id])
        XCTAssertEqual(ScheduleCalendar.entries([next, second, first], on: nextMorning, calendar: calendar).map(\.id), [next.id])
    }

    func testDSTMonthPreservesLocalCalendarDays() {
        let calendar = calendar()
        let grid = ScheduleCalendar.days(in: date(2026, 3, 1, calendar: calendar), calendar: calendar).compactMap { $0 }
        XCTAssertEqual(grid.map { calendar.component(.day, from: $0) }, Array(1...31))
        XCTAssertTrue(grid.allSatisfy { calendar.component(.hour, from: $0) == 0 })
    }
    func testUpcomingExcludesPastAndCompletedButKeepsEarlierToday() {
        let calendar = calendar()
        let today = date(2026, 10, 14, hour: 15, calendar: calendar)
        let past = ScheduleEntry(workout: WorkoutSpec(), date: date(2026, 10, 13, calendar: calendar))
        let morning = ScheduleEntry(workout: WorkoutSpec(), date: date(2026, 10, 14, hour: 7, calendar: calendar))
        var done = ScheduleEntry(workout: WorkoutSpec(), date: today)
        done.complete = true
        let future = ScheduleEntry(workout: WorkoutSpec(), date: date(2026, 10, 15, calendar: calendar))
        let entries = [future, past, done, morning]
        XCTAssertEqual(ScheduleCalendar.upcoming(entries, today: today, calendar: calendar).map(\.id), [morning.id, future.id])
        XCTAssertEqual(ScheduleCalendar.entries(entries, on: today, calendar: calendar).count, 2)
    }

}
