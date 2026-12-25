import UIKit
import XCTest

/// An iPad that is turned while it is in use:
/// `NP_ONLY_TESTING=NeuroPalUITests/TurnTests scripts/mac-build.sh ui-test ipad`.
@MainActor
final class TurnTests: XCTestCase {
    /// Upright, the bar is at the top again: the open page is below it, not under it.
    func testSettingsStayClearOfTheBarWhenTheIPadIsTurned() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "An iPhone's bar is at the bottom.")
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPScreen", "settings"]
        app.launch()
        let page = app.navigationBars["Look"]
        XCTAssertTrue(page.waitForExistence(timeout: 15))
        for way in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = way
            Thread.sleep(forTimeInterval: 3)
        }
        XCTAssertGreaterThanOrEqual(page.frame.minY, app.buttons["Library"].firstMatch.frame.maxY)
    }
}
