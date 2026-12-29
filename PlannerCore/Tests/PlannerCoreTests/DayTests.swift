import XCTest
@testable import PlannerCore

final class DayTests: XCTestCase {
    func testLeapYears() {
        XCTAssertEqual(day("2028-02-28").adding(1).key, "2028-02-29")
        XCTAssertEqual(day("2027-02-28").adding(1).key, "2027-03-01")
        XCTAssertNil(Day(key: "2027-02-29"))
        XCTAssertNil(Day(key: "2100-02-29"))
        XCTAssertNotNil(Day(key: "2000-02-29"))
    }

    func testRejectsBadKeys() {
        for key in ["", "2026-1-05", "2026-13-01", "2026-00-10", "2026-04-31", "today", "2026-01-01-01"] {
            XCTAssertNil(Day(key: key), key)
        }
    }

    func testMatchesFoundationAcrossYears() {
        for offset in stride(from: 0, to: 366 * 40, by: 13) {
            let expected = day("2020-01-01").adding(offset)
            let date = utc.date(expected, minute: 0)
            XCTAssertEqual(date.timeIntervalSince1970, Double(expected.number) * 86_400)
            XCTAssertEqual(utc.day(of: date), expected)
        }
    }

    func testWeekdays() {
        XCTAssertEqual(day("1970-01-01").weekday, .thursday)
        XCTAssertEqual(day("2026-12-29").weekday, .tuesday)
        XCTAssertEqual(day("1969-12-28").weekday, .sunday)
    }

    func testSevenOClockStaysSevenThroughClockChanges() {
        // New York moves forward on 8 March 2026 and back on 1 November 2026.
        let before = newYork.date(day("2026-03-07"), minute: 420)
        let changed = newYork.date(day("2026-03-08"), minute: 420)
        XCTAssertEqual(changed.timeIntervalSince(before), 23 * 3_600)
        let autumn = newYork.date(day("2026-10-31"), minute: 420)
        let autumnChanged = newYork.date(day("2026-11-01"), minute: 420)
        XCTAssertEqual(autumnChanged.timeIntervalSince(autumn), 25 * 3_600)
    }

    func testSkippedTimeStaysOnTheSameDay() {
        let skipped = newYork.date(day("2026-03-08"), minute: 150)
        XCTAssertEqual(newYork.day(of: skipped), day("2026-03-08"))
    }

    func testCodesAsItsKey() throws {
        let data = try JSONEncoder().encode([day("2026-12-29")])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "[\"2026-12-29\"]")
        XCTAssertEqual(try JSONDecoder().decode([Day].self, from: data), [day("2026-12-29")])
        XCTAssertThrowsError(try JSONDecoder().decode([Day].self, from: Data("[\"2026-02-30\"]".utf8)))
    }
}
