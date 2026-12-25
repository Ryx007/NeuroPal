import GameController
import NPCore
import NPReading
import NPTheme
import SwiftUI
import UIKit

/// How the page looks: text, light, focus. The page stays in sight, and
/// every change shows on it at once.
struct DisplayPanel: View {
    enum Tab: String, CaseIterable { case text = "Text", light = "Light", focus = "Focus" }

    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    @State private var tab: Tab
    @State private var brightness = ScreenLight.now

    init(session: ReaderSession) {
        self.session = session
        _tab = State(initialValue: ReaderLaunch.show == "light" ? .light : ReaderLaunch.show == "focus" ? .focus : .text)
    }

    var body: some View {
        @Bindable var store = session.store
        VStack(spacing: 0) {
            PanelHead(title: "Display") { session.panel = nil }
            Picker("Show", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    switch tab {
                    case .text: text($store.settings)
                    case .light: light($store.settings)
                    case .focus: focus($store.settings)
                    }
                    Button("Reset all display options", action: reset).buttonStyle(.npText)
                }
                .padding(20)
            }
        }
    }

    private func reset() {
        let before = session.store.settings
        session.store.settings = ReaderSettings()
        session.say("Display options reset.") { session.store.settings = before }
    }

    // MARK: Text

    @ViewBuilder
    private func text(_ s: Binding<ReaderSettings>) -> some View {
        StepRow(title: "Size", value: "\(Int(s.wrappedValue.size))", spoken: "\(Int(s.wrappedValue.size)) points", number: fitted(s.size, ReaderSettings.sizes), range: 14...40, step: 1)
        VStack(alignment: .leading, spacing: 8) {
            Text("Font").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            NPFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(fonts, id: \.font) { f in
                    Button { s.wrappedValue.font = f.font } label: {
                        Text(f.name).font(f.face.map { .custom($0, size: 16, relativeTo: .body) } ?? theme.bodyFont)
                    }
                    .buttonStyle(ChoiceStyle(chosen: s.wrappedValue.font == f.font))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Font")
        StepRow(title: "Line spacing", value: String(format: "%.1f", s.wrappedValue.lineHeight), spoken: String(format: "%.1f", s.wrappedValue.lineHeight),
                number: fitted(s.lineHeight, ReaderSettings.lineHeights), range: 1.2...2.4, step: 0.1)
        StepRow(title: "Letter spacing", value: s.wrappedValue.letterSpacing == 0 ? "None" : "\(Int((s.wrappedValue.letterSpacing * 100).rounded())) %",
                spoken: "\(Int((s.wrappedValue.letterSpacing * 100).rounded())) percent", number: fitted(s.letterSpacing, ReaderSettings.letterSpacings), range: 0...0.12, step: 0.02)
        NPChoiceRow("Align", options: [(ReaderSettings.Align.left, "Left"), (.justify, "Justified")], value: s.align)
        NPChoiceRow("Margins", options: [(ReaderSettings.Margins.narrow, "Narrow"), (.normal, "Normal"), (.wide, "Wide")], value: s.margins)
        NPChoiceRow("Layout", options: [(ReaderSettings.Layout.auto, "Auto"), (.one, "One page"), (.two, "Two pages"), (.scroll, "Scroll")], value: s.layout)
    }

    private func fitted(_ value: Binding<Double>, _ range: ReaderSettings.Range) -> Binding<Double> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = range.fit($0, or: value.wrappedValue) })
    }

    /// Each name in its own face.
    private var fonts: [(font: ReaderSettings.Font, name: String, face: String?)] {
        var list: [(ReaderSettings.Font, String, String?)] = [
            (.skin, "As the app", nil), (.atkinson, "Atkinson", "AtkinsonHyperlegible-Regular"), (.inter, "Inter", "Inter-Regular"),
            (.serif, "Lora", "Lora-Regular"), (.mono, "Mono", "JetBrainsMono-Regular"), (.dyslexic, "OpenDyslexic", nil),
        ]
        if session.isEpub { list.insert((.book, "The book’s own", nil), at: 1) }
        return list
    }

    // MARK: Light

    @ViewBuilder
    private func light(_ s: Binding<ReaderSettings>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Brightness").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            HStack(spacing: 10) {
                Image(systemName: "sun.min").foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
                Slider(value: $brightness, in: 0.02...1).tint(theme.accentText).frame(minHeight: 48)
                    .accessibilityLabel("Brightness")
                    .onChange(of: brightness) { _, now in ScreenLight.set(now) }
                Image(systemName: "sun.max").foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Page colour").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            NPFlowLayout(spacing: 6, lineSpacing: 10) {
                ForEach(PageColour.allCases) { c in swatch(c, s) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Page colour")
        NPChoiceRow("Night warmth", options: [(ReaderSettings.Warmth.off, "Off"), (.evening, "In the evening"), (.always, "Always")], value: s.warmth)
    }

    private func swatch(_ c: PageColour, _ s: Binding<ReaderSettings>) -> some View {
        let on = s.wrappedValue.page == c
        let paper = c.colours.map { Color(token: $0.background) } ?? theme.surface
        let ink = c.colours.map { Color(token: $0.text) } ?? theme.onSurface
        return Button { s.wrappedValue.page = c } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(paper)
                    .overlay(Text("Aa").font(theme.font(.bodySemi, size: 17, relativeTo: .body)).foregroundStyle(ink))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? theme.accentText : theme.outlineVariant, lineWidth: on ? 3 : 1))
                    .frame(width: 58, height: 52)
                Text(c == .theme ? "As the app" : c.label).font(theme.footnote).foregroundStyle(on ? theme.selectedInk : theme.onSurface).lineLimit(2).multilineTextAlignment(.center)
            }
            .frame(minWidth: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(c.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Focus

    @ViewBuilder
    private func focus(_ s: Binding<ReaderSettings>) -> some View {
        NPChoiceRow("Mark while listening", options: [(ReaderSettings.Highlight.word, "Word"), (.sentence, "Sentence"), (.both, "Both"), (.none, "Nothing")], value: s.highlight)
        switchRow("Turn pages with the voice", s.follow)
        switchRow("Reading ruler", s.ruler)
        NPChoiceRow("Page turn", options: [(ReaderSettings.Turn.slide, "Slide"), (.fade, "Fade"), (.none, "None")], value: s.turn)
        NPChoiceRow("Under the page", options: [(ReadingStatus.page, "Page"), (.chapter, "Left in chapter"), (.book, "Left in book"), (.percent, "Percent"), (.none, "Nothing")], value: s.status)
        if GCKeyboard.coalesced != nil {
            switchRow("One-key shortcuts", Binding(get: { session.store.singleKeys }, set: { session.store.singleKeys = $0 }))
        }
    }

    private func switchRow(_ title: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { Text(title).font(theme.bodyFont).foregroundStyle(theme.onSurface) }
            .tint(theme.accentFill)
            .frame(minHeight: 48)
    }
}

/// The screen's own brightness: the reader's while a book is in front of the
/// person, the phone's again whenever it isn't.
@MainActor
enum ScreenLight {
    private static var before: CGFloat?
    private static var ours: CGFloat?

    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    static var now: Double { Double(screen?.brightness ?? 0.5) }

    static func set(_ value: Double) {
        guard let screen, abs(screen.brightness - value) > 0.004 else { return }
        if before == nil { before = screen.brightness }
        screen.brightness = value
        ours = screen.brightness
    }

    /// The app goes to the background. (What the person has changed elsewhere meanwhile stays.)
    static func rest() {
        if let before, let ours, let screen, abs(screen.brightness - ours) < 0.02 { screen.brightness = before }
        before = nil
    }

    static func comeBack() { if let ours { set(ours) } }

    /// The book is closed.
    static func giveBack() {
        rest()
        ours = nil
    }
}
