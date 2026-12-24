import NPCore
import NPReading
import NPTheme
import SwiftUI

/// The page's colours and type, for the page itself and for the few things
/// that are drawn on it (the status line, Listen).
struct ReaderLook: Equatable {
    var page: PageLook
    var face: PageAssets.Face?
    var background: Color
    var text: Color
    var dim: Color
    var link: Color
    var accent: Color
    var accentInk: Color
    var desk: Color
    var line: Color

    var scheme: ColorScheme { page.dark ? .dark : .light }

    /// - Parameter minute: of the day, for the evening's warmth.
    init(theme: NPTheme, settings: ReaderSettings, isEpub: Bool, minute: Int, reduceMotion: Bool) {
        let p = theme.palette
        let own = settings.page.colours
        let paper = own?.background ?? p.surface
        let ink = own?.text ?? p.onSurface
        let quiet = own?.dim ?? p.onSurfaceVariant
        let dark = own?.dark ?? p.dark
        func rgb(_ hex: String) -> Tokens.RGB { Tokens.hexToRgb(hex) ?? Tokens.RGB(128, 128, 128) }
        /// Towards the text a little: the desk around the page, hairlines.
        func shade(_ t: Double) -> String { Tokens.rgbToHex(Tokens.mix(rgb(paper), rgb(ink), t)) }
        let link = Tokens.rgbToHex(Tokens.fitContrast(rgb(p.accentText), rgb(paper)))
        let warmth = settings.warmth(atMinute: minute)

        switch settings.font {
        case .atkinson: face = .atkinson
        case .inter: face = .inter
        case .serif: face = .serif
        case .mono: face = .mono
        case .dyslexic: face = .dyslexic
        case .book where isEpub: face = nil
        case .book, .skin: face = theme.isSignal ? .atkinson : .inter
        }
        page = PageLook(colours: .init(background: paper, text: ink, dim: quiet, link: link, accent: p.accentFill, accentInk: p.accentInk, desk: shade(0.1)),
                        dark: dark, warmth: warmth, fontFamily: face.map { "\"\($0.family)\", system-ui, sans-serif" }, reduceMotion: reduceMotion)
        func warm(_ hex: String) -> Color { Color(token: PageLight.warm(Tokens.rgbToHex(rgb(hex)), warmth)) }
        background = warm(paper)
        text = warm(ink)
        dim = warm(quiet)
        self.link = warm(link)
        accent = Color(token: p.accentFill)
        accentInk = Color(token: p.accentInk)
        desk = Color(token: shade(0.1))
        line = warm(shade(0.2))
    }

    /// Minutes since midnight, here.
    static var minuteNow: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 12) * 60 + (c.minute ?? 0)
    }
}
