import XCTest
@testable import PlannerCore

final class PaceEngineTests: XCTestCase {
    private func status(_ goal: GoalPace, day: Double) -> PaceStatus {
        PaceEngine.report(for: goal, at: after(day)).status
    }

    func testOnPace() {
        XCTAssertEqual(status(goal(current: 50), day: 15), .onTrack)
        XCTAssertEqual(status(goal(current: 80), day: 15), .onTrack)
    }

    func testNoProgressOnDayOne() {
        XCTAssertEqual(status(goal(), day: 0), .onTrack)
    }

    func testMonthlyLimits() {
        XCTAssertEqual(status(goal(), day: 1.49), .onTrack)
        XCTAssertEqual(status(goal(), day: 1.5), .slipping)
        XCTAssertEqual(status(goal(), day: 4.49), .slipping)
        XCTAssertEqual(status(goal(), day: 4.5), .behind)
    }

    func testYearlyLimitIsTwentyOneDays() {
        XCTAssertEqual(status(goal(deadline: 365), day: 20.9), .slipping)
        XCTAssertEqual(status(goal(deadline: 365), day: 21), .behind)
    }

    func testAboveTargetIsAchievedEvenAfterTheDeadline() {
        XCTAssertEqual(status(goal(current: 120), day: 5), .achieved)
        XCTAssertEqual(status(goal(current: 100), day: 40), .achieved)
    }

    func testDeadline() {
        XCTAssertEqual(status(goal(current: 90), day: 29.99), .slipping)
        XCTAssertEqual(status(goal(current: 90), day: 30), .overdue)
        XCTAssertEqual(status(goal(current: 90), day: 45), .overdue)
        XCTAssertEqual(PaceEngine.report(for: goal(), at: after(45)).daysLeft, 0)
    }

    func testDecreasingGoal() {
        XCTAssertEqual(status(goal(start: 90, current: 85, target: 80), day: 15), .onTrack)
        XCTAssertEqual(status(goal(start: 90, current: 91, target: 80), day: 10), .behind)
        XCTAssertEqual(status(goal(start: 90, current: 79, target: 80), day: 10), .achieved)
    }

    func testTargetEqualToStart() {
        let report = PaceEngine.report(for: goal(target: 0), at: after(1))
        XCTAssertEqual(report.status, .achieved)
        XCTAssertNil(report.behindDate)
        XCTAssertEqual(report.completion, 1)
    }

    func testStoredStateWins() {
        var dropped = goal()
        dropped.state = .dropped
        XCTAssertEqual(status(dropped, day: 20), .dropped)
        XCTAssertNil(PaceEngine.report(for: dropped, at: after(20)).behindDate)
    }

    func testPredictedDateIsWhenTheStatusFlips() throws {
        for (current, deadline) in [(0.0, 30.0), (10, 30), (40, 30), (70, 30), (0, 365), (60, 365), (-5, 30)] {
            let subject = goal(current: current, deadline: deadline)
            let date = try XCTUnwrap(PaceEngine.report(for: subject, at: epoch).behindDate)
            XCTAssertEqual(PaceEngine.report(for: subject, at: date).status, .behind, "\(current) of \(deadline)")
            let before = PaceEngine.report(for: subject, at: date.addingTimeInterval(-60)).status
            XCTAssertNotEqual(before, .behind, "\(current) of \(deadline)")
        }
    }

    func testNearlyFinishedGoalIsNextDueAtItsDeadline() {
        XCTAssertEqual(PaceEngine.report(for: goal(current: 95), at: epoch).behindDate, after(30))
    }

    /// The example from the plan: 60 km in 30 days, at 30 km on day 18.
    func testNumbersShownOnScreen() {
        let report = PaceEngine.report(for: goal(current: 30, target: 60), at: after(18))
        XCTAssertEqual(report.status, .slipping)
        XCTAssertEqual(report.expectedValue, 36, accuracy: 1e-6)
        XCTAssertEqual(report.completion, 0.5, accuracy: 1e-9)
        XCTAssertEqual(report.expectedCompletion, 0.6, accuracy: 1e-9)
        XCTAssertEqual(report.daysBehind, 3, accuracy: 1e-6)
        XCTAssertEqual(report.projectedValue, 50, accuracy: 1e-6)
        XCTAssertEqual(report.daysLeft, 12)
        XCTAssertEqual(report.neededPerWeek, 17.5, accuracy: 1e-6)
    }
}
