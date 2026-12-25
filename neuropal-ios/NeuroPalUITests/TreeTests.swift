import XCTest

/// One time: what every screen tells VoiceOver, in its order.
@MainActor
final class TreeTests: XCTestCase {
    func testTrees() {
        let pane = ["-NPScreen", "settings", "-NPSettingsPane"]
        let pal = ["-NPScreen", "pal", "-NPPalTool"]
        let screens: [(String, [String])] = [
            ("pal-talk", pal + ["talk", "-NPPalChat", "crisis"]),
            ("pal", ["-NPScreen", "pal"]),
            ("pal-steps", ["-NPScreen", "pal", "-NPPalTask", "write the intro of my thesis"]),
            ("anchor-form", ["-NPScreen", "home", "-NPHomeSheet", "editAnchor"]),
            ("settings-pal", pane + ["pal"]),
            ("account", pane + ["account"]),
            ("sign-in", ["-NPSignedOut", "1"]),
        ]
        for (name, arguments) in screens {
            let app = XCUIApplication()
            app.launchArguments = ["-NPMock", "1"] + arguments
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 15)
            Thread.sleep(forTimeInterval: 2)
            for n in 1...(name == "pal-talk" ? 3 : 1) {
                print("A11Y-TREE-BEGIN \(name)-\(n)\n\(app.debugDescription)\nA11Y-TREE-END \(name)-\(n)")
                Thread.sleep(forTimeInterval: 2)
            }
            app.terminate()
        }
    }
}
