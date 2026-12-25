import Foundation
import NPCore
import NPReading
import NPTheme
import Observation
import SwiftUI
import UIKit

/// One open document: its text, the page it is shown on, the place, the
/// marks and the voice. It lives above the layout, so turning the phone or
/// resizing a window keeps everything.
///
/// Views read small pieces of it. What changes with every spoken word is kept
/// out of their sight: only a new page number, a new minute, reaches them.
@MainActor
@Observable
final class ReaderSession: Identifiable {
    enum Phase: Equatable {
        case opening
        case reading
        /// The server is still working on the text; percent when it says.
        case preparing(Int?)
        case stopped(Stop)
    }

    /// Why there is nothing to read, and what can be done.
    enum Stop: Equatable {
        /// Not on this device, and no connection.
        case notHere
        /// The server couldn't process it: its reason.
        case unreadable(String)
        case other(String)
    }

    enum Panel: Hashable, Identifiable {
        case contents, search, display, ask, study, recap, about, goTo, voice
        /// Writing on a highlight.
        case note(String)
        var id: Self { self }
    }

    let documentID: String
    @ObservationIgnored let app: AppSession
    @ObservationIgnored let prefs: AppPreferences
    @ObservationIgnored let page = PageReserve.take()
    @ObservationIgnored let shelf = ReaderStores.shelf
    @ObservationIgnored let store = ReaderStores.settings
    @ObservationIgnored let player = ReadAloudPlayer.shared

    // MARK: What the screen shows

    private(set) var document: NPDocument?
    var title: String { document?.title ?? knownTitle }
    private(set) var knownTitle = ""
    private(set) var phase: Phase = .opening
    /// The page as a card between the bars.
    var skimming = false { didSet { if skimming != oldValue { skimChanged() } } }
    /// Wide screens with a mouse, and screen readers: slim bars that stay, and
    /// the page keeps its size. The view says when.
    var barsStay = false { didSet { if barsStay, skimming { skimming = false } } }
    /// Those bars, put away.
    var barsHidden = false
    /// Being prepared while the start of it is read already; percent.
    private(set) var preparing: Int?
    var panel: Panel?
    /// The pages of the PDF as pictures.
    var showsOriginal = false { didSet { if showsOriginal != oldValue { originalChanged() } } }
    var selection: PageEvent.Selection?
    /// A highlight was tapped: its bar is open.
    var openMark: OpenMark?
    var toast: Toast?
    /// A link out of the document, to be confirmed.
    var outsideLink: URL?
    /// The type size while two fingers move.
    private(set) var pinchedSize: Double?
    /// The last page was turned: "You finished …".
    var atTheEnd = false

    struct OpenMark: Equatable {
        let id: String
        let box: PageBox?
    }

    /// "Page 12 of 210", "5 min left in chapter", … or "".
    private(set) var status = ""
    /// "12"
    private(set) var pageLabel = ""
    /// "Page 12 of 210, chapter 2: …"
    private(set) var spokenPlace = ""
    private(set) var chapterTitle = ""
    /// 0…1, where the page on the screen is.
    private(set) var fraction = 0.0
    private(set) var isBookmarked = false
    /// "Back to page …": where they were reading before a jump.
    private(set) var backPage: String?
    private(set) var backFraction: Double?
    /// The voice reads on another page.
    private(set) var voiceIsElsewhere = false
    var offersRecap = false
    private(set) var contents: [ReadingBook.Entry] = []
    /// The line of the contents the page is in.
    private(set) var currentEntry: Int?

    // MARK: Marks

    private(set) var marks = MarksState()

    // MARK: The voice

    /// The listen bar is there.
    private(set) var isListening = false
    /// The next chapter is on its way.
    private(set) var voiceIsWaiting = false
    private(set) var sleep: SleepTimer?

    enum SleepTimer: Equatable {
        case minutes(Int, until: Date)
        case chapter
    }

    // MARK: Out of the views' sight

    @ObservationIgnored private(set) var book: ReadingBook?
    @ObservationIgnored var loaded: ReaderContent.Loaded?
    @ObservationIgnored private(set) var content: ReaderContent
    @ObservationIgnored var place = ReadingPlaceState(device: nil)
    /// What is on the screen, as positions.
    @ObservationIgnored private(set) var view: Range<Int>?
    @ObservationIgnored private var sawTheEnd = false
    /// The next "go" is not the person's: the server's place, back to the voice, a new layout.
    @ObservationIgnored private var quietGo = false
    @ObservationIgnored private var nearGo = false
    @ObservationIgnored private var look: ReaderLook?
    @ObservationIgnored private var insets = (top: 0, bottom: 0)
    @ObservationIgnored private var bars = (top: 0, bottom: 0)
    @ObservationIgnored private var sentFace: PageAssets.Face?
    @ObservationIgnored private var isOpenOnPage = false
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var background: Task<Void, Never>?
    @ObservationIgnored private var placeRetry: Task<Void, Never>?
    @ObservationIgnored private var placeAnswered = false
    @ObservationIgnored let placeSaver = SaveScheduler(quiet: 1.5)
    @ObservationIgnored let marksSaver = SaveScheduler(quiet: 1.5)
    @ObservationIgnored private var sendingPlace = false
    @ObservationIgnored var sendingMarks = false
    @ObservationIgnored private(set) var isActive = true
    @ObservationIgnored private var readingClock: Date?
    @ObservationIgnored private var lastTouch = Date()
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private(set) var isClosed = false
    /// Opened with Listen: the voice starts as soon as there is text.
    @ObservationIgnored var listensWhenOpen = false

    // For the voice (ReaderSession+Voice)
    @ObservationIgnored var chapterWords: [Int: ChapterWords] = [:]
    @ObservationIgnored var scripts: [Int: SpokenText] = [:]
    @ObservationIgnored var voiceChapter = 0
    @ObservationIgnored var voicePosition: Int?
    @ObservationIgnored var voiceStart: Task<Void, Never>?
    @ObservationIgnored var readAhead: Task<Void, Never>?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    @ObservationIgnored var sleepChapter: Int?
    /// For the lock screen.
    @ObservationIgnored private(set) var cover: UIImage?

    // Panels keep what they found while the document is open.
    let search: ReaderSearch
    let ask: AskModel
    let study: StudyModel
    let recap: RecapModel
    let originals: OriginalPages

    /// - Parameter known: what the library knows about it.
    init(documentID: String, known: NPDocument?, app: AppSession, prefs: AppPreferences) {
        self.documentID = documentID
        self.app = app
        self.prefs = prefs
        document = known
        content = ReaderContent(id: documentID, api: app.api, shelf: ReaderStores.shelf)
        search = ReaderSearch()
        ask = AskModel(documentID: documentID)
        study = StudyModel(documentID: documentID, shelf: ReaderStores.shelf)
        recap = RecapModel()
        originals = OriginalPages(documentID: documentID)
        placeSaver.action = { [weak self] in await self?.sendPlace() }
        marksSaver.action = { [weak self] in await self?.sendMarks() }
        page.onEvent = { [weak self] in self?.handle($0) }
    }

    nonisolated var id: String { documentID }
    var api: any NeuroPalAPI { app.api }
    var settings: ReaderSettings { store.settings }
    var isEpub: Bool { book?.isEpub ?? (document?.type == .epub) }
    var hasOriginalPages: Bool { document?.type.hasPageImages == true && (document?.pageCount ?? 0) > 0 }
    var now: String { ReadingStamp.string(Date()) }

    // MARK: - Opening

    func open() {
        guard opening == nil, !isClosed else { return }
        readingClock = Date()
        opening = Task { await self.load() }
    }

    /// Try again, from the button or because the connection is back.
    func reopen() {
        opening?.cancel()
        opening = nil
        phase = .opening
        content = ReaderContent(id: documentID, api: api, shelf: shelf)
        open()
    }

    private func load() async {
        // What this device has shows at once.
        let id = documentID
        let shelf = self.shelf
        let (kept, savedMarks, list) = await Task.detached { (shelf.place(id), shelf.marks(id), ReaderStores.library(on: shelf)) }.value
        if place.at == nil { place = ReadingPlaceState(device: kept?.place, heard: kept?.heard, unsent: kept?.unsent ?? false) }
        if let savedMarks { marks = savedMarks }
        if document == nil {
            document = list?.first { $0.id == id }
            knownTitle = document?.title ?? shelf.entry(id)?.title ?? ""
        }
        lastRead = document?.lastReadAt
        let saved = await content.saved()
        if let saved, !Task.isCancelled { begin(saved) }

        // Then what the server says.
        async let progress = Self.attempt { try await self.api.readingProgress(id: id) }
        let fresh = await Self.attempt { try await self.api.document(id: id) }
        guard !Task.isCancelled else { return }
        switch fresh {
        case .success(let d):
            document = d.keeping(document)
            lastRead = d.lastReadAt ?? lastRead
        case .failure(APIError.notFound) where saved == nil:
            phase = .stopped(.other("This document isn’t in your library any more."))
            return
        case .failure:
            break
        }
        known(await progress)
        if let d = document, saved == nil || (d.status == .ready && d.version != saved?.version) {
            await fetch(d)
        } else if saved == nil {
            if case .failure(let error) = fresh { stop(error) }
        }
        guard !Task.isCancelled, phase == .reading else { return }
        afterOpening()
        await watchPreparing()
    }

    /// A note can be read while it is prepared: when that is done, its text and pages are asked for again.
    private func watchPreparing() async {
        while let d = document, d.status.isProcessing, !isEpub, !Task.isCancelled {
            preparing = d.progress.map { Int(($0 * 100).rounded(.down)) } ?? 0
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let next = try? await api.document(id: documentID) else { continue }
            document = next.keeping(document)
            if next.status == .ready { await fetch(next) }
        }
        if preparing != nil { preparing = nil }
    }

    private static func attempt<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async -> Result<T, any Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    /// The text from the server, asking again while it is being prepared.
    private func fetch(_ first: NPDocument) async {
        var d = first
        while !Task.isCancelled {
            if d.status == .failed, d.type != .epub {
                phase = .stopped(.unreadable(d.failureText))
                return
            }
            do {
                let l = try await content.fetch(d)
                guard !Task.isCancelled else { return }
                begin(l)
                return
            } catch is ReaderContent.NotReady {
                guard book == nil else { return }
                phase = .preparing(d.progress.map { Int(($0 * 100).rounded(.down)) })
                try? await Task.sleep(for: .seconds(3))
                if let next = try? await api.document(id: documentID) {
                    d = next
                    document = next
                }
            } catch {
                stop(error)
                return
            }
        }
    }

    private func stop(_ error: any Error) {
        guard book == nil, !(error is CancellationError) else { return }
        phase = .stopped((error as? APIError) == .offline ? .notHere : .other(ReaderCopy.problem(error)))
    }

    /// There is something to read.
    private func begin(_ l: ReaderContent.Loaded) {
        let again = book != nil
        loaded = l
        book = l.book
        contents = l.book.contents
        chapterWords = [:]
        scripts = [:]
        search.reset()
        phase = .reading
        if let words = l.book.text?.words, let moved = ReadingAnnotations.reanchored(marks.items, words: words, now: now) {
            marks.apply(moved)
            saveMarks()
        }
        if again { stopListening() }
        isOpenOnPage = false
        dropNearBack()
        openOnPage()
        refresh()
        noteReading()
        let id = documentID, name = title, version = l.version
        ReaderStores.disk.async { [shelf] in if shelf.entry(id) != nil { shelf.open(id, version: version, title: name) } }
    }

    /// Everything the page needs to be where it should be: the first time,
    /// and again whenever its process was ended.
    private func openOnPage() {
        guard let book, page.isLoaded, look != nil, !isOpenOnPage else { return }
        isOpenOnPage = true
        sentFace = nil
        sendStyle()
        let at = book.screen(place.position)
        quietGo = true
        page.send(.open(chapters: book.chapterCount, chapter: at.chapter, word: at.word))
        page.send(.marks(pageMarks))
        page.send(.ruler(settings.ruler))
        if skimming { page.send(.skim(top: bars.top, bottom: bars.bottom)) }
        tellPageTheVoice()
    }

    private func afterOpening() {
        let fraction = book?.timeline.fraction(of: place.position) ?? 0
        if listensWhenOpen {
            listensWhenOpen = false
            listen()
        }
        // (the server needs 300 words to have something to tell)
        offersRecap = !place.moved && (book?.timeline.offset(of: place.position) ?? 0) >= 300
            && ReadingPlace.offersRecap(lastReadAt: lastRead.map(ReadingStamp.string), now: now, fraction: fraction)
        marksSaver.soon()
        if let document, cover == nil {
            Task {
                cover = await CoverLoader.load(document, api)
                if isListening { player.cover = cover }
            }
        }
        guard let loaded, loaded.book.isEpub, background == nil else { return }
        let start = loaded.book.screen(place.position).chapter
        background = Task.detached(priority: .background) { [content] in await content.saveAll(loaded, from: start) }
    }

    /// Reading a failed document again.
    func processAgain() {
        opening?.cancel()
        phase = .preparing(nil)
        opening = Task {
            do {
                try await api.reingestDocument(id: documentID)
                if let d = try? await api.document(id: documentID) {
                    document = d
                    await fetch(d)
                    if phase == .reading { afterOpening() }
                }
            } catch {
                stop(error)
            }
        }
    }

    // MARK: - The look

    /// Called by the view whenever the theme, the settings, the sizes or the hour changed.
    func apply(look next: ReaderLook, top: CGFloat, bottom: CGFloat, barTop: CGFloat, barBottom: CGFloat) {
        let nextInsets = (top: Int(top.rounded(.up)), bottom: Int(bottom.rounded(.up)))
        let nextBars = (top: Int(barTop.rounded(.up)), bottom: Int(barBottom.rounded(.up)))
        let barsChanged = nextBars != bars
        bars = nextBars
        if look != next || nextInsets != insets || sentSettings != pageSettings {
            look = next
            insets = nextInsets
            if isOpenOnPage { sendStyle() } else { openOnPage() }
            refresh()
        }
        if barsChanged, skimming, isOpenOnPage { page.send(.skim(top: bars.top, bottom: bars.bottom)) }
    }

    @ObservationIgnored private var sentSettings: ReaderSettings?

    /// With a screen reader on, the text runs on without stopping at each
    /// page, unless the person chose a layout.
    private var pageSettings: ReaderSettings {
        var s = settings
        if UIAccessibility.isVoiceOverRunning, s.layout == .auto { s.layout = .scroll }
        return s
    }

    /// The text runs on under the foot of the page instead of ending above it.
    var scrolls: Bool { pageSettings.layout == .scroll }

    private func sendStyle() {
        guard let look else { return }
        // The type travels once: 60 to 300 KB.
        var css: String?
        if let face = look.face, face != sentFace {
            css = PageAssets.css(of: face)
            sentFace = face
        }
        let s = pageSettings
        if let before = sentSettings, before.ruler != s.ruler { page.send(.ruler(s.ruler)) }
        sentSettings = s
        page.send(.style(settings: s, look: look.page, fontCss: css, top: insets.top, bottom: insets.bottom))
    }

    private func skimChanged() {
        closeBars()
        if skimming { page.send(.skim(top: bars.top, bottom: bars.bottom)) } else { page.send(.read) }
    }

    // MARK: - What the page says

    private func handle(_ event: PageEvent) {
        switch event {
        case .hello:
            isOpenOnPage = false
            openOnPage()
        case .fault: break
        case .need(let i), .retry(let i): feed(i)
        case .needMath:
            Task {
                let kit = await Task.detached { PageAssets.math() }.value
                page.send(json: kit)
            }
        case .tokens(let i, var words):
            words.quiet = chapterWords[i]?.words.count == words.words.count ? chapterWords[i]?.quiet ?? [] : []
            chapterWords[i] = words
        case .quiet(let i, let ranges):
            chapterWords[i, default: ChapterWords()].quiet = ranges
        case .screen(let s): showed(s)
        case .tap(let chapter, let word, let mouse, let double): tapped(chapter, word, mouse: mouse, double: double)
        case .corner: toggleBookmark()
        case .leaveSkim: skimming = false
        case .select(let s):
            lastTouch = Date()
            openMark = nil
            selection = s?.done == true ? s : nil
        case .mark(let id, let box):
            selection = nil
            openMark = OpenMark(id: id, box: box)
        case .link(let href, let external, _): follow(href, external)
        case .jump: nearGo = false
        case .key(let key, let shift): if let k = ReaderKey(key, shift: shift) { press(k) }
        case .pinch(let scale, let done): pinched(scale, done)
        case .haptic: tick()
        case .found: break
        case .bounds(let dir): if dir > 0 { reachedTheEnd() }
        }
    }

    private func feed(_ i: Int) {
        guard let loaded else { return }
        let content = self.content
        let version = loaded.version
        Task {
            do {
                let command = try await content.command(i, loaded)
                guard self.loaded?.version == version else { return }
                page.send(json: command)
            } catch {
                page.send(.failed(chapter: i, message: ReaderCopy.chapterProblem(error), action: "Try again"))
            }
        }
    }

    /// The page tells what is on the screen now, and why.
    private func showed(_ s: PageEvent.Screen) {
        guard let book else { return }
        let first = book.position(chapter: s.chapter, word: s.first)
        let last = max(first, book.position(chapter: s.chapter, word: s.last))
        view = first..<(last + 1)
        let isLast = s.chapter == book.chapterCount - 1 && s.atEnd
        lastTouch = Date()

        var byPerson = false
        switch s.reason {
        case .open, .layout, .voice:
            place.shown()
        case .go where quietGo:
            place.shown()
        case .go, .link:
            byPerson = true
            // Next door is a turn, not a jump that needs a way back.
            let near = nearGo || abs(book.pages.ordinal(at: first) - book.pages.ordinal(at: place.position)) <= 1
            if !voiceLeads { move(to: first, near ? .turn : .jump) }
        case .turn, .scroll:
            byPerson = true
            if !voiceLeads { move(to: first, s.reason == .turn ? .turn : .scroll) }
        }
        if s.reason != .layout {
            quietGo = false
            nearGo = false
        }
        if isLast, byPerson || voiceLeads, !sawTheEnd {
            sawTheEnd = true
            if !voiceLeads { place.move(to: first, now: now) }
        } else if !isLast {
            sawTheEnd = false
        }
        if byPerson { atTheEnd = false }
        noticeVoice(byPerson: byPerson)
        let before = pageLabel
        refresh()
        if byPerson, before != pageLabel, UIAccessibility.isVoiceOverRunning {
            var said = AttributedString("Page \(pageLabel)")
            said.accessibilitySpeechAnnouncementPriority = .low
            AccessibilityNotification.Announcement(said).post()
        }
    }

    private func move(to position: Int, _ how: ReadingPlaceState.Move) {
        place.move(to: position, now: now, how: how)
        offersRecap = offersRecap && !place.moved
        savePlaceHere()
        placeSaver.soon()
    }

    /// The voice moved the place.
    func voiceMoved(to position: Int) {
        place.move(to: position, now: now, how: .voice)
        savePlaceHere(often: true)
        placeSaver.soon()
        refreshStatus()
    }

    // MARK: - What the bars say

    private func refresh() {
        guard let book else { return }
        let at = view?.lowerBound ?? place.position
        set(\.pageLabel, book.pages.label(at: at))
        let entry = book.entry(at: at)
        set(\.currentEntry, entry?.id)
        set(\.chapterTitle, entry?.title ?? "")
        set(\.spokenPlace, book.spokenPlace(at))
        set(\.fraction, sawTheEnd ? 1 : book.timeline.fraction(of: at))
        set(\.backPage, place.back.map { book.pages.label(at: $0) })
        set(\.backFraction, place.back.map { book.timeline.fraction(of: $0) })
        refreshStatus()
        refreshBookmark()
    }

    private func set<T: Equatable>(_ key: ReferenceWritableKeyPath<ReaderSession, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    func refreshStatus() {
        guard let book else { return }
        let at = voiceLeads && !voiceIsElsewhere ? place.position : view?.lowerBound ?? place.position
        // Without chapters there is nothing "left in chapter".
        let mode = settings.status == .chapter && contents.isEmpty ? .book : settings.status
        let page = mode == .page || mode == .none
        set(\.status, mode == .percent && sawTheEnd ? "100%" : mode.text(book.pages, at: page ? view?.lowerBound ?? at : at, wordsPerMinute: prefs.wordsPerMinute))
    }

    func nextStatus() {
        var next = settings.status.next
        if next == .chapter, contents.isEmpty { next = next.next }
        store.settings.status = next
        refreshStatus()
    }

    func refreshBookmark() {
        guard let view else { return }
        let on = !ReadingAnnotations.bookmarks(marks.items, from: view.lowerBound, to: view.upperBound - 1).isEmpty
        if on != isBookmarked { isBookmarked = on }
        page.send(.ribbon(on))
    }

    // MARK: - Getting around

    func turn(_ by: Int) {
        closeBars()
        page.send(.turn(by))
    }

    /// - Parameter flash: words to light up for a moment (positions).
    func jump(to position: Int, flash: ClosedRange<Int>? = nil) {
        guard let book else { return }
        closeBars()
        atTheEnd = false
        if showsOriginal {
            originals.show(page: originalPage(at: position))
            place.move(to: position, now: now, how: .jump)
            refresh()
            return
        }
        let at = book.screen(position)
        let lit = flash.map { f in book.screen(f.lowerBound).word...(book.screen(f.lowerBound).word + f.count - 1) }
        quietGo = false
        page.send(.go(chapter: at.chapter, .word(at.word), flash: lit))
    }

    /// Takes the page to a place that isn't the person's own move.
    func showQuietly(_ position: Int) {
        guard let book else { return }
        let at = book.screen(position)
        quietGo = true
        page.send(.go(chapter: at.chapter, .word(at.word)))
    }

    /// "Back to page 12"
    func goBack() {
        guard let back = place.back else { return }
        place.backDone()
        nearGo = true
        if showsOriginal {
            originals.show(page: originalPage(at: back))
            place.move(to: back, now: now)
            refresh()
        } else if let book {
            let at = book.screen(back)
            page.send(.go(chapter: at.chapter, .word(at.word)))
        }
    }

    func goToPage(_ label: String) -> Bool {
        guard let position = book?.pages.position(ofPage: label) else { return false }
        jump(to: position)
        return true
    }

    private func follow(_ href: String, _ external: Bool) {
        if !external, let loaded, let to = BookFiles.target(href, chapters: loaded.files) {
            quietGo = false
            page.send(.go(chapter: to.chapter, to.anchor.map { .anchor($0) } ?? .word(0)))
            return
        }
        guard let url = URL(string: href), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return }
        outsideLink = url
    }

    private func reachedTheEnd() {
        guard !atTheEnd else { return }
        atTheEnd = true
        skimming = false
        sawTheEnd = true
        if let book { place.move(to: max(place.position, view?.lowerBound ?? book.end), now: now) }
        set(\.fraction, 1)
        savePlaceHere()
        placeSaver.soon()
    }

    func readAgain() {
        atTheEnd = false
        sawTheEnd = false
        jump(to: 0)
    }

    // MARK: - Touches

    /// One tap always calls the controls, also while listening. Two on a word,
    /// or a mouse's click, send the voice there.
    private func tapped(_ chapter: Int, _ word: Int, mouse: Bool, double: Bool) {
        lastTouch = Date()
        if selection != nil || openMark != nil {
            closeBars()
            return
        }
        if isListening, word >= 0, mouse || double, let book {
            startVoice(at: book.position(chapter: chapter, word: word))
            return
        }
        if !barsStay { skimming.toggle() } else if !mouse, !UIAccessibility.isVoiceOverRunning { barsHidden.toggle() }
    }

    func closeBars() {
        if selection != nil { clearSelection() }
        if openMark != nil { openMark = nil }
    }

    private func pinched(_ scale: Double, _ done: Bool) {
        let size = ReaderSettings.sizes.fit(settings.size * scale, or: settings.size)
        guard done else {
            if pinchedSize != size { pinchedSize = size }
            return
        }
        pinchedSize = nil
        store.settings.size = size
    }

    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .light)
    func tick() { haptics.impactOccurred() }

    @ObservationIgnored private var lastKey: (key: ReaderKey, at: Date)?

    /// A key, from the page or from the app (one press can arrive from both).
    func press(_ key: ReaderKey) {
        if let last = lastKey, last.key == key, Date().timeIntervalSince(last.at) < 0.04 { return }
        lastKey = (key, Date())
        lastTouch = Date()
        guard phase == .reading else {
            if key == .escape { keyCloses?() }
            return
        }
        switch key {
        case .turn(let by): showsOriginal ? originals.turn(by) : turn(by)
        case .sentence(let by): stepVoice(by: by, paragraph: false)
        case .paragraph(let by): stepVoice(by: by, paragraph: true)
        case .up: if settings.ruler { page.send(.line(-1)) } else { turn(-1) }
        case .down: if settings.ruler { page.send(.line(1)) } else { turn(1) }
        case .first: jump(to: 0)
        case .last: if let end = book?.end { jump(to: end) }
        case .play: toggleVoice()
        case .bars: if barsStay { barsHidden.toggle() } else { skimming.toggle() }
        case .bookmark: toggleBookmark()
        case .search: toggle(.search)
        case .contents: toggle(.contents)
        case .display: toggle(.display)
        case .study: toggle(.study)
        case .ruler: store.settings.ruler.toggle()
        case .calm: keyOpensCalm?()
        case .escape:
            if selection != nil || openMark != nil { closeBars() } else if panel != nil { panel = nil } else if skimming { skimming = false } else { keyCloses?() }
        }
    }

    @ObservationIgnored var keyCloses: (@MainActor () -> Void)?
    @ObservationIgnored var keyOpensCalm: (@MainActor () -> Void)?

    func toggle(_ p: Panel) { panel = panel == p ? nil : p }

    // MARK: - Original pages

    /// The printed page at a position, as a number of the PDF.
    func originalPage(at position: Int) -> Int { book.flatMap { Int($0.pages.label(at: position)) } ?? 1 }

    private func originalChanged() {
        closeBars()
        if showsOriginal {
            originals.show(page: originalPage(at: view?.lowerBound ?? place.position))
        } else if let position = book?.pages.position(ofPage: String(originals.page)), originalPage(at: place.position) != originals.page {
            showQuietly(position)
        } else {
            tellPageTheVoice()
        }
    }

    /// A page of the PDF was turned to.
    func originalShowed(page n: Int) {
        guard showsOriginal, let position = book?.pages.position(ofPage: String(n)) else { return }
        view = position..<(position + 1)
        if originalPage(at: place.position) != n { move(to: position, .turn) }
        refresh()
    }

    // MARK: - The place, here and on the server

    private var progressNow: Double { sawTheEnd ? 1 : book?.timeline.fraction(of: place.position) ?? 0 }

    @ObservationIgnored private var lastWrite = Date.distantPast

    /// On this device at once (for the voice every other second).
    func savePlaceHere(often: Bool = false) {
        guard let book, let at = place.at else { return }
        if often, Date().timeIntervalSince(lastWrite) < 2 { return }
        lastWrite = Date()
        let (chapter, word) = ReadingPosition.unpack(place.position)
        let kept = DocumentShelf.Place(place: ReadingPlace(position: place.position, at: at), progress: progressNow,
                                       lastWordIndex: book.isEpub ? word : place.position,
                                       lastPage: book.isEpub ? chapter : Int(book.pages.label(at: place.position)), unsent: place.unsent,
                                       heard: place.heard, isEpub: book.isEpub)
        let id = documentID
        ReaderStores.disk.async { [shelf] in shelf.savePlace(id, kept) }
    }

    /// Where the server says the person was. A failed question isn't "start at 0": it is asked again.
    private func known(_ answer: Result<ReadingProgress, any Error>) {
        switch answer {
        case .success(let p):
            placeRetry?.cancel()
            placeRetry = nil
            guard let isEpub = document.map({ $0.type == .epub }) ?? book?.isEpub else { return }
            take(p.place(isEpub: isEpub))
        case .failure(let error):
            guard placeRetry == nil, !(error is CancellationError) else { return }
            placeRetry = Task { [weak self] in
                var wait = 2.0
                while true {
                    try? await Task.sleep(for: .seconds(wait))
                    wait = min(120, wait * 2.5)
                    guard let self, !Task.isCancelled, !self.isClosed else { return }
                    if let p = try? await self.api.readingProgress(id: self.documentID) {
                        self.placeRetry = nil
                        self.take(p.place(isEpub: self.isEpub))
                        return
                    }
                }
            }
        }
    }

    private func take(_ server: ReadingPlace?) {
        placeAnswered = true
        place.serverKnows(server)
        settlePlace()
    }

    /// Close by is no other place to go back to.
    private func dropNearBack() {
        guard let back = place.back, let book, !place.go, abs(book.pages.ordinal(at: back) - book.pages.ordinal(at: place.position)) <= 1 else { return }
        place.withoutBack()
    }

    private func settlePlace() {
        if place.go, book != nil, !voiceLeads {
            if showsOriginal { originals.show(page: originalPage(at: place.position)) } else if isOpenOnPage { showQuietly(place.position) }
        }
        dropNearBack()
        if place.unsent { placeSaver.soon() }
        savePlaceHere()
        refresh()
    }

    /// For Home and the widget.
    private func noteReading(leaving: Bool = false) {
        guard let book, !shelf.isOver else { return }
        let left = Double(book.timeline.wordsLeftInBook(from: place.position)) / max(60, prefs.wordsPerMinute)
        let byline = document?.byline ?? ""
        ContinueReading.record(ReadingSnapshot(documentID: documentID, title: title, author: byline.isEmpty ? nil : byline, chapter: book.chapterTitle(at: place.position),
                                               minutesLeft: Int(left.rounded()), progress: progressNow), document, api, shelf, leaving: leaving)
    }

    private func countTime() {
        guard let since = readingClock else { return }
        let now = Date()
        // Reading by eye counts as long as somebody is there.
        if player.isPlaying && isListening || now.timeIntervalSince(lastTouch) < 300 { place.read(seconds: min(600, now.timeIntervalSince(since))) }
        readingClock = isActive || (isListening && player.isPlaying) ? now : nil
    }

    func sendPlace() async {
        countTime()
        // Nothing goes before the server has said what it knows: what was read
        // elsewhere would be written over unseen.
        guard placeAnswered, !sendingPlace, let book, let update = place.toSend else { return }
        sendingPlace = true
        var body = ReadingProgressUpdate(timeSpentSec: update.seconds)
        if let p = update.place {
            let (chapter, word) = ReadingPosition.unpack(p.position)
            body.progress = progressNow
            body.lastWordIndex = book.isEpub ? word : p.position
            body.lastPage = book.isEpub ? chapter : Int(book.pages.label(at: p.position))
            body.at = p.at
        }
        let answer = try? await api.saveReadingProgress(id: documentID, body)
        sendingPlace = false
        // Without an answer it stays unsent, here and for ReaderSync later. The
        // server is asked again first: somebody may read on elsewhere meanwhile.
        guard let answer else {
            placeAnswered = false
            if !isClosed { known(.failure(APIError.offline)) }
            return
        }
        place.sent(update, answer: answer.place(isEpub: book.isEpub))
        if place.go { settlePlace() } else { savePlaceHere() }
        if place.unsent, !isClosed { placeSaver.soon() }
        noteReading()
    }

    // MARK: - What the voice and the marks change (their setters are private to this file)

    func showListening(_ on: Bool) { set(\.isListening, on) }
    func showWaiting(_ on: Bool) { set(\.voiceIsWaiting, on) }
    func showVoiceElsewhere(_ on: Bool) { set(\.voiceIsElsewhere, on) }
    func showSleep(_ timer: SleepTimer?) { set(\.sleep, timer) }
    func change(marks next: MarksState) { marks = next }

    func voiceReachedTheEnd() {
        sawTheEnd = true
        if let end = book?.end { place.move(to: end, now: now, how: .voice) }
        reachedTheEnd()
    }

    /// The screen stays on while the voice reads with the page in view.
    func voicePlayingChanged() {
        if player.isPlaying, readingClock == nil { readingClock = Date() }
        UIApplication.shared.isIdleTimerDisabled = isActive && voiceLeads
        refreshStatus()
    }

    func say(_ text: String, undo: (@MainActor () -> Void)? = nil) { toast = Toast(text: text, undo: undo) }

    // MARK: - Coming and going

    func becameActive() {
        guard !isActive else { return }
        isActive = true
        ScreenLight.comeBack()
        readingClock = Date()
        lastTouch = Date()
        if !page.isLoaded { page.load() }
        UIApplication.shared.isIdleTimerDisabled = voiceLeads
        tellPageTheVoice()
        guard phase == .reading else {
            if case .stopped(.notHere) = phase { reopen() }
            return
        }
        // Another device may have gone on meanwhile.
        askForPlace()
        marksSaver.soon()
    }

    func connectionIsBack() {
        if case .stopped(.notHere) = phase { return reopen() }
        if placeAnswered { placeSaver.soon() } else { askForPlace() }
        marksSaver.soon()
    }

    private func askForPlace() {
        placeRetry?.cancel()
        placeRetry = nil
        Task { known(await Self.attempt { try await self.api.readingProgress(id: self.documentID) }) }
    }

    func resignedActive() {
        guard isActive else { return }
        countTime()
        isActive = false
        ScreenLight.rest()
        UIApplication.shared.isIdleTimerDisabled = false
        saveNow()
    }

    /// Now, and with a little time from the system to finish.
    private func saveNow() {
        placeSaver.cancel()
        marksSaver.cancel()
        savePlaceHere()
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            await sendPlace()
            await sendMarks()
            if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
        }
    }

    func close() {
        guard !isClosed else { return }
        opening?.cancel()
        placeRetry?.cancel()
        stopListening()
        // Closed because the session ended: nothing is left behind, here or on a widget.
        if !shelf.isOver {
            saveNow()
            noteReading(leaving: true)
        }
        isClosed = true
        UIApplication.shared.isIdleTimerDisabled = false
        ScreenLight.giveBack()
        background?.cancel()
        study.close()
        page.onEvent = nil
        page.webView.removeFromSuperview()
    }
}

extension NPDocument {
    /// `GET /documents/:id` doesn't say what only the list knows.
    func keeping(_ listed: NPDocument?) -> NPDocument {
        guard let listed else { return self }
        var d = self
        d.readingProgress = readingProgress ?? listed.readingProgress
        d.lastReadAt = lastReadAt ?? listed.lastReadAt
        d.finishedAt = finishedAt ?? listed.finishedAt
        d.hasCover = hasCover || listed.hasCover
        return d
    }
}
