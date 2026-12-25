import UIKit
import XCTest

/// One time: the iPad turned for real, and its window made narrow.
@MainActor
final class TurnTests: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["NP_OUT"] ?? "/tmp/np-turn" }

    private func picture(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        do {
            try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: "\(out)/turn-\(name).png"))
        } catch { print("A11Y-ISSUE no picture \(name): \(error)") }
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func start(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPStill", "1"] + arguments
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 20)
        Thread.sleep(forTimeInterval: 3)
        return app
    }

    private func turned(_ name: String, _ arguments: [String]) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1)
        let app = start(arguments)
        picture("\(name)-1-upright")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 3)
        picture("\(name)-2-lying")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 3)
        picture("\(name)-3-back")
        app.terminate()
    }

    private func narrow(_ name: String, _ arguments: [String]) {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 1)
        let app = start(arguments)
        let corner = app.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -6, dy: -6))
        corner.press(forDuration: 0.4, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.9)))
        Thread.sleep(forTimeInterval: 3)
        picture("\(name)-narrow")
        let again = app.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -6, dy: -6))
        again.press(forDuration: 0.4, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.95)))
        Thread.sleep(forTimeInterval: 3)
        picture("\(name)-narrower")
        app.terminate()
    }

    func test1Settings() { turned("settings-a", ["-NPScreen", "settings", "-NPTry", "a"]) }
    func test2SettingsAgain() { turned("settings-b", ["-NPScreen", "settings", "-NPTry", "b"]) }
    func test3SettingsStacks() { turned("settings-c", ["-NPScreen", "settings", "-NPTry", "c"]) }
    func test4Home() { turned("home", ["-NPScreen", "home"]) }
    func test5Pal() { turned("pal", ["-NPScreen", "pal"]) }
    func test6NarrowHome() { narrow("home", ["-NPScreen", "home"]) }
    func test7NarrowSettings() { narrow("settings-a", ["-NPScreen", "settings", "-NPTry", "a"]) }
    func test8NarrowSettingsStacks() { narrow("settings-c", ["-NPScreen", "settings", "-NPTry", "c"]) }
}
