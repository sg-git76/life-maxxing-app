import PlannerCore
import XCTest
@testable import PlannerStore

final class BackupFileTests: XCTestCase {
    private var folder: URL!
    private var backup: URL { folder.appending(path: "test.lifemaxxing") }
    private var source: URL { folder.appending(path: "source") }
    private var target: URL { folder.appending(path: "target") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        for url in [folder!, source, target] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func makeState() -> PlannerState {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000.123456)
        let why = MediaItem(id: UUID(), fileName: "why.mov", kind: .video, addedAt: start, seconds: 3.21, byteCount: 0)
        var goal = Goal(
            title: "Run", unit: "km", horizon: .month, startValue: 0, target: 60,
            startDate: start, deadline: start.addingTimeInterval(86_400 * 30), why: why
        )
        goal.log(ProgressEntry(date: start.addingTimeInterval(60), total: 12.3, note: "Rain"))
        let day = Day(key: "2026-12-28")!
        let task = PlannedTask(
            title: "Gym", recurrence: Recurrence(firstDay: day, rule: .weekly(on: [.monday, .friday])),
            startMinute: 420, durationMinutes: 60, leadMinutes: 10
        )
        return PlannerState(tasks: [task], marks: [OccurrenceKey(taskID: task.id, day: day): .done], goals: [goal])
    }

    private func write(_ state: PlannerState, names: [String] = ["why.mov"]) throws -> Data {
        let video = Data((0..<2_500_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try video.write(to: source.appending(path: "why.mov"))
        let files = names.map { BackupManifest.File(name: $0, byteCount: video.count) }
        try BackupFile.write(
            BackupManifest(state: state, createdAt: Date(), files: files), mediaFolder: source, to: backup
        )
        return video
    }

    func testEverythingComesBack() throws {
        let state = makeState()
        let video = try write(state)
        let manifest = try BackupFile.read(from: backup, mediaTo: target)
        XCTAssertEqual(manifest.state, state)
        XCTAssertEqual(try Data(contentsOf: target.appending(path: "why.mov")), video)
    }

    func testDamageIsNoticed() throws {
        _ = try write(makeState())
        let good = try Data(contentsOf: backup)
        for position in [30, good.count / 2, good.count - 1] {
            var bad = good
            bad[position] ^= 1
            try bad.write(to: backup)
            XCTAssertThrowsError(try BackupFile.read(from: backup, mediaTo: target))
        }
        try good.dropLast(10).write(to: backup)
        XCTAssertThrowsError(try BackupFile.read(from: backup, mediaTo: target)) {
            XCTAssertEqual($0 as? BackupError, .damaged)
        }
        try Data("A shopping list that is long enough to be read as a backup file.".utf8).write(to: backup)
        XCTAssertThrowsError(try BackupFile.read(from: backup, mediaTo: target)) {
            XCTAssertEqual($0 as? BackupError, .notABackup)
        }
    }

    func testNamesCannotLeaveTheFolder() throws {
        _ = try write(makeState(), names: ["../source/why.mov"])
        XCTAssertThrowsError(try BackupFile.read(from: backup, mediaTo: target)) {
            XCTAssertEqual($0 as? BackupError, .damaged)
        }
    }
}
