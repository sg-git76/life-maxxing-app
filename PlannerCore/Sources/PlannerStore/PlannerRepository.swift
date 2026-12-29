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
        return PlannerState(tasks: tasks, marks: marks, goals: try loadGoals())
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
            for goal in changes.savedGoals { try save(goal) }
            for id in changes.deletedGoalIDs { try deleteGoal(id) }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: Goals

    private func loadGoals() throws -> [Goal] {
        let media = try context.fetch(FetchDescriptor<SchemaV3.MediaRecord>())
        let proofs = Dictionary(
            try media.compactMap { record in try record.entryID.map { ($0, try record.value()) } },
            uniquingKeysWith: { _, last in last }
        )
        let whys = Dictionary(grouping: media.filter { $0.entryID == nil }, by: \.goalID)
        let entries = Dictionary(grouping: try context.fetch(FetchDescriptor<SchemaV3.ProgressRecord>()), by: \.goalID)
        let decisions = Dictionary(grouping: try context.fetch(FetchDescriptor<SchemaV4.DecisionRecord>()), by: \.goalID)

        return try context.fetch(FetchDescriptor<SchemaV3.GoalRecord>()).map { record in
            guard let horizon = GoalHorizon(rawValue: record.horizon),
                  let state = GoalState(rawValue: record.state) else {
                throw PlannerStoreError.unreadable("\(record.title), \(record.horizon) \(record.state)")
            }
            return Goal(
                id: record.goalID, title: record.title, unit: record.unit, horizon: horizon,
                startDate: record.startDate, startValue: record.startValue,
                originalTarget: record.originalTarget, target: record.target, deadline: record.deadline,
                baselineDate: record.baselineDate, baselineValue: record.baselineValue, state: state,
                entries: (entries[record.goalID] ?? []).map {
                    ProgressEntry(id: $0.entryID, date: $0.date, total: $0.total, note: $0.note, proof: proofs[$0.entryID])
                },
                whys: try (whys[record.goalID] ?? []).map { try $0.value() },
                decisions: try (decisions[record.goalID] ?? []).map { try $0.value() }
            )
        }
    }

    /// Entries, decisions and media never change once saved, so only new and removed ones are written.
    private func save(_ goal: Goal) throws {
        let record: SchemaV3.GoalRecord
        if let existing = try goalRecord(goal.id) {
            record = existing
        } else {
            record = SchemaV3.GoalRecord(goalID: goal.id)
            context.insert(record)
        }
        record.update(from: goal)

        let oldEntries = try entryRecords(of: goal.id)
        let entryIDs = Set(goal.entries.map(\.id))
        for old in oldEntries where !entryIDs.contains(old.entryID) { context.delete(old) }
        let oldEntryIDs = Set(oldEntries.map(\.entryID))
        for entry in goal.entries where !oldEntryIDs.contains(entry.id) {
            context.insert(SchemaV3.ProgressRecord(
                entryID: entry.id, goalID: goal.id, date: entry.date, total: entry.total, note: entry.note
            ))
        }

        let oldDecisions = try decisionRecords(of: goal.id)
        let decisionIDs = Set(goal.decisions.map(\.id))
        for old in oldDecisions where !decisionIDs.contains(old.decisionID) { context.delete(old) }
        let oldDecisionIDs = Set(oldDecisions.map(\.decisionID))
        for decision in goal.decisions where !oldDecisionIDs.contains(decision.id) {
            context.insert(SchemaV4.DecisionRecord(
                decisionID: decision.id, goalID: goal.id, date: decision.date, choice: decision.choice.rawValue,
                note: decision.note, oldTarget: decision.oldTarget, newTarget: decision.newTarget,
                daysBehind: decision.daysBehind
            ))
        }

        let oldMedia = try mediaRecords(of: goal.id)
        let mediaIDs = Set(goal.media.map(\.id))
        for old in oldMedia where !mediaIDs.contains(old.mediaID) { context.delete(old) }
        let oldMediaIDs = Set(oldMedia.map(\.mediaID))
        func insert(_ item: MediaItem, entryID: UUID?) {
            guard !oldMediaIDs.contains(item.id) else { return }
            context.insert(SchemaV3.MediaRecord(
                mediaID: item.id, goalID: goal.id, entryID: entryID, fileName: item.fileName,
                kind: item.kind.rawValue, addedAt: item.addedAt, seconds: item.seconds, byteCount: item.byteCount
            ))
        }
        for why in goal.whys { insert(why, entryID: nil) }
        for entry in goal.entries {
            if let proof = entry.proof { insert(proof, entryID: entry.id) }
        }
    }

    private func deleteGoal(_ id: UUID) throws {
        if let record = try goalRecord(id) { context.delete(record) }
        for entry in try entryRecords(of: id) { context.delete(entry) }
        for media in try mediaRecords(of: id) { context.delete(media) }
        for decision in try decisionRecords(of: id) { context.delete(decision) }
    }

    private func goalRecord(_ id: UUID) throws -> SchemaV3.GoalRecord? {
        try context.fetch(FetchDescriptor<SchemaV3.GoalRecord>(predicate: #Predicate { $0.goalID == id })).first
    }

    private func entryRecords(of id: UUID) throws -> [SchemaV3.ProgressRecord] {
        try context.fetch(FetchDescriptor<SchemaV3.ProgressRecord>(predicate: #Predicate { $0.goalID == id }))
    }

    private func mediaRecords(of id: UUID) throws -> [SchemaV3.MediaRecord] {
        try context.fetch(FetchDescriptor<SchemaV3.MediaRecord>(predicate: #Predicate { $0.goalID == id }))
    }

    private func decisionRecords(of id: UUID) throws -> [SchemaV4.DecisionRecord] {
        try context.fetch(FetchDescriptor<SchemaV4.DecisionRecord>(predicate: #Predicate { $0.goalID == id }))
    }

    // MARK: Tasks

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

private extension SchemaV3.GoalRecord {
    func update(from goal: Goal) {
        title = goal.title
        unit = goal.unit
        horizon = goal.horizon.rawValue
        startDate = goal.startDate
        startValue = goal.startValue
        originalTarget = goal.originalTarget
        target = goal.target
        deadline = goal.deadline
        baselineDate = goal.baselineDate
        baselineValue = goal.baselineValue
        state = goal.state.rawValue
    }
}

private extension SchemaV4.DecisionRecord {
    func value() throws -> GoalDecision {
        guard let choice = RescueChoice(rawValue: self.choice) else {
            throw PlannerStoreError.unreadable("A decision to \(self.choice)")
        }
        return GoalDecision(
            id: decisionID, date: date, choice: choice, note: note,
            oldTarget: oldTarget, newTarget: newTarget, daysBehind: daysBehind
        )
    }
}

private extension SchemaV3.MediaRecord {
    func value() throws -> MediaItem {
        guard let kind = MediaKind(rawValue: self.kind) else {
            throw PlannerStoreError.unreadable("\(fileName) \(self.kind)")
        }
        return MediaItem(
            id: mediaID, fileName: fileName, kind: kind, addedAt: addedAt, seconds: seconds, byteCount: byteCount
        )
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
