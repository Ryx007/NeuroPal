import Foundation
import NPCore

/// Switches for screenshots and UI checks: this launch's arguments, in
/// debug builds, and only in mock mode (`-NPMock 1`) — never on a real
/// server, never from saved settings, never in a Release build.
enum ReaderLaunch {
    /// `-NPReadAloud 1`: start reading aloud (muted) when the reader opens.
    static var readAloud: Bool { DebugLaunch.mock && DebugLaunch.bool("NPReadAloud") }
    /// `-NPReaderShow "<steps>"`: a panel (contents, bookmarks, notes, search, display, light, focus, ask, study, recap, about,
    /// goTo, voice), skim, pages, end, something done (landscape, turn, turnBack, nextChapter, goBack, listen, bookmark; yellow, green, blue,
    /// pink for what is selected), or a finger: tap:x,y and hold:x,y,toX,toY.
    static var show: String? { DebugLaunch.mock ? DebugLaunch.string("NPReaderShow") : nil }
    /// `-NPReaderSettings <json>`: display options, as `ReaderSettings` stores them.
    static var settings: String? { DebugLaunch.mock ? DebugLaunch.string("NPReaderSettings") : nil }
    /// `-NPSearch <text>`: the library's or the reader's search, filled in.
    static var search: String? { DebugLaunch.mock ? DebugLaunch.string("NPSearch") : nil }
    /// `-NPLibraryView list|grid`, `-NPLibrarySelect 1`
    static var libraryView: String? { DebugLaunch.mock ? DebugLaunch.string("NPLibraryView") : nil }
    static var librarySelect: Bool { DebugLaunch.mock && DebugLaunch.bool("NPLibrarySelect") }
}
