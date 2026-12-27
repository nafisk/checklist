import XCTest

final class ChecklistUITests: XCTestCase {
    @MainActor func testCaptureToggleRelaunch() throws {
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

        let menu = app.buttons["List options"]
        let system = try XCTUnwrap(menu.value as? String)
        XCTAssertTrue(["System (Dark)", "System (Light)"].contains(system))
        func chooseTheme(_ name: String, expected: String) {
            menu.tap()
            let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Theme'")).firstMatch
            if options.waitForExistence(timeout: 2) { options.tap() }
            let choice = app.buttons[name]
            XCTAssertTrue(choice.waitForExistence(timeout: 4))
            choice.tap()
            let applied = expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: menu)
            wait(for: [applied], timeout: 8)
        }

        input.tap()
        input.typeText(name)
        app.buttons["Add task"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        verify("Open", "01-added")
        row.tap()
        verify("Done", "02-completed")
        chooseTheme("Midnight", expected: "Midnight")
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let applied = expectation(for: NSPredicate(format: "value == 'Midnight'"), evaluatedWith: app.buttons["List options"])
        wait(for: [applied], timeout: 8)
        verify("Done", "03-after-relaunch")
        row.tap()
        verify("Open", "04-reopened")
        app.buttons["Break"].tap()
        app.buttons["Add break"].tap()
        XCTAssertTrue(app.staticTexts["Break"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["0 of 1 done"].exists)
        verify("Open", "05-break")
        if system == "System (Dark)" { chooseTheme("Daylight", expected: "Daylight") }
        chooseTheme("System", expected: system)
    }
}
