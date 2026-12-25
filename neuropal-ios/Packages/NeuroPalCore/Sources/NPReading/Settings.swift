// How the page looks: settings, page colours, columns and margins, night
// warmth. Ported from packages/reader/src/index.js.
import Foundation

/// Page colours. `theme` is the skin's own surface.
public enum PageColour: String, CaseIterable, Codable, Sendable, Identifiable {
    case theme, paper, sepia, dusk, night

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .theme: return "Match the skin"
        case .paper: return "Paper"
        case .sepia: return "Sepia"
        case .dusk: return "Dusk"
        case .night: return "Night"
        }
    }

    /// Nil for `theme`: the skin's surface decides.
    public var colours: (dark: Bool, background: String, text: String, dim: String)? {
        switch self {
        case .theme: return nil
        case .paper: return (false, "#FAFAF7", "#1A1A1A", "#505058")
        case .sepia: return (false, "#F3EBDD", "#2A2418", "#5A4E35")
        case .dusk: return (true, "#1A1614", "#F4EEE9", "#CFC5BD")
        case .night: return (true, "#0E0E0E", "#E4E2E1", "#D0C6C8")
        }
    }
}

/// How the reader looks and behaves on this device. Decoding takes whatever
/// was stored and gives complete, valid settings back.
public struct ReaderSettings: Sendable, Equatable {
    public enum Font: String, CaseIterable, Codable, Sendable {
        case skin
        /// The publisher's own type (EPUB only; elsewhere it reads as `skin`).
        case book
        case atkinson, inter, serif, mono, dyslexic
    }
    public enum Align: String, CaseIterable, Codable, Sendable { case left, justify }
    public enum Margins: String, CaseIterable, Codable, Sendable { case normal, narrow, wide }
    public enum Layout: String, CaseIterable, Codable, Sendable { case auto, one, two, scroll }
    public enum Warmth: String, CaseIterable, Codable, Sendable { case off, evening, always }
    public enum Highlight: String, CaseIterable, Codable, Sendable { case word, sentence, both, none }
    public enum Turn: String, CaseIterable, Codable, Sendable { case slide, fade, none }

    public struct Range: Sendable, Equatable {
        public let min: Double
        public let max: Double
        public let step: Double

        /// The nearest step inside the range.
        public func fit(_ v: Double?, or fallback: Double) -> Double {
            guard let v, v.isFinite else { return fallback }
            let near = (v / step + 0.5).rounded(.down) * step
            return (Swift.min(max, Swift.max(min, near)) * 100 + 0.5).rounded(.down) / 100
        }
    }

    public static let sizes = Range(min: 14, max: 40, step: 1)
    public static let lineHeights = Range(min: 1.2, max: 2.4, step: 0.1)
    public static let letterSpacings = Range(min: 0, max: 0.12, step: 0.02)

    public var font: Font = .skin
    public var size: Double = 20
    public var lineHeight: Double = 1.6
    /// em
    public var letterSpacing: Double = 0
    public var align: Align = .left
    public var margins: Margins = .normal
    public var layout: Layout = .auto
    public var page: PageColour = .theme
    public var warmth: Warmth = .off
    public var highlight: Highlight = .word
    public var ruler = false
    public var turn: Turn = .slide
    public var status: ReadingStatus = .page
    /// Turn the pages with the voice.
    public var follow = true
    /// Android only; kept so the stored settings are the same everywhere.
    public var volumeKeys = false

    public init() {}

    /// em; grows with the letter spacing (0.12 letters → 0.16 words, WCAG
    /// 1.4.12's pair).
    public var wordSpacing: Double { Self.wordSpacing(forLetterSpacing: letterSpacing) }

    public static func wordSpacing(forLetterSpacing em: Double) -> Double {
        (max(0, em) * (4.0 / 3.0) * 1000 + 0.5).rounded(.down) / 1000
    }

    /// How warm the page is now, 0…1.
    public func warmth(atMinute minute: Int) -> Double { PageLight.warmth(warmth, atMinute: minute) }
}

extension ReaderSettings: Codable {
    private enum Key: String, CodingKey {
        case font, size, lineHeight, letterSpacing, align, margins, layout, page, warmth, highlight, ruler, turn, status, follow, volumeKeys
    }

    public init(from decoder: any Decoder) throws {
        self.init()
        guard let c = try? decoder.container(keyedBy: Key.self) else { return }
        func read<T: Decodable>(_ k: Key, _ fallback: T) -> T { (try? c.decode(T.self, forKey: k)) ?? fallback }
        font = read(.font, font)
        size = Self.sizes.fit(try? c.decode(Double.self, forKey: .size), or: size)
        lineHeight = Self.lineHeights.fit(try? c.decode(Double.self, forKey: .lineHeight), or: lineHeight)
        letterSpacing = Self.letterSpacings.fit(try? c.decode(Double.self, forKey: .letterSpacing), or: letterSpacing)
        align = read(.align, align)
        margins = read(.margins, margins)
        layout = read(.layout, layout)
        page = read(.page, page)
        warmth = read(.warmth, warmth)
        highlight = read(.highlight, highlight)
        ruler = read(.ruler, ruler)
        turn = read(.turn, turn)
        status = read(.status, status)
        follow = read(.follow, follow)
        volumeKeys = read(.volumeKeys, volumeKeys)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(font, forKey: .font)
        try c.encode(size, forKey: .size)
        try c.encode(lineHeight, forKey: .lineHeight)
        try c.encode(letterSpacing, forKey: .letterSpacing)
        try c.encode(align, forKey: .align)
        try c.encode(margins, forKey: .margins)
        try c.encode(layout, forKey: .layout)
        try c.encode(page, forKey: .page)
        try c.encode(warmth, forKey: .warmth)
        try c.encode(highlight, forKey: .highlight)
        try c.encode(ruler, forKey: .ruler)
        try c.encode(turn, forKey: .turn)
        try c.encode(status, forKey: .status)
        try c.encode(follow, forKey: .follow)
        try c.encode(volumeKeys, forKey: .volumeKeys)
    }
}

public enum PageLight {
    /// How warm the page is at a time of day, 0…1 (minutes since midnight,
    /// local): nothing until 18:30, full from 22:00 to 05:30, gone by 07:30.
    public static func nightWarmth(atMinute minute: Int) -> Double {
        let m = ((minute % 1440) + 1440) % 1440
        if m >= 1320 || m < 330 { return 1 }
        if m >= 1110 { return Double(m - 1110) / 210 }
        if m < 450 { return Double(450 - m) / 120 }
        return 0
    }

    public static func warmth(_ setting: ReaderSettings.Warmth, atMinute minute: Int) -> Double {
        switch setting {
        case .off: return 0
        case .always: return 1
        case .evening: return nightWarmth(atMinute: minute)
        }
    }

    /// A page or text colour (`#RRGGBB`) with the blue taken down. Both change
    /// together, so the contrast holds.
    public static func warm(_ hex: String, _ warmth: Double) -> String {
        guard hex.utf8.count == 7, hex.hasPrefix("#"), let n = Int(hex.dropFirst(), radix: 16), !hex.contains("-"), !hex.contains("+") else { return hex }
        let w = warmth.isFinite ? min(max(warmth, 0), 1) : 0
        func channel(_ v: Int, _ f: Double) -> String {
            let s = String(Int((Double(v) * f + 0.5).rounded(.down)), radix: 16)
            return s.count < 2 ? "0" + s : s
        }
        return ("#" + channel(n >> 16, 1) + channel((n >> 8) & 255, 1 - 0.09 * w) + channel(n & 255, 1 - 0.3 * w)).uppercased()
    }
}

/// Columns and margins for a page area: lines of at most about 68 letters,
/// two columns when the screen is wide and each still holds 21 em.
public struct PageLayout: Sendable, Equatable, Hashable {
    public let scroll: Bool
    public let columns: Int
    public let columnWidth: Int
    public let gap: Int
    /// The space left and right of the text.
    public let margin: Int

    public init(width: Double, height: Double, size: Double, margins: ReaderSettings.Margins = .normal, layout: ReaderSettings.Layout = .auto) {
        let side: (share: Double, least: Int, measure: Double)
        switch margins {
        case .narrow: side = (0.04, 16, 40)
        case .normal: side = (0.065, 24, 34)
        case .wide: side = (0.1, 36, 27)
        }
        func round(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }
        let w = Swift.max(120, Int(width.rounded(.down)))
        let least = Swift.min(Swift.max(side.least, round(Double(w) * side.share)), Int((Double(w) * 0.2).rounded(.down)))
        scroll = layout == .scroll
        gap = Swift.max(40, round(size * 2.4))
        let measure = round(size * side.measure)
        let half = Int((Double(w - 2 * least - gap) / 2).rounded(.down))
        let wide: Bool
        switch layout {
        case .two: wide = Double(half) >= size * 12
        case .auto: wide = Double(w) > height && w >= 840 && Double(half) >= size * 21
        case .one, .scroll: wide = false
        }
        columns = wide ? 2 : 1
        columnWidth = Swift.min(wide ? half : w - 2 * least, measure)
        margin = Int((Double(w - (columns * columnWidth + (columns - 1) * gap)) / 2).rounded(.down))
    }
}
