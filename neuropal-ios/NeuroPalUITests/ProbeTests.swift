import UIKit
import XCTest

/// One time: which events a tap makes, and what a heading looks like while it is read.
@MainActor
final class ProbeTests: XCTestCase {
    private func start(_ more: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPScreen", "reader"] + more
        app.launch()
        _ = app.buttons["Listen"].firstMatch.waitForExistence(timeout: 30)
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    private func events(_ app: XCUIApplication, _ what: String) {
        for t in app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'EV '")).allElementsBoundByIndex { print("A11Y-EV \(what): \(t.label)") }
        print("A11Y-EV \(what): controls \(app.buttons["Back to the library"].exists)")
    }

    func testTaps() {
        let app = start(["-NPDoc", "64f0c0ffee00000000000007"])
        for n in 1...3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            Thread.sleep(forTimeInterval: 0.3)
            print("A11Y-EV tap \(n) soon: controls \(app.buttons["Back to the library"].exists)")
            Thread.sleep(forTimeInterval: 2)
            events(app, "tap \(n)")
        }
    }

    func testAHeading() {
        let app = start(["-NPReadAloud", "1"])
        let end = Date().addingTimeInterval(55)
        var n = 0
        while Date() < end {
            let image = XCUIScreen.main.screenshot().image
            n += 1
            let size = CGSize(width: image.size.width / 2, height: image.size.height * 0.3)
            let small = UIGraphicsImageRenderer(size: size, format: { $0.scale = 1; return $0 }(UIGraphicsImageRendererFormat())).image { _ in
                image.draw(in: CGRect(x: 0, y: -image.size.height * 0.05, width: image.size.width / 2, height: image.size.height / 2))
            }
            print("A11Y-PNG \(n) \(Int(Date().timeIntervalSince1970 * 10) % 100000) \(small.jpegData(compressionQuality: 0.5)!.base64EncodedString())")
            Thread.sleep(forTimeInterval: 0.3)
        }
    }
}
