import XCTest

/// Every screen, launched on the offline fixtures, through Xcode's
/// accessibility audit (contrast, Dynamic Type, hit regions, labels,
/// clipped text, traits). Each issue is printed as one `A11Y-ISSUE` line
/// (screen, kind, element) so a run lists exactly what to fix, then the
/// test fails with the whole list.
///
///   scripts/mac-build.sh ui-test iphone
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    func testHome() throws { try audit("home", ["-NPScreen", "home"]) }
    func testHomeSignal() throws { try audit("home-signal", ["-NPScreen", "home", "-NPSkin", "signal", "-NPStill", "1", "-NPCheckIn", "green"]) }
    func testHomeOverwhelmed() throws { try audit("home-red", ["-NPScreen", "home", "-NPCheckIn", "red", "-NPClassicTheme", "light"]) }
    func testOfflineHome() throws { try audit("offline-home", ["-NPScreen", "home", "-NPOffline", "1"]) }
    func testAnchors() throws { try audit("anchors", ["-NPScreen", "home", "-NPHomeSheet", "anchors"]) }
    func testAnchorForm() throws { try audit("anchor-form", ["-NPScreen", "home", "-NPHomeSheet", "editAnchor"]) }
    func testLibrary() throws { try audit("library", ["-NPScreen", "library"]) }
    func testLibraryAsAList() throws { try audit("library-list", ["-NPScreen", "library", "-NPLibraryView", "list", "-NPClassicTheme", "light"]) }
    func testReader() throws { try audit("reader", ["-NPScreen", "reader"]) }
    func testReaderControls() throws { try audit("reader-controls", ["-NPScreen", "reader", "-NPReaderShow", "skim"]) }
    func testReaderListening() throws { try audit("reader-listening", ["-NPScreen", "reader", "-NPReadAloud", "1", "-NPClassicTheme", "light"]) }
    func testReaderContents() throws { try audit("reader-contents", ["-NPScreen", "reader", "-NPReaderShow", "contents"], sheet: true) }
    func testReaderNotes() throws { try audit("reader-notes", ["-NPScreen", "reader", "-NPReaderShow", "notes", "-NPClassicTheme", "light"], sheet: true) }
    func testReaderDisplay() throws { try audit("reader-display", ["-NPScreen", "reader", "-NPReaderShow", "display"], sheet: true) }
    func testReaderSearch() throws { try audit("reader-search", ["-NPScreen", "reader", "-NPReaderShow", "search", "-NPSearch", "correlation"]) }
    func testReaderStudy() throws { try audit("reader-study", ["-NPScreen", "reader", "-NPReaderShow", "study", "-NPSkin", "signal"]) }
    func testAsk() throws { try audit("ask", ["-NPScreen", "ask"]) }
    func testPal() throws { try audit("pal", ["-NPScreen", "pal"]) }
    func testPalSteps() throws { try audit("pal-steps", ["-NPScreen", "pal", "-NPPalTask", "write the intro of my thesis"]) }
    func testPalDump() throws { try audit("pal-dump", ["-NPScreen", "pal", "-NPPalTool", "dump", "-NPPalDump", "1"], sheet: true) }
    func testPalSit() throws { try audit("pal-sit", ["-NPScreen", "pal", "-NPPalTool", "sit", "-NPSitMinutes", "25", "-NPSitReminder", "off"], sheet: true) }
    func testPalTalk() throws { try audit("pal-talk", ["-NPScreen", "pal", "-NPPalTool", "talk", "-NPPalChat", "crisis"], sheet: true) }
    func testCalm() throws { try audit("calm", ["-NPScreen", "calm"]) }
    func testCalmBreathing() throws { try audit("calm-breathing", ["-NPScreen", "calm", "-NPCalmStep", "3", "-NPSkin", "signal"]) }
    func testCalmPeople() throws { try audit("calm-people", ["-NPScreen", "calm", "-NPCalmStep", "people", "-NPClassicTheme", "light"]) }
    func testSettings() throws { try audit("settings", ["-NPScreen", "settings"]) }
    func testLook() throws { try audit("look", ["-NPScreen", "settings", "-NPSettingsPane", "look"]) }
    func testSettingsPal() throws { try audit("settings-pal", ["-NPScreen", "settings", "-NPSettingsPane", "pal"]) }
    func testSettingsReading() throws { try audit("settings-reading", ["-NPScreen", "settings", "-NPSettingsPane", "reading", "-NPClassicTheme", "sepia"]) }
    func testSettingsDay() throws { try audit("settings-day", ["-NPScreen", "settings", "-NPSettingsPane", "day"]) }
    func testDeleteAccount() throws {
        try audit("delete-account", ["-NPScreen", "settings", "-NPSettingsPane", "account", "-NPAccountSheet", "delete"])
    }
    func testWidgets() throws { try audit("widgets", ["-NPScreen", "widgets"]) }
    func testSignIn() throws { try audit("sign-in", ["-NPSignedOut", "1"]) }
    func testSignInSignal() throws { try audit("sign-in-signal", ["-NPSignedOut", "1", "-NPSkin", "signal"]) }

    // MARK: -

    private func audit(_ screen: String, _ arguments: [String], sheet: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1"] + arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "\(screen): the app didn't start", file: file, line: line)
        // The fixtures answer after ~350 ms; give the screen time to settle.
        Thread.sleep(forTimeInterval: 2.5)
        if sheet { // at its full height: a low sheet is drawn a little smaller, which looks like clipped text
            app.buttons["Sheet Grabber"].tap()
            Thread.sleep(forTimeInterval: 1)
        }

        var issues: [String] = []
        let bar = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : .infinity
        try app.performAccessibilityAudit(for: .all) { issue in
            if Self.isNoFault(issue, screen: screen, bar: bar) { return true }
            let entry = "A11Y-ISSUE [\(screen)] \(Self.name(issue.auditType)): \(issue.compactDescription) — \(Self.describe(issue.element))"
            print(entry)
            issues.append(entry)
            return true
        }
        XCTAssertTrue(issues.isEmpty, "\(screen): \(issues.count) accessibility issue(s)\n" + issues.joined(separator: "\n"),
                      file: file, line: line)
        app.terminate()
    }

    /// What the audit reports and is as it should be.
    private static func isNoFault(_ issue: XCUIAccessibilityAuditIssue, screen: String, bar: CGFloat) -> Bool {
        let element = issue.element.flatMap { $0.exists ? $0 : nil }
        switch issue.auditType {
        case .contrast:
            // A cover the app draws is a picture; its title stands beside it.
            guard let element, !isCover(element) else { return screen.hasPrefix("library") }
            // Seen through the system's glass bar, or in its shade; a button that
            // is off; the small pictures of the looks; the rings one breathes with.
            return element.frame.maxY > bar - 56 || !element.isEnabled || screen == "look" && element.frame.height > 100
                || element.label == "Tap to start"
        case .elementDetection:
            // A slider says its name and value itself; the words above it are for the eye.
            return element == nil && ["settings-reading", "reader-display"].contains(screen)
        case .hitRegion:
            // Nothing to tap: the dots that say which step it is; words that can be held to copy them.
            return element?.elementType == .other || element?.elementType == .staticText
        case .sufficientElementDescription:
            // An equation: VoiceOver reads its MathML.
            return screen.hasPrefix("reader") && element?.elementType == .other
        case .textClipped:
            // The bar has room for the beginning of a long title; Contents and About show all of it.
            return element == nil && screen == "reader-controls"
        case .dynamicType:
            // Titles and buttons in the system's bars stop growing (a long press
            // shows them large), and widgets don't grow with the app's text.
            return screen == "widgets" || issue.compactDescription.contains("partially") || element.map(isCover) == true
        default:
            return false
        }
    }

    private static func isCover(_ element: XCUIElement) -> Bool { abs(element.frame.height - element.frame.width * 1.5) < 2 }

    private static func describe(_ element: XCUIElement?) -> String {
        guard let element, element.exists else { return "element: (none)" }
        var parts = ["\(element.elementType)"]
        if !element.label.isEmpty { parts.append("label “\(element.label)”") }
        if !element.identifier.isEmpty { parts.append("id \(element.identifier)") }
        let f = element.frame
        parts.append("at (\(Int(f.minX)),\(Int(f.minY))) \(Int(f.width))×\(Int(f.height))")
        return "element: " + parts.joined(separator: ", ")
    }

    private static func name(_ type: XCUIAccessibilityAuditType) -> String {
        let known: [(XCUIAccessibilityAuditType, String)] = [
            (.contrast, "contrast"), (.elementDetection, "element detection"), (.hitRegion, "hit region"),
            (.sufficientElementDescription, "description"), (.dynamicType, "Dynamic Type"),
            (.textClipped, "text clipped"), (.trait, "trait"),
        ]
        return known.filter { type.contains($0.0) }.map(\.1).joined(separator: "+").nonEmpty ?? "type \(type.rawValue)"
    }
}

/// The sign-in screen against the offline fixtures (MockNeuroPalAPI: any
/// email works, "wrong-password" is refused like the server would).
@MainActor
final class SignInFlowTests: XCTestCase {
    func testWrongPasswordStaysOnSignInWithAnError() throws {
        let app = signedOutApp()
        fill(app, email: "ryx@example.com", password: "wrong-password")
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.staticTexts["Invalid email or password"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Email"].exists, "still on sign-in")
    }

    func testSignInOpensTheApp() throws {
        let app = signedOutApp()
        fill(app, email: "ryx@example.com", password: "correct horse")
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.buttons["Library"].waitForExistence(timeout: 8), "the tabs show after signing in")
    }

    /// A field's whole box takes the tap, not only the line of text in it.
    func testATapAtTheEdgeOfAFieldStartsTyping() throws {
        let app = signedOutApp()
        let email = app.textFields["Email"]
        let line = email.frame.height < 40 // the line's own frame, or the box's
        email.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: line ? -6 : 5)).tap()
        app.typeText("ryx") // fails while nothing has the keyboard
        XCTAssertEqual(email.value as? String, "ryx")
    }

    /// The field's name doesn't go to the button inside it.
    func testTheEyeSaysWhatItDoes() throws {
        let app = signedOutApp()
        let password = app.secureTextFields["Password"]
        password.tap()
        password.typeText("abc")
        app.buttons["Show the password"].tap()
        XCTAssertTrue(app.textFields["Password"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Hide the password"].exists)
    }

    /// A field with words in it still says what it is for.
    func testFieldsKeepTheirNames() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPScreen", "pal", "-NPPalTask", "write the intro of my thesis"]
        app.launch()
        XCTAssertTrue(app.textFields["The task"].waitForExistence(timeout: 15))
    }

    func testCalmingStepsOpenWhileSignedOut() throws {
        let app = signedOutApp()
        app.buttons["Calming steps"].tap()
        XCTAssertTrue(app.staticTexts["Cold water"].waitForExistence(timeout: 5))
        app.buttons["Close the calming steps"].tap()
        XCTAssertTrue(app.staticTexts["Cold water"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Email"].isHittable, "sign-in is as it was")
    }

    /// A sheet that is open stays open underneath.
    func testCalmingStepsOpenOverASheet() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPScreen", "home", "-NPHomeSheet", "newAnchor", "-NPThen", "calm"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Cold water"].waitForExistence(timeout: 15))
        app.buttons["Close the calming steps"].tap()
        XCTAssertTrue(app.staticTexts["New anchor"].waitForExistence(timeout: 5))
    }

    private func signedOutApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-NPMock", "1", "-NPSignedOut", "1"]
        app.launch()
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 10))
        return app
    }

    private func fill(_ app: XCUIApplication, email: String, password: String) {
        let emailField = app.textFields["Email"]
        emailField.tap()
        emailField.typeText(email)
        let passwordField = app.secureTextFields["Password"]
        passwordField.tap()
        passwordField.typeText(password)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
