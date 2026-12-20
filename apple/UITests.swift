import XCTest

final class ChecklistUITests: XCTestCase {
    @MainActor func testCaptureToggleRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let input = app.textFields["capture"]
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        let name = "Review project notes"
        let row = app.buttons[name]
        XCTAssertTrue(app.staticTexts["On this device · New York time"].exists, "Use a local list")
        XCTAssertTrue(app.staticTexts["No tasks"].exists, "Use a fresh disposable simulator")

        func verify(_ value: String, _ checkpoint: String) {
            let status = NSPredicate(format: "value == %@", value)
            let match = expectation(for: status, evaluatedWith: row)
            wait(for: [match], timeout: 10)
            let capture = XCTAttachment(screenshot: app.screenshot())
            capture.name = checkpoint
            capture.lifetime = .keepAlways
            add(capture)
        }

        input.tap()
        input.typeText(name)
        app.buttons["Add task"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        verify("Open", "01-added")
        row.tap()
        verify("Done", "02-completed")
        app.buttons["List options"].tap()
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Theme'")).firstMatch
        if options.waitForExistence(timeout: 2) { options.tap() }
        let midnight = app.buttons["Midnight"]
        XCTAssertTrue(midnight.waitForExistence(timeout: 4))
        midnight.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let applied = expectation(for: NSPredicate(format: "value == 'Midnight'"), evaluatedWith: app.buttons["List options"])
        wait(for: [applied], timeout: 8)
        verify("Done", "03-after-relaunch")
        row.tap()
        verify("Open", "04-reopened")
    }
}
