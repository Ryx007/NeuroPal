// The language of the shared reading page: commands to it, events from it, as
// JSON. packages/reader/page/host.js (the comment at its top) says what each
// one means. Words are counted within the page's chapter here.
import Foundation

/// The colours and the type the page draws with, beside `ReaderSettings`.
public struct PageLook: Encodable, Sendable, Equatable {
    public struct Colours: Encodable, Sendable, Equatable {
        public var background: String
        public var text: String
        public var dim: String
        public var link: String
        public var accent: String
        public var accentInk: String
        /// Around the page in skim mode.
        public var desk: String
        public init(background: String, text: String, dim: String, link: String, accent: String, accentInk: String, desk: String) {
            self.background = background
            self.text = text
            self.dim = dim
            self.link = link
            self.accent = accent
            self.accentInk = accentInk
            self.desk = desk
        }
    }

    public var colours: Colours
    public var dark: Bool
    /// 0…1
    public var warmth: Double
    /// Nil: the publisher's own type.
    public var fontFamily: String?
    public var reduceMotion: Bool

    public init(colours: Colours, dark: Bool, warmth: Double, fontFamily: String?, reduceMotion: Bool) {
        self.colours = colours
        self.dark = dark
        self.warmth = warmth
        self.fontFamily = fontFamily
        self.reduceMotion = reduceMotion
    }

    private enum Key: String, CodingKey { case colours, dark, warmth, fontFamily, reduceMotion }

    /// `fontFamily: null` has to arrive: it takes the last one away.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(colours, forKey: .colours)
        try c.encode(dark, forKey: .dark)
        try c.encode(warmth, forKey: .warmth)
        try c.encode(fontFamily, forKey: .fontFamily)
        try c.encode(reduceMotion, forKey: .reduceMotion)
    }
}

/// A highlight as the page paints it.
public struct PageMark: Encodable, Sendable, Equatable {
    public let id: String
    public let chapter: Int
    public let start: Int
    public let end: Int
    public let color: String
    public let note: Bool
    public init(id: String, chapter: Int, start: Int, end: Int, color: String, note: Bool) {
        self.id = id
        self.chapter = chapter
        self.start = start
        self.end = end
        self.color = color
        self.note = note
    }
}

public enum PageCommand: Sendable {
    public enum Target: Sendable, Equatable {
        case word(Int)
        case anchor(String)
        case last
    }

    case style(settings: ReaderSettings, look: PageLook, fontCss: String?, top: Int, bottom: Int)
    case open(chapters: Int, chapter: Int, word: Int)
    case go(chapter: Int, Target, flash: ClosedRange<Int>? = nil, reason: String? = nil)
    case turn(Int)
    /// The page as a card between the bars.
    case skim(top: Int, bottom: Int)
    case read
    case text(chapter: Int, title: String?, language: String?, blocks: [PageBlock])
    case epub(chapter: Int, title: String?, language: String?, xhtml: String, base: String)
    case failed(chapter: Int, message: String, action: String)
    case marks([PageMark])
    case speak(chapter: Int, word: Int, sentence: ClosedRange<Int>, playing: Bool, follow: Bool)
    case hush
    case ribbon(Bool)
    case ruler(Bool)
    /// Moves the ruler.
    case line(Int)
    case find(chapter: Int, text: String, ref: Int)
    case math(script: String, css: String)
    /// Lets go of the selection.
    case clear
    case focus
}

extension PageCommand: Encodable {
    private struct Key: CodingKey, ExpressibleByStringLiteral {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringLiteral value: String) { stringValue = value }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        func type(_ name: String) throws { try c.encode(name, forKey: "type") }
        func at(_ chapter: Int, _ target: Target, _ flash: ClosedRange<Int>?, in c: inout KeyedEncodingContainer<Key>) throws {
            try c.encode(chapter, forKey: "chapter")
            switch target {
            case .word(let w): try c.encode(w, forKey: "word")
            case .anchor(let a): try c.encode(a, forKey: "anchor")
            case .last: try c.encode(true, forKey: "last")
            }
            if let flash { try c.encode([flash.lowerBound, flash.upperBound], forKey: "flash") }
        }
        switch self {
        case .style(let settings, let look, let fontCss, let top, let bottom):
            try type("style")
            try c.encode(settings, forKey: "settings")
            try c.encode(look, forKey: "look")
            try c.encodeIfPresent(fontCss, forKey: "fontCss")
            try c.encode(["top": top, "bottom": bottom], forKey: "insets")
        case .open(let chapters, let chapter, let word):
            try type("open")
            try c.encode(chapters, forKey: "chapters")
            var place = c.nestedContainer(keyedBy: Key.self, forKey: "at")
            try at(chapter, .word(word), nil, in: &place)
        case .go(let chapter, let target, let flash, let reason):
            try type("go")
            try at(chapter, target, flash, in: &c)
            try c.encodeIfPresent(reason, forKey: "reason")
        case .turn(let dir):
            try type("turn")
            try c.encode(dir, forKey: "dir")
        case .skim(let top, let bottom):
            try type("skim")
            try c.encode(true, forKey: "on")
            try c.encode(top, forKey: "top")
            try c.encode(bottom, forKey: "bottom")
        case .read:
            try type("skim")
            try c.encode(false, forKey: "on")
        case .text(let chapter, let title, let language, let blocks):
            try type("chapter")
            try c.encode(chapter, forKey: "index")
            try c.encode("text", forKey: "kind")
            try c.encodeIfPresent(title, forKey: "title")
            try c.encodeIfPresent(language, forKey: "lang")
            try c.encode(blocks, forKey: "blocks")
        case .epub(let chapter, let title, let language, let xhtml, let base):
            try type("chapter")
            try c.encode(chapter, forKey: "index")
            try c.encode("epub", forKey: "kind")
            try c.encodeIfPresent(title, forKey: "title")
            try c.encodeIfPresent(language, forKey: "lang")
            try c.encode(xhtml, forKey: "xhtml")
            try c.encode(base, forKey: "base")
        case .failed(let chapter, let message, let action):
            try type("chapterError")
            try c.encode(chapter, forKey: "index")
            try c.encode(message, forKey: "message")
            try c.encode(action, forKey: "action")
        case .marks(let items):
            try type("marks")
            try c.encode(items, forKey: "items")
        case .speak(let chapter, let word, let sentence, let playing, let follow):
            try type("speak")
            try c.encode(chapter, forKey: "chapter")
            try c.encode(word, forKey: "word")
            try c.encode([sentence.lowerBound, sentence.upperBound], forKey: "sentence")
            try c.encode(playing, forKey: "playing")
            try c.encode(follow, forKey: "follow")
        case .hush: try type("hush")
        case .ribbon(let on):
            try type("ribbon")
            try c.encode(on, forKey: "on")
        case .ruler(let on):
            try type("ruler")
            try c.encode(on, forKey: "on")
        case .line(let by):
            try type("line")
            try c.encode(by, forKey: "by")
        case .find(let chapter, let text, let ref):
            try type("find")
            try c.encode(chapter, forKey: "chapter")
            try c.encode(text, forKey: "text")
            try c.encode(ref, forKey: "ref")
        case .math(let script, let css):
            try type("mathKit")
            try c.encode(script, forKey: "script")
            try c.encode(css, forKey: "css")
        case .clear: try type("clear")
        case .focus: try type("focus")
        }
    }

    public var json: String {
        guard let data = try? JSONEncoder().encode(self) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// A place on the page, in points from its top left corner.
public struct PageBox: Sendable, Equatable {
    public let left: Double
    public let top: Double
    public let right: Double
    public let bottom: Double
    public init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }
}

public enum PageEvent: Sendable, Equatable {
    /// What is on the screen now.
    public struct Screen: Sendable, Equatable {
        public enum Reason: String, Sendable { case open, turn, go, voice, link, scroll, layout }
        public let chapter: Int
        /// The first and the last word in view.
        public let first: Int
        public let last: Int
        /// This chapter's screens (never shown: a page number is something else).
        public let page: Int
        public let pages: Int
        public let atStart: Bool
        public let atEnd: Bool
        public let reason: Reason
    }

    public struct Selection: Sendable, Equatable {
        public let chapter: Int
        public let start: Int
        public let end: Int
        /// Only when `done`.
        public let text: String
        public let box: PageBox?
        /// The finger has let go.
        public let done: Bool

        public init(chapter: Int, start: Int, end: Int, text: String, box: PageBox?, done: Bool) {
            self.chapter = chapter
            self.start = start
            self.end = end
            self.text = text
            self.box = box
            self.done = done
        }
    }

    /// The page has loaded (again, after its process was killed).
    case hello
    case fault(String)
    case need(Int)
    case needMath
    case tokens(Int, ChapterWords)
    case quiet(Int, [ClosedRange<Int>])
    case screen(Screen)
    /// Word -1: beside the text. `double`: two quick ones, while the voice is open.
    case tap(chapter: Int, word: Int, mouse: Bool, double: Bool)
    case corner
    case leaveSkim
    case select(Selection?)
    case mark(id: String, box: PageBox?)
    case link(href: String, external: Bool, chapter: Int)
    /// A link inside the chapter: this was the first word in view before it.
    case jump(chapter: Int, first: Int)
    case key(String, shift: Bool)
    case pinch(scale: Double, done: Bool)
    case haptic
    case found(ref: Int, chapter: Int, word: Int?)
    /// The first (-1) or the last (1) screen of the document, and on.
    case bounds(Int)
    case retry(Int)

    /// Is this the long one (a whole chapter's words)? Worth reading away from the main thread.
    public static func isLong(_ json: String) -> Bool { json.hasPrefix("{\"type\":\"tokens\"") }

    /// Nil for anything this app has no use for.
    public init?(json: String) {
        guard let m = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], let type = m["type"] as? String else { return nil }
        func int(_ key: String) -> Int? {
            guard let n = (m[key] as? NSNumber)?.doubleValue, n.isFinite, abs(n) < 1e15 else { return nil }
            return Int(n.rounded(.down))
        }
        func flag(_ key: String) -> Bool { (m[key] as? NSNumber)?.boolValue ?? false }
        func box(_ key: String) -> PageBox? {
            guard let b = m[key] as? [String: Any] else { return nil }
            func side(_ k: String) -> Double? { (b[k] as? NSNumber)?.doubleValue }
            guard let l = side("left"), let t = side("top"), let r = side("right"), let e = side("bottom") else { return nil }
            return PageBox(left: l, top: t, right: r, bottom: e)
        }
        func range(_ v: [Any]) -> ClosedRange<Int>? {
            let n = v.compactMap { ($0 as? NSNumber)?.intValue }
            return n.count == 2 && n[0] >= 0 && n[0] <= n[1] ? n[0]...n[1] : nil
        }
        let chapter = int("chapter") ?? 0
        switch type {
        case "hello": self = .hello
        case "fault": self = .fault(m["message"] as? String ?? "")
        case "need": self = .need(chapter)
        case "needMath": self = .needMath
        case "tokens":
            guard let words = m["words"] as? [String] else { return nil }
            var w = ChapterWords()
            w.words = words
            w.paragraphs = (m["pids"] as? [NSNumber] ?? []).map(\.int32Value)
            guard w.paragraphs.count == words.count else { return nil }
            for (i, k) in (m["kinds"] as? [String] ?? []).enumerated() where i < words.count && k != "w" { w.kinds[i] = k == "eq" ? .equation : .picture }
            w.glued = Set((m["glue"] as? [NSNumber] ?? []).map(\.intValue))
            self = .tokens(chapter, w)
        case "quiet": self = .quiet(chapter, (m["ranges"] as? [[Any]] ?? []).compactMap(range))
        case "page":
            self = .screen(Screen(chapter: chapter, first: max(0, int("first") ?? 0), last: max(0, int("last") ?? 0), page: int("page") ?? 0, pages: int("pages") ?? 1,
                                  atStart: flag("atStart"), atEnd: flag("atEnd"), reason: Screen.Reason(rawValue: m["reason"] as? String ?? "") ?? .layout))
        case "tap": self = .tap(chapter: chapter, word: int("word") ?? -1, mouse: flag("mouse"), double: flag("double"))
        case "corner": self = .corner
        case "leaveSkim": self = .leaveSkim
        case "select":
            guard !flag("none"), let start = int("start"), let end = int("end"), start <= end else {
                self = .select(nil)
                return
            }
            self = .select(Selection(chapter: chapter, start: start, end: end, text: m["text"] as? String ?? "", box: box("box"), done: flag("done")))
        case "mark":
            guard let id = m["id"] as? String else { return nil }
            self = .mark(id: id, box: box("box"))
        case "link": self = .link(href: m["href"] as? String ?? "", external: flag("external"), chapter: chapter)
        case "jump": self = .jump(chapter: chapter, first: max(0, int("first") ?? 0))
        case "key": self = .key(m["key"] as? String ?? "", shift: flag("shift"))
        case "pinch":
            guard let scale = (m["scale"] as? NSNumber)?.doubleValue, scale.isFinite else { return nil }
            self = .pinch(scale: scale, done: flag("done"))
        case "haptic": self = .haptic
        case "found":
            let index = int("index") ?? -1
            self = .found(ref: int("ref") ?? 0, chapter: chapter, word: index >= 0 ? index : nil)
        case "bounds": self = .bounds(int("dir") ?? 1)
        case "retry": self = .retry(chapter)
        default: return nil
        }
    }
}
