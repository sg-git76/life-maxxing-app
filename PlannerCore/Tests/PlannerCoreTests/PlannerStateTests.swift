import XCTest
@testable import PlannerCore

final class PlannerStateTests: XCTestCase {
    // Monday to the following Tuesday.
    private let monday = day("2026-12-28")
    private let copyID = UUID()

    private func task(_ rule: RepeatRule, last: Day? = nil) -> PlannedTask {
        PlannedTask(
            title: "Run", recurrence: Recurrence(firstDay: monday, rule: rule, lastDay: last),
            startMinute: 420, durationMinutes: 45
        )
    }

    private func days(_ state: PlannerState, _ id: UUID) -> [Int] {
        (0..<14).filter { offset in
            state.occurrences(on: monday.adding(offset)).contains { $0.task.id == id }
        }
    }

    private func isDone(_ state: PlannerState, _ id: UUID, _ offset: Int) -> Bool {
        state.occurrences(on: monday.adding(offset)).contains { $0.task.id == id && $0.isDone }
    }

    /// Changes the occurrence on `offset`, optionally moving it by some days.
    private func edit(
        _ state: inout PlannerState, _ task: PlannedTask, on offset: Int, by shift: Int = 0,
        scope: EditScope, change: (inout PlannedTask) -> Void = { $0.startMinute = 600 }
    ) {
        let day = monday.adding(offset)
        var edited = PlannedOccurrence(task: task, day: day, isDone: false).editable
        edited.recurrence.firstDay = day.adding(shift)
        change(&edited)
        state.edit(edited, on: day, scope: scope, newID: copyID)
    }

    func testOnlyThisDaySplitsOffACopy() {
        let run = task(.daily)
        var state = PlannerState(tasks: [run])
        state.setDone(true, for: OccurrenceKey(taskID: run.id, day: monday.adding(2)))
        edit(&state, run, on: 2, by: 1, scope: .onlyThisDay)
        XCTAssertEqual(days(state, run.id), Array(0..<14).filter { $0 != 2 })
        XCTAssertEqual(days(state, copyID), [3])
        XCTAssertTrue(isDone(state, copyID, 3))
        XCTAssertEqual(state.tasks[copyID]?.startMinute, 600)
        XCTAssertEqual(state.tasks[copyID]?.detachedFromID, run.id)
        XCTAssertEqual(state.tasks[run.id]?.startMinute, 420)
    }

    func testThisAndFollowingStartsANewSeries() {
        let run = task(.daily)
        var state = PlannerState(tasks: [run])
        for offset in [1, 6] { state.setDone(true, for: OccurrenceKey(taskID: run.id, day: monday.adding(offset))) }
        edit(&state, run, on: 5, scope: .thisAndFollowing)
        XCTAssertEqual(days(state, run.id), Array(0..<5))
        XCTAssertEqual(days(state, copyID), Array(5..<14))
        XCTAssertTrue(isDone(state, run.id, 1))
        XCTAssertTrue(isDone(state, copyID, 6))
        XCTAssertFalse(isDone(state, copyID, 5))
    }

    func testThisAndFollowingFromTheFirstDayKeepsTheSeries() {
        let run = task(.daily)
        var state = PlannerState(tasks: [run])
        edit(&state, run, on: 0, scope: .thisAndFollowing)
        XCTAssertEqual(state.tasks.count, 1)
        XCTAssertEqual(state.tasks[run.id]?.startMinute, 600)
        XCTAssertEqual(days(state, run.id), Array(0..<14))
    }

    func testEveryDayKeepsTheFirstDay() {
        let run = task(.daily)
        var state = PlannerState(tasks: [run])
        edit(&state, run, on: 5, scope: .all)
        XCTAssertEqual(state.tasks[run.id]?.recurrence.firstDay, monday)
        XCTAssertEqual(state.tasks[run.id]?.startMinute, 600)
    }

    func testMovingAWeeklySeriesMovesItsWeekdaysAndHistory() {
        let run = task(.weekly(on: [.monday, .thursday]), last: monday.adding(10))
        var state = PlannerState(tasks: [run])
        XCTAssertEqual(days(state, run.id), [0, 3, 7, 10])
        state.setDone(true, for: OccurrenceKey(taskID: run.id, day: monday))
        edit(&state, run, on: 3, by: 1, scope: .all)
        XCTAssertEqual(days(state, run.id), [1, 4, 8, 11])
        XCTAssertTrue(isDone(state, run.id, 1))
    }

    func testChoosingNewWeekdaysUsesThemAsChosen() {
        let run = task(.weekly(on: [.monday]))
        var state = PlannerState(tasks: [run])
        edit(&state, run, on: 7, scope: .all) { $0.recurrence.rule = .weekly(on: [.wednesday]) }
        XCTAssertEqual(days(state, run.id), [2, 9])
    }

    func testStoppingTheRepeatKeepsTheDayBeingEdited() {
        let run = task(.daily, last: monday.adding(12))
        var state = PlannerState(tasks: [run])
        for offset in [1, 5] { state.setDone(true, for: OccurrenceKey(taskID: run.id, day: monday.adding(offset))) }
        edit(&state, run, on: 5, scope: .all) { $0.recurrence.rule = .never }
        XCTAssertEqual(days(state, run.id), [5])
        XCTAssertTrue(isDone(state, run.id, 5))
        XCTAssertEqual(state.marks.count, 1)
        XCTAssertNil(state.tasks[run.id]?.recurrence.lastDay)
    }

    func testMovingASingleTaskKeepsItDone() {
        let run = task(.never)
        var state = PlannerState(tasks: [run])
        state.setDone(true, for: OccurrenceKey(taskID: run.id, day: monday))
        edit(&state, run, on: 0, by: 2, scope: .all)
        XCTAssertEqual(days(state, run.id), [2])
        XCTAssertTrue(isDone(state, run.id, 2))
    }

    func testDelete() {
        let run = task(.daily)
        let start = PlannerState(tasks: [run], marks: [
            OccurrenceKey(taskID: run.id, day: monday): .done,
            OccurrenceKey(taskID: run.id, day: monday.adding(6)): .done,
        ])
        var one = start, following = start, all = start, fromFirst = start
        one.delete(run.id, on: monday.adding(4), scope: .onlyThisDay)
        XCTAssertEqual(days(one, run.id), Array(0..<14).filter { $0 != 4 })
        following.delete(run.id, on: monday.adding(4), scope: .thisAndFollowing)
        XCTAssertEqual(days(following, run.id), Array(0..<4))
        XCTAssertEqual(following.marks.count, 1)
        all.delete(run.id, on: monday.adding(4), scope: .all)
        XCTAssertEqual(all, PlannerState())
        fromFirst.delete(run.id, on: monday, scope: .thisAndFollowing)
        XCTAssertEqual(fromFirst, PlannerState())
    }

    func testChangesListOnlyWhatDiffers() {
        let run = task(.daily), other = task(.never)
        let old = PlannerState(tasks: [run, other])
        var new = old
        XCTAssertTrue(PlannerChanges(from: old, to: new).isEmpty)
        new.delete(run.id, on: monday.adding(1), scope: .onlyThisDay)
        new.delete(other.id, on: monday, scope: .all)
        let forward = PlannerChanges(from: old, to: new)
        XCTAssertEqual(forward.savedTasks, [])
        XCTAssertEqual(forward.deletedTaskIDs, [other.id])
        XCTAssertEqual(forward.savedMarks.count, 1)
        let back = PlannerChanges(from: new, to: old)
        XCTAssertEqual(back.savedTasks, [other])
        XCTAssertEqual(back.deletedMarks.count, 1)
    }

    func testProblems() {
        XCTAssertNil(task(.daily).problem)
        var bad = task(.daily)
        bad.title = "  "
        XCTAssertEqual(bad.problem, .noTitle)
        bad = task(.never)
        bad.durationMinutes = 0
        XCTAssertEqual(bad.problem, .endTooEarly)
        XCTAssertEqual(task(.weekly(on: [])).problem, .noWeekdays)
        XCTAssertEqual(task(.daily, last: monday.adding(-1)).problem, .neverOccurs)
        XCTAssertEqual(task(.weekly(on: [.friday]), last: monday.adding(2)).problem, .neverOccurs)
    }

    func testStartOfWeek() {
        XCTAssertEqual(day("2026-12-30").startOfWeek(firstWeekday: .sunday), day("2026-12-27"))
        XCTAssertEqual(day("2026-12-30").startOfWeek(firstWeekday: .monday), monday)
        XCTAssertEqual(day("2026-12-27").startOfWeek(firstWeekday: .monday), day("2026-12-21"))
    }
}
