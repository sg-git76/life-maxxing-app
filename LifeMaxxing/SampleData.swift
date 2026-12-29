#if DEBUG
import Foundation
import PlannerCore
import PlannerStore
import SwiftData

/// A known day for the interface tests. Never touches the real store.
@MainActor
enum SampleData {
    static func model(container: ModelContainer) throws -> PlannerModel {
        let clock = LocalClock(timeZone: .current)
        let today = clock.day(of: Date())
        func task(_ title: String, _ color: Int, _ start: Int, _ length: Int, _ rule: RepeatRule = .never) -> PlannedTask {
            PlannedTask(
                title: title, colorIndex: color,
                recurrence: Recurrence(firstDay: rule == .never ? today : today.adding(-14), rule: rule),
                startMinute: start, durationMinutes: length, leadMinutes: 10
            )
        }
        let state = PlannerState(tasks: [
            task("Plan the day", 3, 525, 15, .daily),
            task("Deep work", 0, 600, 120, .daily),
            task("Dentist", 1, 780, 60),
            task("Call Mum", 4, 810, 30),
            task("Gym", 2, 960, 60, .weekly(on: [today.weekday, today.weekday.adding(3)])),
        ])
        let repository = PlannerRepository(container: container)
        try repository.apply(PlannerChanges(from: PlannerState(), to: state))
        return try PlannerModel(repository: repository, fixedNow: clock.date(today, minute: 570))
    }
}
#endif
