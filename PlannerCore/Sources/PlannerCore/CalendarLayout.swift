import Foundation

public struct PlacedOccurrence: Identifiable, Hashable, Sendable {
    public let occurrence: PlannedOccurrence
    public let column: Int
    public let columnCount: Int

    public var id: OccurrenceKey { occurrence.id }
}

/// Puts tasks that overlap side by side.
public enum CalendarLayout {
    /// Shorter tasks are drawn this tall, so they need this much room.
    public static let minimumVisibleMinutes = 20

    /// Expects occurrences sorted by start, as `PlannerState.occurrences(on:)` returns them.
    public static func place(_ occurrences: [PlannedOccurrence]) -> [PlacedOccurrence] {
        var result: [PlacedOccurrence] = []
        var group: [(occurrence: PlannedOccurrence, column: Int)] = []
        var columnEnds: [Int] = []

        func closeGroup() {
            result += group.map {
                PlacedOccurrence(occurrence: $0.occurrence, column: $0.column, columnCount: columnEnds.count)
            }
            group = []
            columnEnds = []
        }

        for occurrence in occurrences {
            let task = occurrence.task
            let end = task.startMinute + max(task.durationMinutes, minimumVisibleMinutes)
            if columnEnds.allSatisfy({ $0 <= task.startMinute }) { closeGroup() }
            if let free = columnEnds.firstIndex(where: { $0 <= task.startMinute }) {
                columnEnds[free] = end
                group.append((occurrence, free))
            } else {
                columnEnds.append(end)
                group.append((occurrence, columnEnds.count - 1))
            }
        }
        closeGroup()
        return result
    }
}

/// Dragging moves in 15-minute steps and never leaves the day.
public enum DragRules {
    public static let step = 15

    public static func movedStart(of task: PlannedTask, by minutes: Double) -> Int {
        max(0, min(task.startMinute + snapped(minutes), 1_440 - task.durationMinutes))
    }

    public static func resizedDuration(of task: PlannedTask, by minutes: Double) -> Int {
        min(max(step, task.durationMinutes + snapped(minutes)), 1_440 - task.startMinute)
    }

    private static func snapped(_ minutes: Double) -> Int {
        Int((minutes / Double(step)).rounded()) * step
    }
}
