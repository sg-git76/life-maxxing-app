import PlannerCore
import SwiftData
import XCTest
@testable import PlannerStore

@MainActor
final class PlannerRepositoryTests: XCTestCase {
    private var folder: URL!
    private var storeURL: URL { folder.appendingPathComponent("test.store") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: folder)
    }

    private let monday = Day(key: "2026-12-28")!

    func testEverythingComesBackAfterReopening() throws {
        let weekly = PlannedTask(
            title: "Gym", notes: "Legs", colorIndex: 3,
            recurrence: Recurrence(firstDay: monday, rule: .weekly(on: [.sunday, .saturday]), lastDay: monday.adding(60)),
            startMinute: 1_020, durationMinutes: 75, leadMinutes: 10, detachedFromID: UUID()
        )
        let others = [RepeatRule.never, .daily, .weekdays].map {
            PlannedTask(title: "Task", recurrence: Recurrence(firstDay: monday, rule: $0), startMinute: 0, durationMinutes: 5)
        }
        let state = PlannerState(tasks: others + [weekly], marks: [
            OccurrenceKey(taskID: weekly.id, day: monday.adding(5)): .done,
            OccurrenceKey(taskID: weekly.id, day: monday.adding(6)): .skipped,
        ])
        try PlannerRepository(container: PlannerContainer.open(at: storeURL))
            .apply(PlannerChanges(from: PlannerState(), to: state))
        XCTAssertEqual(try PlannerRepository(container: PlannerContainer.open(at: storeURL)).load(), state)
    }

    func testUndoRestoresTheOldState() throws {
        let repository = PlannerRepository(container: try PlannerContainer.open(at: storeURL))
        let task = PlannedTask(
            title: "Run", recurrence: Recurrence(firstDay: monday, rule: .daily), startMinute: 420, durationMinutes: 45
        )
        let old = PlannerState(tasks: [task], marks: [OccurrenceKey(taskID: task.id, day: monday): .done])
        try repository.apply(PlannerChanges(from: PlannerState(), to: old))
        var new = old
        new.delete(task.id, on: monday, scope: .all)
        try repository.apply(PlannerChanges(from: old, to: new))
        XCTAssertEqual(try repository.load(), PlannerState())
        try repository.apply(PlannerChanges(from: new, to: old))
        XCTAssertEqual(try repository.load(), old)
    }

    func testMilestoneZeroStoreKeepsItsNote() throws {
        do {
            let old = try ModelContainer(
                for: Schema(versionedSchema: SchemaV1.self),
                configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV1.self), url: storeURL)
            )
            let context = ModelContext(old)
            context.insert(ProofNote(text: "Still here", savedAt: Date(timeIntervalSince1970: 0)))
            try context.save()
        }
        let container = try PlannerContainer.open(at: storeURL)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<ProofNote>()).map(\.text), ["Still here"])
        XCTAssertEqual(try PlannerRepository(container: container).load(), PlannerState())
    }
}
