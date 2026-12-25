import XCTest

/// What someone writes isn't lost when its field goes away.
@MainActor
final class WritingTests: XCTestCase {
    func testAnotherFieldOrDoneKeepsANewName() throws {
        let app = start("home")
        app.buttons["Edit the minimum day"].tap()
        write(" far", in: app.textFields["Rename Walk"])
        write("Water the plants", in: app.textFields["New task"])
        XCTAssertTrue(app.textFields["Rename Walk far"].waitForExistence(timeout: 5), "the field was left")
        write(" now", in: app.textFields["Rename Take meds"])
        app.buttons["Done editing the minimum day"].tap()
        XCTAssertTrue(app.toggles["Take meds now"].waitForExistence(timeout: 5), "its field went away with Done")
        XCTAssertTrue(app.toggles["Water the plants"].exists, "and so did the new one's")
    }

    func testAHalfWrittenThoughtOutlivesTheSheet() throws {
        let app = start("pal", "-NPPalTool", "dump")
        write("half a thought", in: app.textFields["New line for the brain dump"])
        app.buttons["Close"].tap()
        app.buttons["Pal"].firstMatch.tap()
        app.buttons["Brain dump"].firstMatch.tap()
        let field = app.textFields["New line for the brain dump"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "half a thought")
    }

    /// Return saves it, the keyboard goes, and the way to the calming steps is there.
    func testAHeavyLineBringsTheCalmingSteps() throws {
        let app = start("pal", "-NPPalTool", "dump")
        let field = app.textFields["New line for the brain dump"]
        write("I don't want to be here anymore\n", in: field)
        XCTAssertTrue(app.buttons["Calming steps"].waitForExistence(timeout: 5))
        XCTAssertNotEqual(field.value(forKey: "hasKeyboardFocus") as? Bool, true)
    }

    private func start(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPStill", "1", "-NPScreen"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        return app
    }

    private func write(_ text: String, in field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText(text)
    }
}
