import XCTest
@testable import PlannerCore

final class RecurrenceEngineTests: XCTestCase {
    // Monday 28 December 2026 to Sunday 10 January 2027.
    private let monday = day("2026-12-28")

    private func keys(_ rule: RepeatRule, first: Day? = nil, last: Day? = nil) -> [String] {
        let recurrence = Recurrence(firstDay: first ?? monday, rule: rule, lastDay: last)
        return RecurrenceEngine.days(for: recurrence, from: monday, count: 14).map(\.key)
    }

    func testNeverHappensOnce() {
        XCTAssertEqual(keys(.never), ["2026-12-28"])
    }

    func testDailyStartsOnItsFirstDayAndIncludesItsLast() {
        XCTAssertEqual(
            keys(.daily, first: day("2026-12-30"), last: day("2027-01-01")),
            ["2026-12-30", "2026-12-31", "2027-01-01"]
        )
    }

    func testWeekdaysSkipWeekends() {
        let result = keys(.weekdays)
        XCTAssertEqual(result.count, 10)
        XCTAssertFalse(result.contains("2027-01-02"))
        XCTAssertFalse(result.contains("2027-01-03"))
    }

    func testChosenWeekdays() {
        XCTAssertEqual(
            keys(.weekly(on: [.monday, .sunday])),
            ["2026-12-28", "2027-01-03", "2027-01-04", "2027-01-10"]
        )
        XCTAssertEqual(keys(.weekly(on: [])), [])
    }

    func testDailyIncludesLeapDay() {
        let recurrence = Recurrence(firstDay: day("2028-02-01"), rule: .daily)
        XCTAssertTrue(RecurrenceEngine.occurs(recurrence, on: day("2028-02-29")))
    }

    func testEndBeforeStartNeverOccurs() {
        XCTAssertEqual(keys(.daily, last: day("2026-12-27")), [])
    }
}
