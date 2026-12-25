import XCTest

/// The reader with real fingers, on the fixtures: turning, jumping and coming
/// back, highlighting, listening, turning the phone.
@MainActor
final class ReaderFlowTests: XCTestCase {
    private let long = "64f0c0ffee00000000000007"

    override func setUp() { continueAfterFailure = false }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func open(_ document: String? = nil, _ more: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPScreen", "reader"] + (document.map { ["-NPDoc", $0] } ?? []) + more
        app.launch()
        XCTAssertTrue(status(app).waitForExistence(timeout: 30), "nothing to read")
        return app
    }

    /// "Page 19 of 61, chapter 4: …"
    private func status(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Page '")).firstMatch
    }

    private func page(_ app: XCUIApplication) -> Int {
        Int(status(app).label.split(separator: " ")[1]) ?? -1
    }

    private func wait(_ what: String, _ seconds: Double = 8, _ test: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if test() { return }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail(what)
    }

    private func touch(_ app: XCUIApplication, _ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    func testPagesTurnAndTheControlsComeAndGo() {
        let app = open(long)
        let first = page(app)
        for _ in 0..<4 { touch(app, 0.95, 0.5).tap() }
        wait("a tap at the right edge turns") { page(app) > first }
        let there = page(app)
        for _ in 0..<6 { touch(app, 0.8, 0.5).press(forDuration: 0.02, thenDragTo: touch(app, 0.15, 0.5)) }
        wait("a swipe turns") { page(app) > there }
        XCTAssertFalse(app.buttons["Back to the library"].exists)
        touch(app, 0.5, 0.45).tap()
        XCTAssertTrue(app.buttons["Back to the library"].waitForExistence(timeout: 5), "a tap in the middle brings the controls")
        touch(app, 0.5, 0.45).tap()
        XCTAssertTrue(app.buttons["Back to the library"].waitForNonExistence(timeout: 5), "and another puts them away")
    }

    func testAJumpHasAWayBack() {
        let app = open(long)
        let before = page(app)
        touch(app, 0.5, 0.45).tap()
        app.buttons["Contents"].tap()
        let chapter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '6 Phase matching'")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 5))
        chapter.tap()
        wait("the chapter opens") { status(app).exists && page(app) > before }
        let back = app.buttons["Back to page \(before)"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        wait("and back again") { page(app) == before }
    }

    func testAWordCanBeHighlightedAndTheHighlightUndone() {
        let app = open()
        touch(app, 0.3, 0.52).press(forDuration: 0.9)
        let yellow = app.buttons["Highlight in yellow"]
        XCTAssertTrue(yellow.waitForExistence(timeout: 5), "press and hold selects")
        XCTAssertGreaterThan(abs(yellow.frame.midY - app.frame.height * 0.52), 30, "the bar isn't on the word")
        yellow.tap()
        XCTAssertTrue(yellow.waitForNonExistence(timeout: 5))
        touch(app, 0.3, 0.52).tap()
        let remove = app.buttons["Remove the highlight"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "a tap on it opens its bar")
        remove.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        touch(app, 0.3, 0.52).tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "it is there again")
    }

    func testListeningGoesOnFromATappedWordAndStops() {
        let app = open(long, ["-NPReadAloud", "1"])
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        // The first line of a paragraph: there is a word for sure.
        let paragraph = app.webViews.staticTexts.allElementsBoundByIndex.first { $0.frame.height > 60 && $0.isHittable }
        paragraph?.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        XCTAssertNotNil(paragraph, "no text")
        XCTAssertFalse(app.buttons["Back to the library"].waitForExistence(timeout: 1.5), "a tapped word is where the voice goes, not the way to the controls")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))
        app.buttons["Voice and more"].tap()
        let stop = app.buttons["Stop listening"]
        for _ in 0..<6 where !stop.isHittable { app.swipeUp() }
        stop.tap()
        XCTAssertTrue(app.buttons["Listen"].waitForExistence(timeout: 5))
    }

    func testTurningThePhoneKeepsThePlaceAndClosingKeepsItToo() {
        let app = open(long)
        for _ in 0..<5 { touch(app, 0.95, 0.5).tap(); Thread.sleep(forTimeInterval: 0.4) }
        let there = page(app)
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 2)
        XCTAssertLessThanOrEqual(abs(page(app) - there), 1, "lying down")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(page(app), there, "upright again")
        touch(app, 0.5, 0.45).tap()
        app.buttons["Back to the library"].tap()
        XCTAssertTrue(app.staticTexts["Continue reading"].waitForExistence(timeout: 8))
        app.buttons["Read"].firstMatch.tap()
        wait("opened again at the same page", 12) { status(app).exists && page(app) == there }
    }
}
