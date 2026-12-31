import Foundation

public struct OccurrenceKey: Hashable, Sendable {
    public let taskID: UUID
    public let day: Day

    public init(taskID: UUID, day: Day) {
        self.taskID = taskID
        self.day = day
    }
}

public struct TaskReminderInput: Sendable {
    public var id: UUID
    public var title: String
    public var recurrence: Recurrence
    /// Minutes after midnight, on the wall clock.
    public var startMinute: Int
    /// Minutes before the start. Nil means no reminder.
    public var leadMinutes: Int?

    public init(id: UUID, title: String, recurrence: Recurrence, startMinute: Int, leadMinutes: Int?) {
        self.id = id
        self.title = title
        self.recurrence = recurrence
        self.startMinute = startMinute
        self.leadMinutes = leadMinutes
    }
}

public struct Snooze: Sendable {
    public var occurrence: OccurrenceKey
    public var title: String
    public var fireDate: Date

    public init(occurrence: OccurrenceKey, title: String, fireDate: Date) {
        self.occurrence = occurrence
        self.title = title
        self.fireDate = fireDate
    }
}

public struct GoalReminderInput: Sendable {
    public var id: UUID
    public var title: String
    public var pace: GoalPace

    public init(id: UUID, title: String, pace: GoalPace) {
        self.id = id
        self.title = title
        self.pace = pace
    }
}

public struct PlannedReminder: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case task(OccurrenceKey)
        case snooze(OccurrenceKey)
        case goal(UUID)
        case signatureEnding
        case remindersRunningOut
        case backupDue
    }

    public let kind: Kind
    public let fireDate: Date
    /// The task or goal title. Empty for upkeep reminders.
    public let title: String

    public init(kind: Kind, fireDate: Date, title: String) {
        self.kind = kind
        self.fireDate = fireDate
        self.title = title
    }

    /// Stable, so planning again replaces a request instead of adding another.
    public var identifier: String {
        switch kind {
        case .task(let key): return "task.\(key.taskID.uuidString).\(key.day.key)"
        case .snooze(let key): return "snooze.\(key.taskID.uuidString).\(key.day.key)"
        case .goal(let id): return "goal.\(id.uuidString)"
        case .signatureEnding: return "upkeep.signature"
        case .remindersRunningOut: return "upkeep.window"
        case .backupDue: return "upkeep.backup"
        }
    }
}

public struct ReminderPlan: Equatable, Sendable {
    /// Soonest first, and never more than `ReminderPlanner.maximumReminders`.
    public let reminders: [PlannedReminder]
    /// Task reminders are complete up to this moment.
    public let coveredUntil: Date
    /// Task reminders inside the window that did not get a slot.
    public let waitingCount: Int
}

/// iOS keeps at most 64 pending reminders, so this picks the soonest ones itself.
public enum ReminderPlanner {
    public static let taskSlots = 51
    public static let goalSlots = 6
    public static let upkeepSlots = 3
    public static let maximumReminders = taskSlots + goalSlots + upkeepSlots
    public static let windowDays = 14
    /// Goal alerts and backup reminders arrive at 19:00.
    public static let goalAlertMinute = 19 * 60

    public static func plan(
        tasks: [TaskReminderInput],
        finishedOrSkipped: Set<OccurrenceKey>,
        snoozes: [Snooze],
        goals: [GoalReminderInput],
        signatureEnds: Date?,
        backupDue: Date? = nil,
        now: Date,
        clock: LocalClock
    ) -> ReminderPlan {
        let today = clock.day(of: now)

        var taskReminders: [PlannedReminder] = []
        for task in tasks {
            guard let lead = task.leadMinutes else { continue }
            // One extra day, because a long lead time can pull it into the window.
            for day in RecurrenceEngine.days(for: task.recurrence, from: today, count: windowDays + 1) {
                let key = OccurrenceKey(taskID: task.id, day: day)
                let fireDate = clock.date(day, minute: task.startMinute).addingTimeInterval(Double(-lead * 60))
                guard fireDate > now, !finishedOrSkipped.contains(key) else { continue }
                taskReminders.append(PlannedReminder(kind: .task(key), fireDate: fireDate, title: task.title))
            }
        }
        for snooze in snoozes where snooze.fireDate > now && !finishedOrSkipped.contains(snooze.occurrence) {
            taskReminders.append(PlannedReminder(
                kind: .snooze(snooze.occurrence), fireDate: snooze.fireDate, title: snooze.title
            ))
        }

        let goalReminders = goals.compactMap { goal -> PlannedReminder? in
            guard let behindDate = PaceEngine.report(for: goal.pace, at: now).behindDate else { return nil }
            let fireDate = goalAlert(onOrAfter: behindDate, now: now, clock: clock)
            return PlannedReminder(kind: .goal(goal.id), fireDate: fireDate, title: goal.title)
        }

        let keptTasks = Array(soonestFirst(taskReminders).prefix(taskSlots))
        let keptGoals = Array(soonestFirst(goalReminders).prefix(goalSlots))
        let waitingCount = taskReminders.count - keptTasks.count
        let coveredUntil = waitingCount > 0
            ? keptTasks[taskSlots - 1].fireDate
            : clock.date(today.adding(windowDays), minute: 0)

        var upkeep: [PlannedReminder] = []
        if let signatureEnds {
            upkeep.append(PlannedReminder(
                kind: .signatureEnding, fireDate: signatureEnds.addingTimeInterval(-86_400), title: ""
            ))
        }
        upkeep.append(PlannedReminder(
            kind: .remindersRunningOut, fireDate: coveredUntil.addingTimeInterval(-3_600), title: ""
        ))
        if let backupDue {
            upkeep.append(PlannedReminder(
                kind: .backupDue, fireDate: backupAlert(due: backupDue, now: now, clock: clock), title: ""
            ))
        }
        upkeep.removeAll { $0.fireDate <= now }

        return ReminderPlan(
            reminders: soonestFirst(keptTasks + keptGoals + upkeep),
            coveredUntil: coveredUntil,
            waitingCount: waitingCount
        )
    }

    /// The first 19:00 that is not before the goal falls behind and is still ahead.
    private static func goalAlert(onOrAfter behindDate: Date, now: Date, clock: LocalClock) -> Date {
        var day = clock.day(of: max(behindDate, now))
        while true {
            let alert = clock.date(day, minute: goalAlertMinute)
            if alert >= behindDate, alert > now { return alert }
            day = day.adding(1)
        }
    }

    /// The first 19:00 once a backup is due, then once a week until one is made.
    private static func backupAlert(due: Date, now: Date, clock: LocalClock) -> Date {
        var day = clock.day(of: due)
        if clock.date(day, minute: goalAlertMinute) < due { day = day.adding(1) }
        let daysLate = clock.day(of: now).number - day.number
        if daysLate > 0 { day = day.adding((daysLate + 6) / 7 * 7) }
        let alert = clock.date(day, minute: goalAlertMinute)
        return alert > now ? alert : clock.date(day.adding(7), minute: goalAlertMinute)
    }

    private static func soonestFirst(_ reminders: [PlannedReminder]) -> [PlannedReminder] {
        reminders.sorted { ($0.fireDate, $0.identifier) < ($1.fireDate, $1.identifier) }
    }
}
