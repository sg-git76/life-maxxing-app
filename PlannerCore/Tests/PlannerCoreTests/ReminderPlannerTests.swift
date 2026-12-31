import XCTest
@testable import PlannerCore

final class ReminderPlannerTests: XCTestCase {
    private let today = day("2026-06-01")
    private var now: Date { newYork.date(today, minute: 400) }

    private func task(
        _ rule: RepeatRule = .daily, first: Day? = nil, minute: Int = 420, lead: Int? = 0
    ) -> TaskReminderInput {
        TaskReminderInput(
            id: UUID(), title: "Task", recurrence: Recurrence(firstDay: first ?? today, rule: rule),
            startMinute: minute, leadMinutes: lead
        )
    }

    private func plan(
        _ tasks: [TaskReminderInput] = [], done: Set<OccurrenceKey> = [], snoozes: [Snooze] = [],
        goals: [GoalReminderInput] = [], signatureEnds: Date? = nil, now: Date? = nil
    ) -> ReminderPlan {
        ReminderPlanner.plan(
            tasks: tasks, finishedOrSkipped: done, snoozes: snoozes, goals: goals,
            signatureEnds: signatureEnds, now: now ?? self.now, clock: newYork
        )
    }

    private func goalInput(current: Double = 0, start: Date, end: Date) -> GoalReminderInput {
        GoalReminderInput(id: UUID(), title: "Goal", pace: GoalPace(
            startValue: 0, currentValue: current, target: 100,
            baselineDate: start, baselineValue: 0, deadline: end
        ))
    }

    private func goalDates(_ plan: ReminderPlan) -> [Date] {
        plan.reminders.compactMap { if case .goal = $0.kind { return $0.fireDate } else { return nil } }
    }

    private func taskReminders(_ plan: ReminderPlan) -> [PlannedReminder] {
        plan.reminders.filter {
            switch $0.kind {
            case .task, .snooze: return true
            default: return false
            }
        }
    }

    func testBusyPlanUsesAtMostSixtySlots() {
        let tasks = (0..<12).map { task(minute: 420 + $0) }
        let done = OccurrenceKey(taskID: tasks[0].id, day: today)
        let goals = (0..<9).map { _ in
            goalInput(start: newYork.date(day("2026-05-30"), minute: 0), end: newYork.date(day("2026-07-01"), minute: 0))
        }
        let result = plan(tasks, done: [done], goals: goals, signatureEnds: newYork.date(day("2026-06-05"), minute: 0))

        XCTAssertEqual(ReminderPlanner.maximumReminders, 60)
        XCTAssertEqual(result.reminders.count, 59, "No backup was due, so its slot is free")
        XCTAssertEqual(taskReminders(result).count, 51)
        XCTAssertEqual(goalDates(result).count, 6)
        XCTAssertEqual(result.waitingCount, 12 * 15 - 1 - 51)
        XCTAssertFalse(result.reminders.contains { $0.kind == .task(done) })
        XCTAssertTrue(result.reminders.allSatisfy { $0.fireDate > now })
        XCTAssertEqual(result.reminders.map(\.fireDate), result.reminders.map(\.fireDate).sorted())
        XCTAssertEqual(Set(result.reminders.map(\.identifier)).count, 59)
        XCTAssertEqual(result.coveredUntil, taskReminders(result).last?.fireDate)
    }

    func testKeepsTheSoonest() {
        let late = (0..<10).map { _ in task(minute: 1_200) }
        let early = task(minute: 410)
        let result = plan(late + [early])
        XCTAssertEqual(result.reminders.first?.kind, .task(OccurrenceKey(taskID: early.id, day: today)))
    }

    func testLeadTimeAndPastReminders() {
        XCTAssertEqual(
            taskReminders(plan([task(.never, minute: 430, lead: 10)])).map(\.fireDate),
            [newYork.date(today, minute: 420)]
        )
        // Its reminder time is exactly now, so it is too late to schedule.
        XCTAssertEqual(taskReminders(plan([task(.never, minute: 410, lead: 10)])), [])
        XCTAssertEqual(taskReminders(plan([task(lead: nil)])), [])
    }

    func testReminderCanFallOnTheDayBefore() {
        let result = plan([task(.never, first: day("2026-06-02"), minute: 5, lead: 30)])
        XCTAssertEqual(taskReminders(result).map(\.fireDate), [newYork.date(today, minute: 1_415)])
    }

    func testStaysAtSevenThroughAClockChange() {
        let start = newYork.date(day("2026-03-06"), minute: 0)
        let result = plan([task(first: day("2026-03-06"))], now: start)
        let calendar: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "America/New_York")!
            return calendar
        }()
        XCTAssertEqual(taskReminders(result).count, 15)
        XCTAssertTrue(taskReminders(result).allSatisfy { calendar.component(.hour, from: $0.fireDate) == 7 })
    }

    func testSnoozeIsKeptUntilTheTaskIsDone() {
        let key = OccurrenceKey(taskID: UUID(), day: today)
        let snooze = Snooze(occurrence: key, title: "Task", fireDate: now.addingTimeInterval(600))
        XCTAssertEqual(taskReminders(plan(snoozes: [snooze])).map(\.kind), [.snooze(key)])
        XCTAssertEqual(taskReminders(plan(done: [key], snoozes: [snooze])), [])
    }

    func testGoalAlertIsTheFirstEveningAfterItFallsBehind() {
        // Falls behind after 4.5 of 30 days: noon on 5 June.
        let start = newYork.date(today, minute: 0)
        let end = start.addingTimeInterval(30 * 86_400)
        XCTAssertEqual(goalDates(plan(goals: [goalInput(start: start, end: end)])),
                       [newYork.date(day("2026-06-05"), minute: 1_140)])
        // Starting at 20:00 moves the limit to 08:00 on 6 June.
        let evening = newYork.date(today, minute: 1_200)
        XCTAssertEqual(goalDates(plan(goals: [goalInput(start: evening, end: evening.addingTimeInterval(30 * 86_400))])),
                       [newYork.date(day("2026-06-06"), minute: 1_140)])
    }

    func testGoalAlreadyBehindIsRaisedTheNextEvening() {
        let input = goalInput(
            start: newYork.date(day("2026-05-01"), minute: 0), end: newYork.date(day("2026-06-10"), minute: 0)
        )
        XCTAssertEqual(goalDates(plan(goals: [input])), [newYork.date(today, minute: 1_140)])
        let night = newYork.date(today, minute: 1_140)
        XCTAssertEqual(goalDates(plan(goals: [input], now: night)), [newYork.date(day("2026-06-02"), minute: 1_140)])
    }

    func testFinishedGoalsGetNoAlert() {
        let start = newYork.date(today, minute: 0)
        let achieved = goalInput(current: 100, start: start, end: start.addingTimeInterval(30 * 86_400))
        var dropped = goalInput(start: start, end: start.addingTimeInterval(30 * 86_400))
        dropped.pace.state = .dropped
        XCTAssertEqual(goalDates(plan(goals: [achieved, dropped])), [])
    }

    func testUpkeepReminders() {
        let ends = newYork.date(day("2026-06-05"), minute: 600)
        let result = plan(signatureEnds: ends)
        XCTAssertEqual(result.reminders.map(\.identifier), ["upkeep.signature", "upkeep.window"])
        XCTAssertEqual(result.reminders.first?.fireDate, newYork.date(day("2026-06-04"), minute: 600))
        XCTAssertEqual(result.coveredUntil, newYork.date(day("2026-06-15"), minute: 0))
        XCTAssertEqual(result.reminders.last?.fireDate, newYork.date(day("2026-06-14"), minute: 1_380))
        // Less than a day left: that warning has already been given.
        XCTAssertEqual(plan(signatureEnds: now.addingTimeInterval(3_600)).reminders.map(\.identifier), ["upkeep.window"])
    }

    func testPlanningTwiceGivesTheSamePlan() {
        let tasks = (0..<12).map { _ in task() }
        XCTAssertEqual(plan(tasks), plan(tasks.reversed()))
    }
}
