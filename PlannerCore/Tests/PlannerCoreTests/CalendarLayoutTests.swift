import XCTest
@testable import PlannerCore

final class CalendarLayoutTests: XCTestCase {
    private let today = day("2026-12-29")

    private func task(_ start: Int, _ duration: Int) -> PlannedTask {
        PlannedTask(title: "Task", recurrence: Recurrence(firstDay: today, rule: .never),
                    startMinute: start, durationMinutes: duration)
    }

    /// Column and column count for each task, in start order.
    private func columns(_ spans: [(Int, Int)]) -> [[Int]] {
        let state = PlannerState(tasks: spans.map { task($0.0, $0.1) })
        return CalendarLayout.place(state.occurrences(on: today)).map { [$0.column, $0.columnCount] }
    }

    func testTasksThatDoNotOverlapUseFullWidth() {
        XCTAssertEqual(columns([(480, 60), (540, 60)]), [[0, 1], [0, 1]])
        XCTAssertEqual(columns([]), [])
    }

    func testOverlapsShareTheWidth() {
        XCTAssertEqual(columns([(480, 60), (510, 60)]), [[0, 2], [1, 2]])
    }

    func testAFreedColumnIsReused() {
        // The third starts when the second ends, while the first is still running.
        XCTAssertEqual(columns([(480, 180), (490, 30), (520, 30), (700, 30)]), [[0, 2], [1, 2], [1, 2], [0, 1]])
    }

    func testShortTasksLeaveRoomForTheirVisibleHeight() {
        XCTAssertEqual(columns([(480, 5), (490, 30)]), [[0, 2], [1, 2]])
    }

    func testDragging() {
        XCTAssertEqual(DragRules.movedStart(of: task(600, 60), by: 22), 615)
        XCTAssertEqual(DragRules.movedStart(of: task(600, 60), by: -7), 600)
        XCTAssertEqual(DragRules.movedStart(of: task(30, 60), by: -90), 0)
        XCTAssertEqual(DragRules.movedStart(of: task(1_300, 60), by: 300), 1_380)
        XCTAssertEqual(DragRules.resizedDuration(of: task(600, 60), by: 30), 90)
        XCTAssertEqual(DragRules.resizedDuration(of: task(600, 60), by: -90), 15)
        XCTAssertEqual(DragRules.resizedDuration(of: task(1_380, 30), by: 90), 60)
    }
}
