import PlannerCore
import XCTest
@testable import PlannerStore

@MainActor
final class GoalStorageTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func media(_ kind: MediaKind) -> MediaItem {
        MediaItem(
            id: UUID(), fileName: "\(UUID().uuidString).mov", kind: kind, addedAt: start,
            seconds: kind == .video ? 12.5 : nil, byteCount: 2_048
        )
    }

    private func makeGoal() -> Goal {
        Goal(
            title: " Run 60 km ", unit: "km", horizon: .month, startValue: 0, target: 60,
            startDate: start, deadline: start.addingTimeInterval(30 * 86_400), why: media(.video)
        )
    }

    func testReachingTheTargetFinishesAndRemovingTheEntryReopens() {
        var goal = makeGoal()
        XCTAssertEqual(goal.title, "Run 60 km")
        goal.log(ProgressEntry(date: start.addingTimeInterval(60), total: 20))
        XCTAssertEqual(goal.state, .active)
        let last = ProgressEntry(date: start.addingTimeInterval(120), total: 60)
        goal.log(last)
        XCTAssertEqual(goal.state, .achieved)
        goal.removeEntry(last.id)
        XCTAssertEqual(goal.state, .active)
        XCTAssertEqual(goal.currentValue, 20)
    }

    func testDecisionsChangeTheGoalAndAreKept() {
        let clock = LocalClock(timeZone: .gmt)
        var goal = makeGoal()
        let late = start.addingTimeInterval(40 * 86_400)
        XCTAssertEqual(goal.report(at: late).status, .overdue)
        XCTAssertFalse(goal.decide(.shrink, note: "", newTarget: 70, at: late, clock: clock))
        XCTAssertTrue(goal.decisions.isEmpty)
        XCTAssertTrue(goal.decide(.recommit, note: "Mornings", at: late, clock: clock))
        XCTAssertEqual(goal.report(at: late).status, .onTrack)
        XCTAssertEqual(clock.minute(of: goal.deadline), 1_439)
        XCTAssertTrue(goal.decide(.drop, note: "Not now", at: late, clock: clock))
        XCTAssertEqual(goal.state, .dropped)
        XCTAssertEqual(goal.decisions.map(\.choice), [.recommit, .drop])
    }

    func testGoalsComeBackAndUndoRestoresADeletedOne() throws {
        let container = try PlannerContainer.open(inMemory: true)
        let repository = PlannerRepository(container: container)
        var goal = makeGoal()
        goal.log(ProgressEntry(date: start.addingTimeInterval(60), total: 20, note: "Slow", proof: media(.photo)))
        goal.log(ProgressEntry(date: start.addingTimeInterval(120), total: 25))
        goal.addWhy(media(.video))
        XCTAssertTrue(goal.decide(
            .shrink, note: "Knee", newTarget: 40, at: start.addingTimeInterval(20 * 86_400),
            clock: LocalClock(timeZone: .gmt)
        ))
        let full = PlannerState(goals: [goal])
        try repository.apply(PlannerChanges(from: PlannerState(), to: full))
        XCTAssertEqual(try PlannerRepository(container: container).load().media, full.media)

        var shorter = goal
        shorter.removeEntry(goal.entries[0].id)
        let changed = PlannerState(goals: [shorter])
        try repository.apply(PlannerChanges(from: full, to: changed))
        XCTAssertEqual(try repository.load(), changed)

        try repository.apply(PlannerChanges(from: changed, to: PlannerState()))
        XCTAssertEqual(try repository.load(), PlannerState())
        try repository.apply(PlannerChanges(from: PlannerState(), to: changed))
        XCTAssertEqual(try repository.load(), changed)
    }
}
