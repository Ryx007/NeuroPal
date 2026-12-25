import Foundation
import NPCore
import NPTokens
import UIKit

/// Launch arguments for screenshots and UI checks. They exist only in
/// DEBUG builds and are read from this launch's process arguments (never
/// from saved settings): a Release build always starts normally.
///   -NPMock 1                 offline fixtures (MockNeuroPalAPI), signed in
///   -NPSignedOut 1            with -NPMock: start signed out (sign-in screen)
///   -NPSignUp 1               with -NPSignedOut: the sign-in screen on "Create account"
///   -NPServerForm 1|<address> with -NPSignedOut: the server address open on sign-in
///                             (an address is typed into it, e.g. http://192.168.1.20:4000)
///   -NPOffline 1              with -NPMock: the server can't be reached (the app
///                             opens offline with the cached user; banner shows)
///   -NPScreen <name>          start on: home | library | reader | ask | pal | calm | settings
///                             | widgets (every widget at its real sizes)
///   -NPDoc <id>               the document for reader/ask (default: the sample paper)
///   -NPThen <name>            a second after the start, open this place in the running app
///   -NPLandscape 1|back       lying down, or that and then upright again (a simulator can't be
///                             turned from the command line; on an iPad see scripts/ci-shots.sh)
///   -NPSkin classic|signal    the skin (with -NPMock); -NPBase Concrete … a Signal base
///   -NPClassicTheme <name>    dark | sepia | light | contrast
///   -NPStill 1                nothing moves, so that two pictures are the same
///   -NPPalTool <tool>         whatNow | breakdown | dump | sit | talk (with -NPScreen pal)
///   -NPHost <url>             a real server at this address, nothing saved (e.g. a backend
///                             running on the Mac: http://localhost:4100); checked like
///                             an address typed into the app
///   -NPToken <jwt>            with -NPHost: open signed in with this session
///
/// Read by the features themselves (mock mode only, for screenshots):
///   Home    -NPCheckIn green|yellow|red     today's check-in
///           -NPHomeSheet anchors|newAnchor|editAnchor|minimumDay   open that sheet
///           -NPCalmStep <n>|people|done     the calming steps on step n, the numbers, or the end
///   Pal     -NPSitMinutes <n>               "Sit with me" running for n minutes
///           -NPSitReminder off|scheduled    with -NPSitMinutes: the reminder at its end
///           -NPPalSay "<text>"              Talk sends this text at launch through the real path
///           -NPPalChat 1|crisis             a talk already under way (or a crisis reply)
///           -NPPalDump 1                    a brain dump with entries
///           -NPPalTask "<text>"             Break it down, already filled in
///   Settings -NPSettingsPane <page>         look | lookDetails | reading | voices | pal | palLook | day
///                                           | account | advanced | about
///           -NPSettingsAsk "<text>"         Look, with a proposal by Pal showing
///           -NPAccountSheet password|delete with the account page: that sheet open
///   Widgets -NPWidgetsEnd 1                 the lower half of -NPScreen widgets
///   Reader  -NPReadAloud 1                  start reading aloud on open
///           -NPReaderShow <what>            a panel, or a state of the page (NPReader/Shared/ReaderLaunch.swift)
///           -NPReaderSettings <json>        display options
///   Library -NPLibraryView list|grid, -NPLibrarySelect 1, -NPSearch "<text>"
struct LaunchOptions {
    var mock = false
    var signedOut = false
    var signUp = false
    var serverForm = false
    /// An address typed into the server form (with `serverForm`).
    var serverText: String?
    var offline = false
    var widgetGallery = false
    /// A real server to use for this launch only (no saved session or look).
    var host: URL?
    /// A session for `host`, for end-to-end screenshots.
    var token: String?
    var route: NPRoute?
    /// Opened a moment after the start, in the running app.
    var then: NPRoute?
    /// The turns to ask for, one after the other.
    var turns: [UIInterfaceOrientationMask] = []
    var appearance: Appearance?

    /// This launch's options: none at all in a Release build.
    static var current: LaunchOptions {
        var options = LaunchOptions()
        #if DEBUG
        options.readArguments()
        #endif
        return options
    }

    #if DEBUG
    private mutating func readArguments() {
        mock = DebugLaunch.mock
        host = DebugLaunch.string("NPHost").flatMap { try? ServerAddress.parse($0) }
        token = host == nil ? nil : DebugLaunch.string("NPToken")
        signedOut = DebugLaunch.bool("NPSignedOut")
        signUp = DebugLaunch.bool("NPSignUp")
        if let form = DebugLaunch.string("NPServerForm") {
            serverForm = DebugLaunch.bool("NPServerForm") || form.contains(".") || form.contains(":")
            if form.contains(".") || form.contains(":") { serverText = form }
        }
        offline = DebugLaunch.bool("NPOffline")
        let screen = DebugLaunch.string("NPScreen")
        widgetGallery = screen == "widgets"
        route = Self.route(screen)
        then = Self.route(DebugLaunch.string("NPThen"))
        switch DebugLaunch.string("NPLandscape") {
        case "1": turns = [.landscapeRight]
        case "back": turns = [.landscapeRight, .portrait]
        default: break
        }
        if mock {
            var a = Appearance()
            if DebugLaunch.string("NPSkin") == "signal" { a.skin = .signal }
            if let base = DebugLaunch.string("NPBase") { a.signal.base = base }
            if let t = DebugLaunch.string("NPClassicTheme") { a.classic.theme = t }
            if DebugLaunch.bool("NPStill") { a.signal.motion = "Still" }
            appearance = a
        }
    }

    private static func route(_ screen: String?) -> NPRoute? {
        let doc = DebugLaunch.string("NPDoc") ?? MockFixtures.paperID
        switch screen {
        case "home": return .tab(.home)
        case "library": return .tab(.library)
        case "reader": return .reader(documentID: doc)
        case "ask": return .ask(documentID: doc)
        case "pal":
            let tool = DebugLaunch.string("NPPalTool").flatMap(PalTool.init(rawValue:))
            return tool == nil && DebugLaunch.string("NPPalSay") == nil ? .tab(.pal) : .pal(tool)
        case "calm": return .calm
        case "settings": return .tab(.settings)
        default: return nil
        }
    }
    #endif
}
