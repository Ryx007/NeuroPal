import XCTest

/// One time: what the reader and the library tell VoiceOver.
@MainActor
final class ReaderTreeTests: XCTestCase {
    func testTrees() {
        let reader = ["-NPScreen", "reader"]
        let screens: [(String, [String])] = [
            ("library", ["-NPScreen", "library"]),
            ("library-list", ["-NPScreen", "library", "-NPLibraryView", "list"]),
            ("reader", reader),
            ("reader-listening", reader + ["-NPReadAloud", "1"]),
            ("reader-controls", reader + ["-NPReaderShow", "skim"]),
            ("reader-select", reader + ["-NPReaderShow", "hold:60,440,250,472"]),
            ("reader-display", reader + ["-NPReaderShow", "display"]),
            ("reader-contents", reader + ["-NPReaderShow", "contents"]),
            ("reader-goTo", reader + ["-NPReaderShow", "goTo"]),
            ("epub", reader + ["-NPDoc", "64f0c0ffee00000000000002"]),
            ("ask", ["-NPScreen", "ask"]),
        ]
        for (name, arguments) in screens {
            let app = XCUIApplication()
            app.launchArguments = ["-NPMock", "1"] + arguments
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 15)
            Thread.sleep(forTimeInterval: 5)
            print("A11Y-TREE-BEGIN \(name)\n\(app.debugDescription)\nA11Y-TREE-END \(name)")
            app.terminate()
        }
    }
}
