import XCTest

final class ChecklistUITests: XCTestCase {
    @MainActor func testCaptureToggleRelaunch() {
        let app = XCUIApplication()
        app.launch()
        let input = app.textFields["capture"]
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        let name = "Test " + UUID().uuidString.prefix(5)
        input.tap()
        input.typeText(String(name))
        app.buttons["Add task"].tap()
        let row = app.buttons[String(name)]
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        row.tap()
        let saved = NSPredicate(format: "value == 'Done'")
        let done = expectation(for: saved, evaluatedWith: row)
        wait(for: [done], timeout: 6)
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(row.value as? String, "Done")
        row.tap()
    }
}
