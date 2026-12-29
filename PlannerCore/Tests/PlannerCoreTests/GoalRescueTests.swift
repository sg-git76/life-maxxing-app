import XCTest
@testable import PlannerCore

final class GoalRescueTests: XCTestCase {
    private let behind = goal(current: 22, target: 60)

    func testRecommitStartsANewLineToday() {
        let result = GoalRescue.recommit(behind, horizon: .month, at: after(18), clock: utc)
        XCTAssertEqual(result.target, 60)
        XCTAssertEqual(result.deadline, after(30))
        XCTAssertEqual(result.baselineValue, 22)
        XCTAssertEqual(PaceEngine.report(for: behind, at: after(18)).status, .behind)
        XCTAssertEqual(PaceEngine.report(for: result, at: after(18)).status, .onTrack)
        // 12 days are left, so it falls behind again after 15% of those.
        XCTAssertEqual(PaceEngine.report(for: result, at: after(19.79)).status, .slipping)
        XCTAssertEqual(PaceEngine.report(for: result, at: after(19.8)).status, .behind)
    }

    func testOverdueRecommitGetsOneMorePeriod() {
        let now = newYork.date(day("2027-01-31"), minute: 600)
        var overdue = behind
        overdue.deadline = now
        let month = GoalRescue.recommit(overdue, horizon: .month, at: now, clock: newYork)
        let year = GoalRescue.recommit(overdue, horizon: .year, at: now, clock: newYork)
        XCTAssertEqual(newYork.day(of: month.deadline), day("2027-02-28"))
        XCTAssertEqual(newYork.day(of: year.deadline), day("2028-01-31"))
        XCTAssertEqual(PaceEngine.report(for: month, at: now).status, .onTrack)
    }

    func testShrinkKeepsTheDeadlineAndStartsAgain() throws {
        let result = try XCTUnwrap(GoalRescue.shrink(behind, to: 37, horizon: .month, at: after(18), clock: utc))
        XCTAssertEqual(result.target, 37)
        XCTAssertEqual(result.deadline, after(30))
        XCTAssertEqual(PaceEngine.report(for: result, at: after(18)).status, .onTrack)
    }

    func testShrinkToTodaysTotalFinishesTheGoal() {
        let result = GoalRescue.shrink(behind, to: 22, horizon: .month, at: after(40), clock: utc)
        XCTAssertEqual(result?.state, .achieved)
        XCTAssertEqual(result?.deadline, after(30))
    }

    func testShrinkRejectsBadTargets() {
        for target in [60, 70, 21, Double.nan, Double.infinity] {
            XCTAssertNil(GoalRescue.shrink(behind, to: target, horizon: .month, at: after(18), clock: utc))
        }
        XCTAssertNil(GoalRescue.shrink(goal(), to: 0, horizon: .month, at: after(18), clock: utc))
        let weight = goal(start: 90, current: 88, target: 80)
        XCTAssertNotNil(GoalRescue.shrink(weight, to: 85, horizon: .month, at: after(18), clock: utc))
        XCTAssertNil(GoalRescue.shrink(weight, to: 79, horizon: .month, at: after(18), clock: utc))
        XCTAssertNil(GoalRescue.shrink(weight, to: 89, horizon: .month, at: after(18), clock: utc))
    }

    func testSuggestedTarget() {
        XCTAssertEqual(GoalRescue.suggestedTarget(for: behind, at: after(18)), 37)
        // Nothing logged yet: a tenth of the way.
        XCTAssertEqual(GoalRescue.suggestedTarget(for: goal(), at: after(18)), 10)
        XCTAssertEqual(GoalRescue.suggestedTarget(for: goal(start: 90, current: 88, target: 80), at: after(15)), 86)
        XCTAssertNil(GoalRescue.suggestedTarget(for: goal(target: 1), at: after(18)))
    }

    func testDropAndChoiceOrder() {
        XCTAssertEqual(GoalRescue.drop(behind).state, .dropped)
        XCTAssertEqual(GoalRescue.choices(earlierRecommits: 1).first, .recommit)
        XCTAssertEqual(GoalRescue.choices(earlierRecommits: 2).first, .shrink)
    }
}
