import NPCore
import NPTheme
import NPTokens
import SwiftUI

/// The app's look. Looks are small live pages to tap; colours have names. A
/// tap applies at once, and Undo at the top takes back up to 20 of them. What
/// Pal proposes is shown first and only applied when the person says so.
struct LookSettingsView: View {
    @Environment(ThemeStore.self) private var store
    @Environment(\.npTheme) private var theme
    @State private var past: [Appearance] = []
    @State private var picking: Task<Void, Never>?
    @State private var ask = ""
    @State private var said = ""
    @State private var proposal: Appearance?
    @FocusState private var asking: Bool

    private var current: Appearance { store.appearance }
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 12, alignment: .top)]

    var body: some View {
        ScrollViewReader { proxy in
            page.onChange(of: proposal) { _, next in
                if next != nil { withAnimation(theme.answer) { proxy.scrollTo("offer", anchor: .center) } }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                    .disabled(past.isEmpty)
                    .keyboardShortcut("z", modifiers: .command)
            }
        }
        .sensoryFeedback(.selection, trigger: current)
        .onAppear {
            // Mock screenshots only: -NPSettingsAsk "calm it down".
            if DebugLaunch.mock, let text = DebugLaunch.string("NPSettingsAsk"), !text.isEmpty, proposal == nil {
                ask = text
                submit(text)
            }
        }
        .onDisappear { picking?.cancel() }
    }

    private var page: some View {
        SettingsScroll(SettingsPlace.look.title) {
            NPSection("Signal") {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    if current.skin == .signal && !signalLooks.contains(where: { $0.next.signal == current.signal }) {
                        tile("Yours", current, on: true)
                    }
                    ForEach(signalLooks, id: \.name) { look in
                        tile(look.name, look.next, on: current.skin == .signal && current.signal == look.next.signal)
                    }
                }
            }
            NPSection("Classic") {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(Tokens.tables.classicThemeNames, id: \.self) { name in
                        let next = with { ($0.skin, $0.classic.theme) = (.classic, name) }
                        tile(name.capitalizedFirst, next, on: current.skin == .classic && current.classic.theme == name)
                    }
                }
            }
            colours
            if current.skin == .signal { PlaceLink(place: .lookDetails, title: "Movement, corners and headings") }
            askPal
            VStack(alignment: .leading, spacing: 0) {
                Note("Text size, bold text and reduced motion follow this device’s settings.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.npText)
            }
        }
    }

    // MARK: Looks

    /// The presets, and the two saved looks that aren't one of them already.
    private var signalLooks: [(name: String, next: Appearance)] {
        let presets = Tokens.tables.signalPresets.map { p in (name: p.name, next: with { ($0.skin, $0.signal) = (.signal, p.signal) }) }
        let signal = with { $0.skin = .signal }
        let saved = Tokens.lookNames(.signal).map { (name: $0, next: Tokens.applyLook(signal, $0)) }
        return presets + saved.filter { look in !presets.contains { $0.next.signal == look.next.signal } }
    }

    private func tile(_ name: String, _ next: Appearance, on: Bool) -> some View {
        LookTile(name: name, appearance: next, selected: on) { if !on { apply(next) } }
    }

    // MARK: Colours

    @ViewBuilder private var colours: some View {
        if current.skin == .signal {
            NPSection("Colour") {
                NPFlowLayout(spacing: 12, lineSpacing: 12) {
                    ForEach(Tokens.tables.signalAccents, id: \.value) { a in
                        NPSwatch(hex: a.value, name: a.name, selected: current.signal.acc.uppercased() == a.value.uppercased()) {
                            apply(with { $0.signal.acc = a.value })
                        }
                    }
                }
                ColorPicker(selection: Binding(get: { Color(token: current.signal.acc) }, set: pick), supportsOpacity: false) {
                    Text("Any colour").font(theme.rowTitle).foregroundStyle(theme.onSurface)
                }
                .frame(minHeight: 48)
            }
        } else if current.classic.theme != "contrast" { // black, white and yellow are fixed there
            NPSection("Colour") {
                NPFlowLayout(spacing: 12, lineSpacing: 12) {
                    ForEach(Tokens.tables.classicAccentNames, id: \.self) { name in
                        NPSwatch(hex: Tokens.resolveClassicPalette(theme: current.classic.theme, accent: name).accent, name: name.capitalizedFirst,
                                 selected: current.classic.accent == name) {
                            apply(with { $0.classic.accent = name })
                        }
                    }
                }
            }
        }
    }

    /// The picker reports every colour on the way: the one it rests on counts.
    private func pick(_ color: Color) {
        picking?.cancel()
        picking = Task {
            guard (try? await Task.sleep(for: .milliseconds(350))) != nil, let hex = Self.hex(of: color) else { return }
            apply(with { $0.signal.acc = hex })
        }
    }

    static func hex(of color: Color) -> String? {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        func whole(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return Tokens.rgbToHex(Tokens.RGB(whole(r), whole(g), whole(b)))
    }

    // MARK: Ask Pal

    private var askPal: some View {
        NPSection("Ask \(current.pal.name)") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("Say what should change", text: $ask, prompt: theme.prompt("Less busy, warmer, rounder"))
                        .npField()
                        .focused($asking)
                        .submitLabel(.send)
                        .onSubmit { submit(ask) }
                    NPRoundButton("arrow.up", label: "Ask") { submit(ask) }.disabled(ask.allSatisfy(\.isWhitespace))
                }
                NPFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(["Calm it down", "More contrast", "Warmer"], id: \.self) { text in
                        NPChip(text) {
                            ask = text
                            submit(text)
                        }
                    }
                }
                if !said.isEmpty { Note(said) }
                if let proposal { offer(proposal).id("offer") }
            }
        }
    }

    private func offer(_ next: Appearance) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                LookPreview(appearance: next).frame(width: 132)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Tokens.diffAppearance(current, next)) { row in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(row.k.lowercased().capitalizedFirst).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                            Text(row.to).font(theme.rowTitle).foregroundStyle(theme.onSurface)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(row.k): from \(row.from) to \(row.to)")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            NPFlowLayout(spacing: 16, lineSpacing: 8) {
                Button("Use this look") {
                    apply(next)
                    ask = ""
                }
                .buttonStyle(.npPrimary)
                Button("Not now") { (proposal, said) = (nil, "") }.buttonStyle(.npText)
            }
        }
    }

    private func submit(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        asking = false
        switch Tokens.interpretAppearance(text, current) {
        case .failure(let refusal): (proposal, said) = (nil, refusal.message)
        case .success(let p):
            let changes = Tokens.diffAppearance(current, p.next).count
            proposal = changes == 0 ? nil : p.next
            said = changes == 0 ? "That’s how it looks already." : ""
            if changes > 0 { AccessibilityNotification.Announcement("A look with \(changes) \(changes == 1 ? "change" : "changes") is ready below.").post() }
        }
        if !said.isEmpty { AccessibilityNotification.Announcement(said).post() }
    }

    // MARK: Applying

    private func with(_ change: (inout Appearance) -> Void) -> Appearance {
        var a = current
        change(&a)
        return a
    }

    private func apply(_ next: Appearance) {
        guard next != current else { return }
        past = Array((past + [current]).suffix(20))
        (proposal, said) = (nil, "")
        store.apply(next)
    }

    /// Only the look goes back: Pal and Home have changed elsewhere, if at all.
    private func undo() {
        guard let old = past.popLast() else { return }
        store.apply(with { ($0.skin, $0.classic, $0.signal) = (old.skin, old.classic, old.signal) })
        AccessibilityNotification.Announcement("Undone").post()
    }
}

/// Signal in detail.
struct LookDetailsView: View {
    @Environment(ThemeStore.self) private var store

    private static let edges = ["None", "Fine", "Strong", "Heavy"]

    var body: some View {
        let s = store.appearance.signal
        SettingsScroll(SettingsPlace.lookDetails.title) {
            choice("Base", "base", s.base) { $0.base = $1 }
            choice("Movement", "motion", s.motion) { $0.motion = $1 }
            choice("Pattern on Home", "field", s.field) { $0.field = $1 }
            choice("Corners", "corners", s.corners) { $0.corners = $1 }
            choice("Headings", "type", s.type) { $0.type = $1 }
            NPChoiceRow("Edges and shadows", options: Tokens.tables.signalBrutalityLevels.map { (value: $0, label: Self.edges[min($0, 3)]) },
                        selection: s.brutality) { v in store.update { $0.signal.brutality = v } }
        }
    }

    private func choice(_ title: String, _ key: String, _ selection: String, _ set: @escaping (inout Appearance.Signal, String) -> Void) -> some View {
        NPChoiceRow(title, options: Tokens.tables.options(key).map { (value: $0, label: $0) }, selection: selection) { v in
            store.update { set(&$0.signal, v) }
        }
    }
}
