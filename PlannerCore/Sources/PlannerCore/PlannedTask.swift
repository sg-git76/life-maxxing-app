import Foundation

public struct PlannedTask: Identifiable, Hashable, Codable, Sendable {
    public static let minimumDuration = 5

    public var id: UUID
    public var title: String
    public var notes: String
    public var colorIndex: Int
    public var recurrence: Recurrence
    /// Minutes after midnight, on the wall clock.
    public var startMinute: Int
    public var durationMinutes: Int
    /// Minutes before the start. Nil means no reminder.
    public var leadMinutes: Int?
    /// The series this day was split from, when only one day was changed.
    public var detachedFromID: UUID?

    public init(
        id: UUID = UUID(), title: String, notes: String = "", colorIndex: Int = 0, recurrence: Recurrence,
        startMinute: Int, durationMinutes: Int, leadMinutes: Int? = nil, detachedFromID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.colorIndex = colorIndex
        self.recurrence = recurrence
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.leadMinutes = leadMinutes
        self.detachedFromID = detachedFromID
    }

    public var endMinute: Int { startMinute + durationMinutes }
    public var repeats: Bool { recurrence.rule != .never }

    /// What must be fixed before it can be saved.
    public var problem: TaskProblem? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .noTitle }
        if durationMinutes < Self.minimumDuration || endMinute > 1_440 { return .endTooEarly }
        if recurrence.rule == .weekly(on: []) { return .noWeekdays }
        if RecurrenceEngine.firstDay(for: recurrence, onOrAfter: recurrence.firstDay) == nil { return .neverOccurs }
        return nil
    }
}

public enum TaskProblem: Sendable {
    case noTitle, endTooEarly, noWeekdays, neverOccurs
}

public enum OccurrenceMark: String, Codable, Sendable {
    case done, skipped
}

/// A task as it appears on one day.
public struct PlannedOccurrence: Identifiable, Hashable, Sendable {
    public let task: PlannedTask
    public let day: Day
    public let isDone: Bool

    public init(task: PlannedTask, day: Day, isDone: Bool) {
        self.task = task
        self.day = day
        self.isDone = isDone
    }

    public var id: OccurrenceKey { OccurrenceKey(taskID: task.id, day: day) }

    /// The task with this day as its date, ready to change and pass to `PlannerState.edit`.
    public var editable: PlannedTask {
        var task = self.task
        task.recurrence.firstDay = day
        return task
    }
}
