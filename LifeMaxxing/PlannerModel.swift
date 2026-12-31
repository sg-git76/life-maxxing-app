import Foundation
import Observation
import PlannerCore
import PlannerStore

/// Holds the planner for the screens and saves every change.
@MainActor
@Observable
final class PlannerModel {
    struct Toast: Identifiable {
        let id = UUID()
        let text: String
        let previous: PlannerState
    }

    private(set) var state: PlannerState
    private(set) var now: Date
    private(set) var toast: Toast?
    var errorMessage: String?
    /// Set when a reminder is tapped. The calendar shows that day and clears it.
    var requestedDay: Day?
    /// Set when a goal alert is tapped. The Goals tab opens that goal and clears it.
    var requestedGoal: Goal.ID?
    /// Set when the backup reminder is tapped. Settings opens the backup page.
    var requestsBackup = false
    /// Called after every change. Does nothing for sample data.
    @ObservationIgnored var refreshReminders: () -> Void = {}

    private let repository: PlannerRepository
    private let fixedNow: Date?

    init(repository: PlannerRepository, fixedNow: Date? = nil) throws {
        self.repository = repository
        self.fixedNow = fixedNow
        now = fixedNow ?? Date()
        state = try repository.load()
    }

    /// Made fresh each time, so it follows the phone to a new time zone.
    var clock: LocalClock { LocalClock(timeZone: .current) }
    var today: Day { clock.day(of: now) }

    func updateNow() {
        if fixedNow == nil { now = Date() }
    }

    @discardableResult
    func add(_ task: PlannedTask) -> Bool {
        commit("Task added") { $0.add(task) }
    }

    @discardableResult
    func edit(_ task: PlannedTask, on day: Day, scope: EditScope) -> Bool {
        commit("Task updated") { $0.edit(task, on: day, scope: scope) }
    }

    @discardableResult
    func delete(_ occurrence: PlannedOccurrence, scope: EditScope) -> Bool {
        commit("Task deleted") { $0.delete(occurrence.task.id, on: occurrence.day, scope: scope) }
    }

    func toggleDone(_ occurrence: PlannedOccurrence) {
        commit(nil) { $0.setDone(!occurrence.isDone, for: occurrence.id) }
    }

    /// Does nothing if the task has been finished, moved or deleted since.
    func markDone(_ key: OccurrenceKey) {
        guard let occurrence = state.occurrences(on: key.day).first(where: { $0.id == key }),
              !occurrence.isDone else { return }
        toggleDone(occurrence)
    }

    // MARK: Goals

    @discardableResult
    func saveGoal(_ goal: Goal, message: String) -> Bool {
        commit(message) { $0.save(goal) }
    }

    /// Copies the photo or video in first, so a saved goal never points to a missing file.
    /// Returns what went wrong, or nil once everything is saved.
    func saveGoal(message: String, adding pending: PendingMedia?, make: (MediaItem?) -> Goal?) -> String? {
        do {
            let item = try pending.map { try MediaStore.keep($0, at: now) }
            guard let goal = make(item), saveGoal(goal, message: message) else {
                if let item { MediaStore.delete([item]) }
                defer { errorMessage = nil }
                return errorMessage ?? "Nothing was changed."
            }
            pending?.discard()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Behind or past their deadline, the most urgent first.
    var goalsNeedingDecision: [Goal] {
        state.goals.values.filter { $0.report(at: now).status.needsDecision }.sorted { $0.deadline < $1.deadline }
    }

    @discardableResult
    func deleteGoal(_ id: Goal.ID) -> Bool {
        commit("Goal deleted") { $0.deleteGoal(id) }
    }

    // MARK: Backup and storage

    /// Every file the planner or the Undo offer still needs.
    var mediaInUse: Set<MediaItem> { state.media.union(toast?.previous.media ?? []) }

    @discardableResult
    func removeMedia(_ ids: Set<MediaItem.ID>) -> Bool {
        commit("Removed") { $0.removeMedia(ids) }
    }

    /// Swaps in a restored planner. Its files are moved in first, so nothing points to a missing one.
    /// Returns what went wrong, or nil once everything is saved.
    func replaceEverything(with restored: PlannerState, mediaFolder: URL) -> String? {
        do {
            let added = try MediaStore.bringIn(restored.media, from: mediaFolder)
            guard commit("Backup restored", { $0 = restored }) else {
                MediaStore.delete(added)
                defer { errorMessage = nil }
                return errorMessage ?? "Nothing was changed."
            }
            return nil
        } catch {
            return "Nothing was changed. \(error.localizedDescription)"
        }
    }

    // MARK: Undo

    func undo() {
        guard let previous = toast?.previous else { return }
        commit(nil) { $0 = previous }
    }

    func dismissToast(_ id: Toast.ID) {
        guard let current = toast, current.id == id else { return }
        toast = nil
        deleteFiles(of: current.previous.media, keeping: state.media)
    }

    /// The screens only change once the save has worked.
    @discardableResult
    private func commit(_ message: String?, _ change: (inout PlannerState) -> Void) -> Bool {
        let old = state
        var new = old
        change(&new)
        let changes = PlannerChanges(from: old, to: new)
        guard !changes.isEmpty else { return true }
        do {
            try repository.apply(changes)
        } catch {
            errorMessage = "Nothing was changed. \(error.localizedDescription)"
            return false
        }
        state = new
        // Undo returns to the state before the latest change, so an older offer must go.
        // Files go too, once neither the planner nor the new offer needs them.
        deleteFiles(
            of: old.media.union(toast?.previous.media ?? []),
            keeping: message == nil ? new.media : new.media.union(old.media)
        )
        toast = message.map { Toast(text: $0, previous: old) }
        refreshReminders()
        return true
    }

    /// Compares by file name, because that is what would be lost.
    private func deleteFiles(of items: Set<MediaItem>, keeping kept: Set<MediaItem>) {
        let names = Set(kept.map(\.fileName))
        MediaStore.delete(items.filter { !names.contains($0.fileName) })
    }
}
