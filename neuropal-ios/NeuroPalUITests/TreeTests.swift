import XCTest

/// One time: what every screen tells VoiceOver, in its order.
@MainActor
final class TreeTests: XCTestCase {
    func testTrees() {
        let pane = ["-NPScreen", "settings", "-NPSettingsPane"]
        let pal = ["-NPScreen", "pal", "-NPPalTool"]
        let screens: [(String, [String])] = [
            ("home", ["-NPScreen", "home"]),
            ("home-red", ["-NPScreen", "home", "-NPCheckIn", "red"]),
            ("anchors", ["-NPScreen", "home", "-NPHomeSheet", "anchors"]),
            ("anchor-form", ["-NPScreen", "home", "-NPHomeSheet", "editAnchor"]),
            ("pal", ["-NPScreen", "pal"]),
            ("pal-steps", ["-NPScreen", "pal", "-NPPalTask", "write the intro of my thesis"]),
            ("pal-dump", pal + ["dump", "-NPPalDump", "1"]),
            ("pal-sit", pal + ["sit", "-NPSitMinutes", "25", "-NPSitReminder", "off"]),
            ("pal-sit-start", pal + ["sit"]),
            ("pal-talk", pal + ["talk", "-NPPalChat", "crisis"]),
            ("calm", ["-NPScreen", "calm"]),
            ("calm-breathing", ["-NPScreen", "calm", "-NPCalmStep", "3"]),
            ("calm-people", ["-NPScreen", "calm", "-NPCalmStep", "people"]),
            ("settings", ["-NPScreen", "settings"]),
            ("look", pane + ["look"]),
            ("settings-pal", pane + ["pal"]),
            ("settings-reading", pane + ["reading"]),
            ("settings-day", pane + ["day"]),
            ("account", pane + ["account"]),
            ("delete-account", pane + ["account", "-NPAccountSheet", "delete"]),
            ("widgets", ["-NPScreen", "widgets"]),
            ("sign-in", ["-NPSignedOut", "1"]),
        ]
        for (name, arguments) in screens {
            let app = XCUIApplication()
            app.launchArguments = ["-NPMock", "1"] + arguments
            app.launch()
            _ = app.wait(for: .runningForeground, timeout: 15)
            Thread.sleep(forTimeInterval: 2)
            print("A11Y-TREE-BEGIN \(name)\n\(app.debugDescription)\nA11Y-TREE-END \(name)")
            app.terminate()
        }
    }
}
