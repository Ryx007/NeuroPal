// What the reader does with a document around the shared rules: an EPUB
// chapter's words without the page, the voice's text, the page's messages,
// what is kept on the device, and the answers of the AI.
import Foundation
import Testing
@testable import NPReading

private func fixture(_ name: String) -> [[String: Any]] {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
}

private func object(_ json: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any] }

// MARK: - EPUB chapters

/// Every case is what the page itself counted (packages/reader/scripts/sync.js).
@Test func chapterWordsAreThePages() {
    for c in fixture("epub-cases") {
        let name = c["name"] as! String
        let want = c["want"] as! [String: Any]
        let got = ChapterWords(xhtml: c["xhtml"] as! String)
        #expect(got.words.elementsEqual(want["words"] as! [String]) { $0.utf16.elementsEqual($1.utf16) }, "\(name): \(got.words)")
        let kinds = got.words.indices.map { i in switch got.kind(i) { case .word: "w"; case .picture: "img"; case .equation: "eq" } }
        #expect(kinds == want["kinds"] as! [String], "\(name)")
        // (the numbers are only there to tell paragraphs apart)
        let pids = want["pids"] as! [Int]
        #expect(got.paragraphs.count == pids.count && zip(got.paragraphs, got.paragraphs.dropFirst()).map { $0 == $1 } == zip(pids, pids.dropFirst()).map { $0 == $1 },
                "\(name): \(got.paragraphs) \(pids)")
        #expect(got.glued.sorted() == want["glue"] as! [Int], "\(name)")
        #expect(got.quiet.map { [$0.lowerBound, $0.upperBound] } == want["quiet"] as! [[Int]], "\(name): \(got.quiet)")
    }
}

/// Many tags without an end: a hostile chapter must not keep the reader busy (IOS-20).
@Test func aBrokenChapterTakesNoTime() {
    let clock = ContinuousClock()
    for piece in ["<script>", "<svg>", "<!-- ", "<a href='", "&", "<p", "<template><svg><math>"] {
        let time = clock.measure { _ = ChapterWords(xhtml: "<body>" + String(repeating: piece, count: 40_000)) }
        #expect(time < .seconds(4), "\(piece): \(time)")
    }
}

// MARK: - The voice

@Test func theVoiceSaysWhatIsMeantToBeRead() {
    var c = ChapterWords()
    c.words = ["An", "un", "likely", "pair", "12", "[image]", "[equation]", "end."]
    c.paragraphs = [0, 0, 0, 0, 0, 0, 0, 0]
    c.kinds = [5: .picture, 6: .equation]
    c.glued = [2, 4]
    c.quiet = [4...4]
    let s = SpokenText(c)
    #expect(s.units == [0..<8])
    let u = s.utterance(0)!
    #expect(u.text == "An unlikely pair equation end.")
    #expect(u.words == [0, 1, 2, 3, 6, 7])
    #expect([0, 2, 3, 4, 5, 6, 12, 25, 99].map(u.word) == [0, 0, 1, 1, 2, 2, 3, 6, 7])
    #expect(s.utterance(0, from: 3)!.text == "pair equation end.")
    #expect(SpokenText(c, equations: .skip).utterance(0, from: 3)!.text == "pair end.")
    #expect(s.firstSpoken(from: 4) == 6)
}

@Test func longParagraphsAreSpokenInPieces() {
    let sentence = "The pair leaves the crystal along two paths. "
    let doc = TextDocument(text: "Chapter 1\n\n" + String(repeating: sentence, count: 30) + "\n\nShort one $E = \\hbar\\omega$.")
    let s = SpokenText(doc)
    #expect(s.units.first?.lowerBound == 0 && s.units.last?.upperBound == doc.words.count)
    #expect(zip(s.units, s.units.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
    #expect(s.units.allSatisfy { $0.count < 72 })
    for (i, u) in s.units.enumerated() { #expect(s.unit(at: u.lowerBound) == i && s.unit(at: u.upperBound - 1) == i) }
    #expect(s.speech[doc.words.count - 2] == "equation")
    #expect(SpokenText(doc, equations: .read).speech[doc.words.count - 2] == "E equals h bar omega")
    #expect(SpokenText(TextDocument(text: "")).units.isEmpty)
}

@Test func equationsInWords() {
    for (tex, said) in [
        ("x^2 + y^{2} = r^2", "x squared plus y squared equals r squared"), ("\\frac{a}{b}", "a over b"), ("\\hat{a}^{\\dagger}", "a hat dagger"),
        ("\\langle\\psi|\\phi\\rangle", "psi phi"), ("E_n = \\hbar\\omega\\left(n+\\frac{1}{2}\\right)", "E n equals h bar omega n plus 1 over 2"),
        ("\\sqrt{2\\pi}", "the square root of 2 pi"), ("e^{-i\\omega t}", "e to the minus i omega t"), ("\\text{if } n \\geq 0.5", "if n is at least 0.5"),
        ("\\int f(x)\\,dx", "the integral of f x d x"), ("", "equation"), ("}{^_\\", "equation"), ("\\mathbf{k}", "k"),
    ] { #expect(ReadingMath.spoken(tex) == said, "\(tex)") }
    // Deep nesting ends.
    _ = ReadingMath.spoken(String(repeating: "{", count: 5000))
}

// MARK: - The document as a book

@Test func aBookKnowsWhereThingsAre() {
    let epub = ReadingBook(chapters: [0, 100, 250, 40], contents: [
        .init(title: " Part  one ", position: nil, children: [.init(title: "First", position: ReadingPosition.pack(chapter: 1, word: 0)),
                                                             .init(title: "Second", position: ReadingPosition.pack(chapter: 2, word: 5),
                                                                   children: [.init(title: "Deep", position: ReadingPosition.pack(chapter: 2, word: 90))])]),
        .init(title: "Lost", position: nil),
    ], pageList: [], language: "en")
    #expect(epub.contents.map(\.title) == ["Part one", "First", "Second", "Deep"])
    #expect(epub.contents.map(\.depth) == [0, 1, 1, 2])
    #expect(epub.chapterTitle(at: 0) == nil)
    #expect(epub.chapterTitle(at: ReadingPosition.pack(chapter: 2, word: 200)) == "Second")
    #expect(epub.screen(ReadingPosition.pack(chapter: 2, word: 9)) == (2, 9))
    #expect(epub.screen(ReadingPosition.pack(chapter: 9, word: 9)) == (3, 0))
    #expect(epub.end == ReadingPosition.pack(chapter: 3, word: 39))
    #expect(epub.pages.ordinal(at: 0) == 0 && epub.pages.ordinal(at: epub.end) == 1)
    #expect(epub.spokenPlace(ReadingPosition.pack(chapter: 1, word: 0)) == "Page 1 of 2, First")

    var limits = TextDocument.Limits()
    limits.maxWords = 40
    limits.minWords = 5
    let text = ReadingBook(TextDocument(text: (0..<20).map { "Paragraph number \($0) has seven words here." }.joined(separator: "\n\n"), limits: limits))
    #expect(text.chapterCount == 4 && text.contents.isEmpty && text.language == nil)
    for p in [0, 39, 40, 77, 139] {
        let s = text.screen(p)
        #expect(text.position(chapter: s.chapter, word: s.word) == p)
    }
    #expect(text.screen(5000) == (3, 34))
}

// MARK: - The page's language

@Test func commandsReadAsThePageWantsThem() {
    let look = PageLook(colours: .init(background: "#FFFFFF", text: "#111111", dim: "#555555", link: "#0000AA", accent: "#1B5EA8", accentInk: "#FFFFFF", desk: "#EEEEEE"),
                        dark: false, warmth: 0.5, fontFamily: nil, reduceMotion: true)
    let style = object(PageCommand.style(settings: ReaderSettings(), look: look, fontCss: nil, top: 50, bottom: 80).json)
    #expect(style["type"] as? String == "style" && style["fontCss"] == nil)
    #expect((style["insets"] as? [String: Int]) == ["top": 50, "bottom": 80])
    #expect((style["look"] as? [String: Any])?["fontFamily"] is NSNull)
    #expect((style["settings"] as? [String: Any])?["size"] as? Int == 20)
    let open = object(PageCommand.open(chapters: 12, chapter: 3, word: 41).json)
    #expect(open["chapters"] as? Int == 12 && (open["at"] as? [String: Int]) == ["chapter": 3, "word": 41])
    let go = object(PageCommand.go(chapter: 2, .word(7), flash: 7...9, reason: "voice").json)
    #expect(go["word"] as? Int == 7 && go["flash"] as? [Int] == [7, 9] && go["reason"] as? String == "voice")
    #expect(object(PageCommand.go(chapter: 2, .anchor("n\"1")).json)["anchor"] as? String == "n\"1")
    #expect(object(PageCommand.go(chapter: 2, .last).json)["last"] as? Bool == true)
    #expect(object(PageCommand.skim(top: 90, bottom: 190).json)["on"] as? Bool == true && object(PageCommand.read.json)["on"] as? Bool == false)
    let text = object(PageCommand.text(chapter: 0, title: nil, language: "en", blocks: TextDocument(text: "One $x$ two").blocks(part: 0)).json)
    let parts = (text["blocks"] as? [[String: Any]])?.first?["parts"] as? [Any]
    #expect(parts?.count == 3 && parts?[0] as? String == "One " && (parts?[1] as? [String: Any])?["tex"] as? String == "x")
    let marks = object(PageCommand.marks([PageMark(id: "a", chapter: 1, start: 2, end: 3, color: "blue", note: true)]).json)
    #expect(((marks["items"] as? [[String: Any]])?.first?["color"] as? String) == "blue")
    #expect(object(PageCommand.speak(chapter: 1, word: 5, sentence: 2...9, playing: true, follow: false).json)["sentence"] as? [Int] == [2, 9])
}

@Test func eventsFromThePage() {
    #expect(PageEvent(json: #"{"type":"hello","version":1}"#) == .hello)
    #expect(PageEvent(json: #"{"type":"need","chapter":4}"#) == .need(4))
    #expect(PageEvent(json: #"{"type":"tap","word":-1,"x":3,"y":4,"mouse":false,"chapter":2}"#) == .tap(chapter: 2, word: -1, mouse: false, double: false))
    #expect(PageEvent(json: #"{"type":"tap","word":9,"x":3,"y":4,"mouse":false,"chapter":2,"double":true}"#) == .tap(chapter: 2, word: 9, mouse: false, double: true))
    #expect(PageEvent(json: #"{"type":"select","none":true,"chapter":0}"#) == .select(nil))
    #expect(PageEvent(json: #"{"type":"select","start":4,"end":6,"text":"a b c","box":{"left":1,"top":2.5,"right":3,"bottom":4},"done":true,"chapter":1}"#)
        == .select(.init(chapter: 1, start: 4, end: 6, text: "a b c", box: PageBox(left: 1, top: 2.5, right: 3, bottom: 4), done: true)))
    #expect(PageEvent(json: #"{"type":"page","page":1,"pages":9,"first":120,"last":240,"atStart":false,"atEnd":true,"words":900,"reason":"turn","chapter":1}"#)
        == .screen(.init(chapter: 1, first: 120, last: 240, page: 1, pages: 9, atStart: false, atEnd: true, reason: .turn)))
    let tokens = #"{"type":"tokens","count":4,"words":["a","[image]","un","likely"],"kinds":["w","img","w","w"],"pids":[0,0,1,1],"glue":[3],"chapter":2}"#
    #expect(PageEvent.isLong(tokens))
    var w = ChapterWords()
    w.words = ["a", "[image]", "un", "likely"]
    w.paragraphs = [0, 0, 1, 1]
    w.kinds = [1: .picture]
    w.glued = [3]
    #expect(PageEvent(json: tokens) == .tokens(2, w))
    #expect(PageEvent(json: #"{"type":"quiet","ranges":[[1,3],[9,9],[5,4],["x"]],"chapter":2}"#) == .quiet(2, [1...3, 9...9]))
    #expect(PageEvent(json: #"{"type":"found","ref":7,"index":-1,"chapter":2}"#) == .found(ref: 7, chapter: 2, word: nil))
    #expect(PageEvent(json: #"{"type":"tokens","count":900,"chapter":0}"#) == nil)
    #expect(PageEvent(json: "not json") == nil && PageEvent(json: "[1]") == nil && PageEvent(json: #"{"type":"later"}"#) == nil)
}

// MARK: - Marks and their sync

private func bookmark(_ id: String, _ word: Double, _ at: String) -> ReadingAnnotation {
    ReadingAnnotation(id: id, kind: "bookmark", wordStart: word, createdAt: at, updatedAt: at)!
}

@Test func marksKnowWhatTheServerHasNotHeardOf() throws {
    let t = (0..<9).map { "2026-12-24T12:00:0\($0).000Z" }
    var s = MarksState()
    s.apply([bookmark("a", 1, t[0]), bookmark("b", 5, t[0])])
    #expect(s.toSend.map(\.id) == ["a", "b"])
    let sent = s.toSend
    // While that is on its way, one is deleted; another device adds one.
    s.apply(ReadingAnnotations.delete(s.items, id: "b", now: t[2]))
    s.received(sent + [bookmark("c", 9, t[1])], sent: sent)
    #expect(s.live.map(\.id) == ["a", "c"])
    #expect(s.toSend.map(\.id) == ["b"] && s.toSend[0].isDeleted)
    let again = s.toSend
    s.received(again + [bookmark("a", 1, t[0])], sent: again)
    #expect(s.toSend.isEmpty)
    #expect(try JSONDecoder().decode(MarksState.self, from: JSONEncoder().encode(s)) == s)
    // One entry that can't be read doesn't lose the others.
    let odd = Data(#"{"items":[{"id":"a","kind":"bookmark","wordStart":1,"createdAt":"2026-12-24T12:00:00.000Z"},{"id":7}]}"#.utf8)
    #expect(try JSONDecoder().decode(MarksState.self, from: odd).items.map(\.id) == ["a"])
}

@Test func highlightsFollowTheirWords() {
    let words = "One two three four five six seven eight".split(separator: " ").map(String.init)
    let at = "2026-12-24T12:00:00.000Z"
    let mark = ReadingAnnotation(id: "h", kind: "highlight", wordStart: 2, wordEnd: 3, color: "blue", excerpt: "three four", note: "n", createdAt: at)!
    #expect(ReadingAnnotations.reanchored([mark], words: words, now: at) == nil)
    let moved = ReadingAnnotations.reanchored([mark, bookmark("b", 1, at)], words: ["A", "new", "line"] + words, now: at)
    #expect(moved?.first { $0.id == "h" }.map { [$0.wordStart, $0.wordEnd] } == [5, 6])
    #expect(moved?.first { $0.id == "h" }?.note == "n" && moved!.first { $0.id == "h" }!.updatedAt > at)
}

// MARK: - On this device

private func shelf(_ body: (DocumentShelf) throws -> Void) rethrows {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("np-shelf-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try body(DocumentShelf(root: root, maxDocuments: 3, maxBytes: 1000))
}

@Test func theShelfKeepsTheLastDocumentsAndMakesRoom() {
    shelf { s in
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 86_400 * n) }
        for n in 1...5 {
            s.open("doc\(n)", version: "v1", title: "Doc \(n)", now: day(Double(n)))
            #expect(s.store("doc\(n)", "text", Data(count: 100)))
        }
        s.setKept("doc1", true)
        s.trim(open: "doc5")
        // doc1 is kept, doc5 is open, doc4 is the last opened of the rest.
        #expect(s.entries().map(\.id) == ["doc5", "doc4", "doc1"])
        #expect(s.store("doc4", "picture", Data(count: 950)))
        s.trim(open: "doc5")
        #expect(s.entries().map(\.id) == ["doc5", "doc1"])
        #expect(!s.store("doc4", "text", Data(count: 1)))
        // The same file again counts once.
        s.store("doc5", "text", Data(count: 40))
        #expect(s.entry("doc5")?.bytes == 40)
    }
}

@Test func aNewVersionOfADocumentReplacesTheOldText() {
    shelf { s in
        s.open("a", version: "1", title: "A")
        s.store("a", "text", Data("old".utf8))
        s.setKept("a", true)
        s.open("a", version: nil, title: "A")
        #expect(s.data("a", "text") == Data("old".utf8))
        s.open("a", version: "2", title: "A")
        #expect(s.data("a", "text") == nil && s.entry("a")?.kept == true && s.entry("a")?.bytes == 0)
    }
}

@Test func placesAndMarksOutliveTheText() {
    shelf { s in
        let at = "2026-12-24T12:00:00.000Z"
        s.open("a", version: "1", title: "A")
        s.savePlace("a", .init(place: .init(position: 7, at: at), progress: 0.5, lastWordIndex: 7, lastPage: 1, unsent: true))
        var m = MarksState()
        m.apply([bookmark("x", 1, at)])
        s.saveMarks("b", m)
        s.saveCover("a", version: "1", Data([1]))
        s.removeFiles("a")
        #expect(s.place("a")?.place.position == 7 && s.marks("b") == m)
        #expect(Set(s.waiting()) == ["a", "b"])
        #expect(s.cover("a", version: "1") == Data([1]) && s.cover("a", version: "2") == nil)
        s.trimCovers(keeping: ["b"])
        #expect(s.cover("a", version: "1") == nil)
    }
}

/// Signing out: also with a reader still open, and a download on its way.
@Test func nothingOfTheAccountStays() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("np-shelves-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    let at = "2026-12-24T12:00:00.000Z"
    let place = DocumentShelf.Place(place: .init(position: 7, at: at), progress: 0.5, lastWordIndex: 7, lastPage: 1, unsent: true)
    let first = DocumentShelf(root: base.appendingPathComponent("one"))
    // Making one touches nothing.
    #expect(!FileManager.default.fileExists(atPath: base.path))
    first.open("a", version: "1", title: "A")
    first.store("a", "text", Data("private".utf8))
    first.savePlace("a", place)
    #expect(first.place("a") == place)

    first.end()
    let second = DocumentShelf(root: base.appendingPathComponent("two"))
    second.savePlace("b", place)
    // What still holds the old one can't write any more, before or after it is deleted.
    first.savePlace("a", place)
    DocumentShelf.removeOthers(in: base, but: "two")
    first.open("a", version: "1", title: "A")
    first.savePlace("a", place)
    first.saveCover("a", version: "1", Data([1]))
    #expect(!first.store("a", "text", Data("private".utf8)))
    #expect(first.isOver && first.place("a") == nil && first.entries().isEmpty && first.waiting().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: base.path) == ["two"])
    #expect(second.place("b") == place)
}

/// One shelf for each account: what ends with a session and what waits.
@Test func everyAccountHasItsOwnShelf() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("np-shelves-\(UUID().uuidString)")
    let suite = "np-shelves-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        try? FileManager.default.removeItem(at: base)
        defaults.removePersistentDomain(forName: suite)
    }
    let place = DocumentShelf.Place(place: .init(position: 7, at: "2026-12-24T12:00:00.000Z"), progress: 0.5, lastWordIndex: 7, lastPage: 1, unsent: true)
    func shelves() -> DocumentShelves { DocumentShelves(base: base, defaults: defaults, later: { $0() }) }
    func fill(_ shelf: DocumentShelf) {
        shelf.open("a", version: "1", title: "A")
        shelf.store("a", "text", Data("private".utf8))
        shelf.saveCover("a", version: "1", Data([1]))
        shelf.saveList("library", Data("[]".utf8))
        shelf.savePlace("a", place)
    }
    let home = "https://neuropal.home:4000", hosted = "https://api.example.org"

    var s = shelves()
    #expect(s.use(server: home, user: "ryx"))
    #expect(!s.use(server: home, user: "ryx"), "the same one")
    fill(s.current)
    // Another server and back: both are as they were, and neither is sent the other's.
    let atHome = s.current
    #expect(s.use(server: hosted, user: "ryx-2") && s.current.waiting().isEmpty && s.current.entries().isEmpty)
    #expect(s.use(server: home, user: "ryx") && s.current.waiting() == ["a"] && s.current.entries().count == 1)
    #expect(!atHome.isOver, "a book closing meanwhile still saves its place")

    // The server ends the session: what it has too goes, the rest waits, also for the next start.
    let open = s.current
    s.wait()
    #expect(open.isOver)
    s = shelves()
    s.wait() // (a start without a session)
    s.use(server: home, user: "ryx")
    #expect(s.current.entries().isEmpty && s.current.cover("a", version: "1") == nil && s.current.list("library") == nil)
    #expect(s.current.place("a") == place && s.current.waiting() == ["a"])

    // Somebody else signs in to that server.
    let before = s.current
    s.wait()
    s.use(server: home, user: "mina")
    #expect(s.current.waiting().isEmpty)
    s.use(server: home, user: "ryx")
    #expect(s.current.waiting().isEmpty && before.isOver, "the one before has left")

    // Signing out leaves nothing, whoever still holds the shelf.
    fill(s.current)
    let last = s.current
    s.leave()
    last.savePlace("a", place)
    #expect(last.isOver && s.current.waiting().isEmpty)
    s = shelves()
    #expect(s.current.waiting().isEmpty)
    s.use(server: home, user: "ryx")
    #expect(s.current.waiting().isEmpty && s.current.place("a") == nil)
    let files = FileManager.default.enumerator(atPath: base.path)?.compactMap { $0 as? String }.filter { $0.contains("places") } ?? []
    #expect(files.isEmpty, "\(files)")
}

@Test func namesNeverLeaveTheShelf() {
    #expect(DocumentShelf.safe("64f0c0ffee00000000000001") == "64f0c0ffee00000000000001")
    for bad in ["../../etc/passwd", "", "a/b", "é", ".", "..", String(repeating: "a", count: 300), "2026-12-24T12:00:00.000Z"] {
        let safe = DocumentShelf.safe(bad)
        #expect(safe != bad && !safe.contains("/") && !safe.contains(".") && !safe.isEmpty)
    }
    #expect(DocumentShelf.safe("images/a.png") != DocumentShelf.safe("images/b.png"))
}

@MainActor @Test func theOldReadingPreferencesComeAlong() {
    let old = Data(#"{"readerFont":"AtkinsonHyperlegible-Regular","readerFontSize":24,"readerLineSpacing":9.6,"readerBackground":"sepia","followAlong":false}"#.utf8)
    let s = ReaderSettingsStore.migrated(old)
    #expect(s.font == .atkinson && s.size == 24 && s.lineHeight == 1.6 && s.page == .sepia && !s.follow)
    #expect(ReaderSettingsStore.migrated(nil) == ReaderSettings() && ReaderSettingsStore.migrated(Data("x".utf8)) == ReaderSettings())
    let defaults = UserDefaults(suiteName: "np-test-\(UUID().uuidString)")!
    let store = ReaderSettingsStore(defaults: defaults)
    store.settings.size = 31
    store.equations = .read
    let again = ReaderSettingsStore(defaults: defaults)
    #expect(again.settings.size == 31 && again.equations == .read)
}

// MARK: - Answers

@Test func answersAsBlocks() {
    let blocks = AnswerBlock.parse("""
    ## The main **result**
    First line
    goes on, with $\\hat{a}_k$ and $5 for two.

    - one
      - inner *item*
    2) second

    > quoted
    ---
    $$
    E = mc^2
    $$
    ```
    let x = $1$
    ```
    | a | b |
    |---|:-:|
    | 1 | $x^2$ |
    """)
    #expect(blocks == [
        .heading(2, "The main result"), .paragraph("First line goes on, with âₖ and $5 for two."),
        .item(depth: 0, marker: "•", "one"), .item(depth: 1, marker: "•", "inner *item*"), .item(depth: 0, marker: "2.", "second"),
        .quote("quoted"), .equation("E = mc²"), .code("let x = $1$"), .table([["a", "b"], ["1", "x²"]]),
    ])
    // Two prices stay two prices (IOS-15), and an equation never reaches over a line.
    #expect(AnswerBlock.plainEquations("It costs $5 for students and up to $10 for everyone else.") == "It costs $5 for students and up to $10 for everyone else.")
    #expect(AnswerBlock.parse("a $b\n\nc$ d") == [.paragraph("a $b"), .paragraph("c$ d")])
    #expect(AnswerBlock.plainEquations("$a_{xyz}$") == "a\\_(xyz)")
    #expect(AnswerBlock.plain("**Bold** `code` and $a_{xyz}$\n\n- x") == "Bold code and a_(xyz)\n\n• x")
    #expect(AnswerBlock.parse("") == [] && AnswerBlock.parse("```\nopen") == [.code("open")] && AnswerBlock.parse("$$ never closed").count == 1)
}

/// Fixtures/quiz-cases.json: what the web app's quizParse.ts answers.
@Test func quizzesAreReadAsOnTheWeb() {
    for c in fixture("quiz-cases") {
        let s = c["s"] as! String
        let got = StudyQuiz(s)
        guard let want = c["out"] as? [String: Any] else {
            #expect(got == nil, "\(s)")
            continue
        }
        let items = want["items"] as! [[String: Any]]
        #expect(got?.intro == want["intro"] as? String, "\(s)")
        #expect(got?.questions.map(\.number) == items.map { ($0["n"] as! NSNumber).intValue }, "\(s)")
        #expect(got?.questions.map(\.level) == items.map { $0["level"] as? String }, "\(s)")
        #expect(got?.questions.map(\.question) == items.map { $0["question"] as! String }, "\(s)")
        #expect(got?.questions.map(\.answer) == items.map { $0["answer"] as! String }, "\(s)")
    }
}

@Test func aDeckGoesRound() {
    var d = StudyDeck([.init(front: " a ", back: "1"), .init(front: "", back: "x"), .init(front: "b", back: "2")], madeAt: Date(timeIntervalSince1970: 0))!
    #expect(d.cards.count == 2 && d.current?.front == "a")
    d.grade(gotIt: false)
    d.grade(gotIt: true)
    #expect(d.current?.front == "a" && d.recalled == 1)
    d.grade(gotIt: true)
    #expect(d.current == nil && d.recalled == 2)
    d.grade(gotIt: true)
    d.restart([1, 0, 9])
    #expect(d.current?.front == "b" && d.recalled == 0)
    #expect(StudyDeck([], madeAt: Date()) == nil)
}

@Test func aVoiceWithoutSoundIsNoticed() {
    var pace = SpeechPace()
    func spoken(_ parts: Int, of characters: Int, in seconds: Double, at speed: Double = 180) -> [Bool] {
        (0..<parts).map { _ in pace.isTooFast(after: characters, in: seconds, wordsPerMinute: speed) }
    }
    // As a voice reads: 180 words a minute are 18 characters a second, give or take.
    for speed in [18.0, 11, 26, 30] { #expect(!spoken(12, of: 90, in: 90 / speed).contains(true)) }
    // Short words at the fastest setting are no reason either.
    #expect(!spoken(40, of: 12, in: 0.2, at: 400).contains(true))
    // Nobody hears this: three sentences in a second and a half. Two of them say nothing yet.
    pace = SpeechPace()
    #expect(spoken(3, of: 100, in: 0.5) == [false, false, true])
    #expect(pace.isEmpty)
}
