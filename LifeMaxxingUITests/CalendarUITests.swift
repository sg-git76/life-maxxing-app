import XCTest

/// Runs on sample data where it is always 9:30. The day grid is one point per minute.
@MainActor
final class CalendarUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-sampleData", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(task("Dentist").waitForExistence(timeout: 20))
    }

    private func task(_ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "task.\(title)").firstMatch
    }

    /// Apple puts a narrow space before AM and PM.
    private func label(_ element: XCUIElement) -> String {
        element.label.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    private func assertLabel(_ title: String, contains text: String, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if task(title).exists, label(task(title)).contains(text) { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        let found = task(title).exists ? label(task(title)) : "nothing"
        XCTFail("Expected \(title) to contain \"\(text)\", found \"\(found)\"", line: line)
    }

    /// Holds a point in the task, then drags it.
    private func drag(_ title: String, fromHeight y: CGFloat, dx: CGFloat = 0, dy: CGFloat) {
        let start = task(title).coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)),
            withVelocity: .slow, thenHoldForDuration: 0.2
        )
    }

    private func screenshot(_ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOTS"] else { return }
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    func testCreateEditAndDelete() throws {
        app.buttons["New task"].tap()
        let title = app.textFields["editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Give the task a name."].waitForExistence(timeout: 3))
        title.tap()
        title.typeText("Water plants")
        try screenshot("editor")
        app.buttons["Save"].tap()
        assertLabel("Water plants", contains: "9:00 AM to 10:00 AM")

        task("Water plants").tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(" twice")
        app.buttons["Save"].tap()
        XCTAssertTrue(task("Water plants twice").waitForExistence(timeout: 5))

        task("Water plants twice").tap()
        let delete = app.buttons["Delete task"]
        for _ in 0..<4 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        XCTAssertTrue(task("Water plants twice").waitForNonExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssertTrue(task("Water plants twice").waitForExistence(timeout: 5))
    }

    func testTapOnEmptySlotStartsATaskThere() {
        // One hour below the top of Dentist (1 PM) plus a little: 2:30 PM is empty.
        task("Dentist").coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: 95)).tap()
        let title = app.textFields["editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Nap")
        app.buttons["Save"].tap()
        assertLabel("Nap", contains: "2:30 PM to 3:30 PM")
    }

    func testFinish() throws {
        app.buttons["Mark done: Dentist"].tap()
        assertLabel("Dentist", contains: "done")
        try screenshot("day")
        app.buttons["Mark not done: Dentist"].tap()
        XCTAssertTrue(app.buttons["Mark done: Dentist"].waitForExistence(timeout: 5))
    }

    func testDragMovesAndUndoRestores() {
        drag("Dentist", fromHeight: 0.3, dy: 60)
        assertLabel("Dentist", contains: "2:00 PM to 3:00 PM")
        app.buttons["Undo"].tap()
        assertLabel("Dentist", contains: "1:00 PM to 2:00 PM")
    }

    func testDragLowerEdgeResizes() {
        drag("Dentist", fromHeight: 0.93, dy: 30)
        assertLabel("Dentist", contains: "1:00 PM to 2:30 PM")
    }

    func testSwipeScrollsInsteadOfDragging() {
        let before = task("Dentist").frame.minY
        app.swipeUp()
        XCTAssertLessThan(task("Dentist").frame.minY, before - 50)
        assertLabel("Dentist", contains: "1:00 PM to 2:00 PM")
    }

    func testMovingOnlyOneDayOfARepeatingTask() throws {
        drag("Deep work", fromHeight: 0.4, dy: -60)
        XCTAssertTrue(app.buttons["Only this day"].waitForExistence(timeout: 5))
        try screenshot("scope")
        app.buttons["Only this day"].tap()
        assertLabel("Deep work", contains: "9:00 AM to 11:00 AM")
        app.buttons["Next day"].tap()
        assertLabel("Deep work", contains: "10:00 AM to 12:00 PM, repeats")
    }

    func testChangingThisAndFollowing() {
        app.buttons["Next day"].tap()
        assertLabel("Deep work", contains: "10:00 AM")
        drag("Deep work", fromHeight: 0.4, dy: 60)
        app.buttons["This and following days"].tap()
        assertLabel("Deep work", contains: "11:00 AM to 1:00 PM")
        app.buttons["Next day"].tap()
        assertLabel("Deep work", contains: "11:00 AM to 1:00 PM")
        app.buttons["Today"].tap()
        assertLabel("Deep work", contains: "10:00 AM to 12:00 PM")
    }

    func testMakeATaskRepeat() {
        app.buttons["New task"].tap()
        let title = app.textFields["editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Stretch\n")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Repeats'")).firstMatch.tap()
        app.buttons["Every day"].tap()
        app.buttons["Save"].tap()
        assertLabel("Stretch", contains: "repeats")
        app.buttons["Next day"].tap()
        assertLabel("Stretch", contains: "9:00 AM to 10:00 AM, repeats")
    }

    func testWeekViewMovesATaskToAnotherDay() throws {
        app.buttons["Week"].tap()
        XCTAssertTrue(task("Dentist").waitForExistence(timeout: 5))
        try screenshot("week")
        let column = (app.windows.firstMatch.frame.width - 48) / 7
        let isLastColumn = task("Dentist").frame.minX > 48 + column * 5.5
        let before = label(task("Dentist"))
        drag("Dentist", fromHeight: 0.3, dx: isLastColumn ? -column : column, dy: 0)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        XCTAssertNotEqual(label(task("Dentist")), before)
        XCTAssertTrue(label(task("Dentist")).contains("1:00 PM to 2:00 PM"))
    }

    func testDarkAppearance() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        XCTAssertTrue(task("Dentist").waitForExistence(timeout: 5))
        try screenshot("day-dark")
    }
}
