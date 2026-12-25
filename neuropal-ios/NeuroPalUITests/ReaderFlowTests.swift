import UIKit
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
        wait("nothing to read", 30) { status(app).exists && page(app) > 0 }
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

    /// The beginning of a paragraph that stands on this page as a whole (the
    /// first one, or the last): there is a word for sure.
    private func aWord(_ app: XCUIApplication, last: Bool = false) throws -> XCUICoordinate {
        var found: [CGRect] = []
        func look(_ e: any XCUIElementSnapshot) {
            if e.elementType == .staticText, e.frame.height > 60, app.frame.contains(e.frame) { found.append(e.frame) }
            e.children.forEach(look)
        }
        // The page tells what is on it a moment after it shows it.
        let end = Date().addingTimeInterval(12)
        repeat {
            look(try app.webViews.firstMatch.snapshot())
            if found.isEmpty { Thread.sleep(forTimeInterval: 0.5) }
        } while found.isEmpty && Date() < end
        let paragraph = try XCTUnwrap(last ? found.last : found.first, "no paragraph on this page")
        return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: paragraph.minX + paragraph.width * 0.3, dy: paragraph.minY + 12))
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
        XCTAssertTrue(app.buttons["Contents"].waitForExistence(timeout: 5))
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

    func testAWordCanBeHighlightedAndTheHighlightUndone() throws {
        let app = open()
        let word = try aWord(app)
        word.press(forDuration: 0.9)
        let yellow = app.buttons["Highlight in yellow"]
        XCTAssertTrue(yellow.waitForExistence(timeout: 5), "press and hold selects")
        XCTAssertGreaterThan(abs(yellow.frame.midY - word.screenPoint.y), 30, "the bar isn't on the word")
        yellow.tap()
        XCTAssertTrue(yellow.waitForNonExistence(timeout: 5))
        word.tap()
        let remove = app.buttons["Remove the highlight"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "a tap on it opens its bar")
        remove.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        word.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "it is there again")
    }

    func testWhileListeningATapCallsTheControlsAndTheVoiceStops() throws {
        let app = open(nil, ["-NPReadAloud", "1"])
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        let word = try aWord(app)
        word.tap()
        XCTAssertTrue(app.buttons["Contents"].waitForExistence(timeout: 5), "one tap calls the controls, also on a word")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["Contents"].exists, "and they stay")
        word.tap()
        XCTAssertTrue(app.buttons["Contents"].waitForNonExistence(timeout: 5))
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

    /// Two taps send the voice to a word. From there to the end of the page one
    /// word is lit, always, also in a heading; nothing stays lit behind it.
    func testTheVoiceGoesToAWordAndThePageShowsWhereItIs() throws {
        let app = open(nil, ["-NPReadAloud", "1"])
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        let button = pause.frame
        let first = page(app)
        let word = try aWord(app, last: true)
        word.doubleTap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["Contents"].exists, "two taps aren't one")
        var lit: [[ClosedRange<Int>]] = []
        let end = Date().addingTimeInterval(90)
        while page(app) == first, Date() < end {
            let picture = try Picture(XCUIScreen.main.screenshot().image)
            lit.append(picture.bands(of: picture[Int(button.minX) + 10, Int(button.midY)], above: Int(button.minY) - 60))
        }
        print("A11Y-FLOW lit: \(lit)")
        XCTAssertLessThan(abs(Double(lit.first?.first?.lowerBound ?? 0) - word.screenPoint.y), 60, "the voice went to the word")
        XCTAssertGreaterThan(page(app), first, "the page follows the voice")
        // (while the page turns there may be none)
        XCTAssertLessThanOrEqual(lit.filter(\.isEmpty).count, 1, "a word is lit")
        XCTAssertTrue(lit.allSatisfy { $0.count <= 1 }, "only the spoken word is lit")
    }
}

/// The screen, one dot a point.
private struct Picture {
    let width: Int, height: Int
    private let dots: [UInt8]

    init(_ image: UIImage) throws {
        let (w, h) = (Int(image.size.width), Int(image.size.height))
        let picture = try XCTUnwrap(image.cgImage)
        var dots = [UInt8](repeating: 0, count: w * h * 4)
        try dots.withUnsafeMutableBytes {
            let context = try XCTUnwrap(CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.interpolationQuality = .none
            context.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        (width, height, self.dots) = (w, h, dots)
    }

    subscript(x: Int, y: Int) -> [Int] { (0..<3).map { Int(dots[(y * width + x) * 4 + $0]) } }

    /// The bands of rows in which this colour fills more than a hair's breadth.
    func bands(of color: [Int], above bottom: Int) -> [ClosedRange<Int>] {
        var bands: [ClosedRange<Int>] = []
        for y in 0..<min(bottom, height) {
            var filled = 0
            for i in stride(from: y * width * 4, to: (y + 1) * width * 4, by: 4)
            where abs(Int(dots[i]) - color[0]) < 12 && abs(Int(dots[i + 1]) - color[1]) < 12 && abs(Int(dots[i + 2]) - color[2]) < 12 { filled += 1 }
            guard filled > 8 else { continue }
            if let last = bands.last, y - last.upperBound < 20 { bands[bands.count - 1] = last.lowerBound...y } else { bands.append(y...y) }
        }
        return bands
    }
}
