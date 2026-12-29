import Foundation
import PlannerCore
import SwiftData

public enum PlannerStoreError: LocalizedError {
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let record): return "A saved record could not be read: \(record)"
        }
    }
}

/// Reads and writes the planner. The rest of the app sees only plain values.
@MainActor
public final class PlannerRepository {
    private let context: ModelContext

    public init(container: ModelContainer) {
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    public func load() throws -> PlannerState {
        let tasks = try context.fetch(FetchDescriptor<SchemaV2.PlannerTask>()).map { try $0.value() }
        var marks: [OccurrenceKey: OccurrenceMark] = [:]
        for record in try context.fetch(FetchDescriptor<SchemaV2.TaskOccurrence>()) {
            guard let day = Day(key: record.day), let mark = OccurrenceMark(rawValue: record.mark) else {
                throw PlannerStoreError.unreadable("\(record.key) \(record.mark)")
            }
            marks[OccurrenceKey(taskID: record.taskID, day: day)] = mark
        }
        return PlannerState(tasks: tasks, marks: marks)
    }

    /// Saves everything or nothing.
    public func apply(_ changes: PlannerChanges) throws {
        do {
            for task in changes.savedTasks {
                let record = try taskRecord(task.id) ?? inserted(SchemaV2.PlannerTask(taskID: task.id))
                record.update(from: task)
            }
            for id in changes.deletedTaskIDs {
                if let record = try taskRecord(id) { context.delete(record) }
            }
            for (key, mark) in changes.savedMarks {
                if let record = try markRecord(key) {
                    record.mark = mark.rawValue
                } else {
                    context.insert(SchemaV2.TaskOccurrence(
                        key: key.storageKey, taskID: key.taskID, day: key.day.key, mark: mark.rawValue
                    ))
                }
            }
            for key in changes.deletedMarks {
                if let record = try markRecord(key) { context.delete(record) }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func inserted(_ record: SchemaV2.PlannerTask) -> SchemaV2.PlannerTask {
        context.insert(record)
        return record
    }

    private func taskRecord(_ id: UUID) throws -> SchemaV2.PlannerTask? {
        try context.fetch(FetchDescriptor<SchemaV2.PlannerTask>(predicate: #Predicate { $0.taskID == id })).first
    }

    private func markRecord(_ key: OccurrenceKey) throws -> SchemaV2.TaskOccurrence? {
        let storageKey = key.storageKey
        return try context.fetch(
            FetchDescriptor<SchemaV2.TaskOccurrence>(predicate: #Predicate { $0.key == storageKey })
        ).first
    }
}

private extension OccurrenceKey {
    var storageKey: String { "\(taskID.uuidString)|\(day.key)" }
}

private extension SchemaV2.PlannerTask {
    func update(from task: PlannedTask) {
        title = task.title
        notes = task.notes
        colorIndex = task.colorIndex
        firstDay = task.recurrence.firstDay.key
        lastDay = task.recurrence.lastDay?.key
        startMinute = task.startMinute
        durationMinutes = task.durationMinutes
        leadMinutes = task.leadMinutes
        detachedFromID = task.detachedFromID
        weekdayBits = 0
        switch task.recurrence.rule {
        case .never: repeatKind = "never"
        case .daily: repeatKind = "daily"
        case .weekdays: repeatKind = "weekdays"
        case .weekly(let weekdays):
            repeatKind = "weekly"
            weekdayBits = weekdays.reduce(0) { $0 | 1 << $1.rawValue }
        }
    }

    func value() throws -> PlannedTask {
        let rule: RepeatRule
        switch repeatKind {
        case "never": rule = .never
        case "daily": rule = .daily
        case "weekdays": rule = .weekdays
        case "weekly": rule = .weekly(on: Set(Weekday.allCases.filter { weekdayBits & 1 << $0.rawValue != 0 }))
        default: throw PlannerStoreError.unreadable("\(title), repeats \(repeatKind)")
        }
        let last = lastDay.flatMap(Day.init(key:))
        guard let first = Day(key: firstDay), (lastDay == nil) == (last == nil) else {
            throw PlannerStoreError.unreadable("\(title), \(firstDay) to \(lastDay ?? "no end")")
        }
        return PlannedTask(
            id: taskID, title: title, notes: notes, colorIndex: colorIndex,
            recurrence: Recurrence(firstDay: first, rule: rule, lastDay: last),
            startMinute: startMinute, durationMinutes: durationMinutes,
            leadMinutes: leadMinutes, detachedFromID: detachedFromID
        )
    }
}
