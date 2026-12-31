import Foundation

public enum EditScope: CaseIterable, Sendable {
    case onlyThisDay, thisAndFollowing, all
}

/// Every goal and task, plus the days that differ from their repeat rule.
/// A plain value, so undo is simply going back to the previous one.
public struct PlannerState: Equatable, Sendable {
    public private(set) var tasks: [UUID: PlannedTask]
    public private(set) var marks: [OccurrenceKey: OccurrenceMark]
    public private(set) var goals: [UUID: Goal]

    public init(
        tasks: [PlannedTask] = [], marks: [OccurrenceKey: OccurrenceMark] = [:], goals: [Goal] = []
    ) {
        self.tasks = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.marks = marks
        self.goals = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// Every photo and video in use.
    public var media: Set<MediaItem> { Set(goals.values.flatMap(\.media)) }

    /// Adds the goal, or replaces the one with the same id.
    public mutating func save(_ goal: Goal) {
        goals[goal.id] = goal
    }

    public mutating func deleteGoal(_ id: Goal.ID) {
        goals[id] = nil
    }

    public mutating func removeMedia(_ ids: Set<MediaItem.ID>) {
        for id in goals.keys { goals[id]?.removeMedia(ids) }
    }

    /// Earliest first. Longer tasks come first when two start together.
    public func occurrences(on day: Day) -> [PlannedOccurrence] {
        tasks.values.compactMap { task -> PlannedOccurrence? in
            guard RecurrenceEngine.occurs(task.recurrence, on: day) else { return nil }
            let mark = marks[OccurrenceKey(taskID: task.id, day: day)]
            return mark == .skipped ? nil : PlannedOccurrence(task: task, day: day, isDone: mark == .done)
        }
        .sorted {
            ($0.task.startMinute, -$0.task.durationMinutes, $0.task.id.uuidString)
                < ($1.task.startMinute, -$1.task.durationMinutes, $1.task.id.uuidString)
        }
    }

    public mutating func add(_ task: PlannedTask) {
        tasks[task.id] = Self.tidied(task)
    }

    public mutating func setDone(_ isDone: Bool, for key: OccurrenceKey) {
        guard marks[key] != .skipped else { return }
        marks[key] = isDone ? .done : nil
    }

    /// `edited.recurrence.firstDay` is the new date of the occurrence that was on `day`.
    /// The scope only matters for a repeating task.
    public mutating func edit(
        _ edited: PlannedTask, on day: Day, scope: EditScope, newID: UUID = UUID()
    ) {
        guard let original = tasks[edited.id] else { return }
        let key = OccurrenceKey(taskID: original.id, day: day)
        let newDay = edited.recurrence.firstDay
        let shift = newDay.number - day.number
        var series = Self.tidied(edited)

        if !original.repeats {
            tasks[original.id] = series
            keepOnlyDoneMark(from: key, on: newDay)
            return
        }

        if scope == .onlyThisDay {
            series.id = newID
            series.recurrence = Recurrence(firstDay: newDay, rule: .never)
            series.detachedFromID = original.id
            tasks[newID] = series
            if marks[key] == .done { marks[OccurrenceKey(taskID: newID, day: newDay)] = .done }
            marks[key] = .skipped
            return
        }

        // Moving a Monday to Tuesday moves the whole weekly pattern, along with its history.
        var markShift = 0
        if case .weekly(let weekdays) = original.recurrence.rule, series.recurrence.rule == original.recurrence.rule {
            series.recurrence.rule = .weekly(on: Set(weekdays.map { $0.adding(shift) }))
            markShift = shift
        }
        if series.repeats, edited.recurrence.lastDay == original.recurrence.lastDay {
            series.recurrence.lastDay = original.recurrence.lastDay?.adding(shift)
        }

        if scope == .all || !occursBefore(day, original) {
            tasks[original.id] = series
            if series.repeats {
                tasks[original.id]?.recurrence.firstDay = original.recurrence.firstDay.adding(shift)
                moveMarks(from: original.id, to: original.id, onOrAfter: nil, by: markShift)
            } else {
                keepOnlyDoneMark(from: key, on: newDay)
            }
        } else {
            series.id = newID
            series.detachedFromID = nil
            tasks[newID] = series
            tasks[original.id]?.recurrence.lastDay = day.adding(-1)
            moveMarks(from: original.id, to: newID, onOrAfter: day, by: markShift)
        }
    }

    public mutating func delete(_ id: UUID, on day: Day, scope: EditScope) {
        guard let task = tasks[id] else { return }
        if task.repeats, scope == .onlyThisDay {
            marks[OccurrenceKey(taskID: id, day: day)] = .skipped
        } else if task.repeats, scope == .thisAndFollowing, occursBefore(day, task) {
            tasks[id]?.recurrence.lastDay = day.adding(-1)
            marks = marks.filter { $0.key.taskID != id || $0.key.day < day }
        } else {
            tasks[id] = nil
            marks = marks.filter { $0.key.taskID != id }
        }
    }

    private static func tidied(_ task: PlannedTask) -> PlannedTask {
        var task = task
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !task.repeats { task.recurrence.lastDay = nil }
        return task
    }

    private func occursBefore(_ day: Day, _ task: PlannedTask) -> Bool {
        guard let first = RecurrenceEngine.firstDay(for: task.recurrence, onOrAfter: task.recurrence.firstDay) else {
            return false
        }
        return first < day
    }

    /// For a task that now happens once: its other days no longer exist.
    private mutating func keepOnlyDoneMark(from key: OccurrenceKey, on newDay: Day) {
        let wasDone = marks[key] == .done
        marks = marks.filter { $0.key.taskID != key.taskID }
        if wasDone { marks[OccurrenceKey(taskID: key.taskID, day: newDay)] = .done }
    }

    private mutating func moveMarks(from old: UUID, to new: UUID, onOrAfter day: Day?, by shift: Int) {
        guard old != new || shift != 0 else { return }
        let moving = marks.filter { $0.key.taskID == old && (day == nil || $0.key.day >= day!) }
        for key in moving.keys { marks[key] = nil }
        for (key, mark) in moving {
            marks[OccurrenceKey(taskID: new, day: key.day.adding(shift))] = mark
        }
    }
}

/// What has to be written to go from one state to another.
public struct PlannerChanges: Equatable, Sendable {
    public var savedTasks: [PlannedTask] = []
    public var deletedTaskIDs: [UUID] = []
    public var savedMarks: [OccurrenceKey: OccurrenceMark] = [:]
    public var deletedMarks: [OccurrenceKey] = []
    public var savedGoals: [Goal] = []
    public var deletedGoalIDs: [UUID] = []

    public var isEmpty: Bool { self == PlannerChanges() }

    public init() {}

    public init(from old: PlannerState, to new: PlannerState) {
        savedTasks = new.tasks.values.filter { old.tasks[$0.id] != $0 }
        deletedTaskIDs = old.tasks.keys.filter { new.tasks[$0] == nil }
        savedMarks = new.marks.filter { old.marks[$0.key] != $0.value }
        deletedMarks = old.marks.keys.filter { new.marks[$0] == nil }
        savedGoals = new.goals.values.filter { old.goals[$0.id] != $0 }
        deletedGoalIDs = old.goals.keys.filter { new.goals[$0] == nil }
    }
}
