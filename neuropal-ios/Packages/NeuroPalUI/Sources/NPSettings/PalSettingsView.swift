import NPDay
import NPTheme
import NPTokens
import SwiftUI

/// Pal: his name, how he talks and sounds, his look, his bubble.
struct PalSettingsView: View {
    @Environment(ThemeStore.self) private var store
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @State private var name = ""
    @State private var speaker = NPSpeaker()
    @FocusState private var naming: Bool

    var body: some View {
        let pal = store.appearance.pal
        SettingsScroll(SettingsPlace.pal.title) {
            HStack(spacing: 16) {
                PalAvatar(pal: pal, palette: theme.palette, size: 72, motion: theme.motionLevel)
                Text(Tokens.palSay(pal, "helloOkay")).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("\(pal.name): \(Tokens.palSay(pal, "helloOkay"))")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Name").font(theme.rowTitle).foregroundStyle(theme.onSurface).accessibilityHidden(true)
                TextField("Pal", text: $name)
                    .npField()
                    .focused($naming)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .onSubmit(saveName)
                    .onChange(of: name) { _, v in if v.count > 14 { name = String(v.prefix(14)) } }
                    .onChange(of: naming) { _, on in if !on { saveName() } }
                    .accessibilityLabel("Name, up to 14 letters")
            }
            NPChoiceRow("How he talks", options: Tokens.tables.palTalk.map { (value: $0.name, label: $0.name) }, selection: pal.talk) { v in
                store.update { $0.pal.talk = v }
            }
            VStack(alignment: .leading, spacing: 12) {
                NPChoiceRow("Voice", options: Tokens.tables.palVoices.map { (value: $0.name, label: $0.name) }, selection: pal.voice) { v in
                    store.update { $0.pal.voice = v }
                }
                Button(action: hear) {
                    NPButtonLabel(speaker.speaking ? "Stop" : "Hear it", systemImage: speaker.speaking ? "stop.fill" : "speaker.wave.2")
                }
                .buttonStyle(.npSecondary)
            }
            PlaceLink(place: .palLook, value: "\(pal.shape), \(pal.colour.lowercased())")
            VStack(alignment: .leading, spacing: 16) {
                SettingToggle(title: "Points you to people", note: "When you seem stuck, he suggests a person before more chat.",
                              isOn: Binding(get: { pal.people }, set: { v in store.update { $0.pal.people = v } }))
                if UIDevice.current.userInterfaceIdiom == .phone {
                    SettingToggle(title: "Bubble on every screen", note: "Without it, he still shows while he sits with you.",
                                  isOn: Binding(get: { !prefs.palBubbleHidden }, set: { prefs.palBubbleHidden = !$0 }))
                }
            }
        }
        .onAppear { name = pal.name }
        .onChange(of: pal.name) { _, n in if !naming { name = n } }
        .onDisappear {
            saveName()
            speaker.stop()
        }
    }

    private func saveName() {
        let given = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(14))
        name = given.isEmpty ? "Pal" : given
        if name != store.appearance.pal.name { store.update { $0.pal.name = name } }
    }

    private func hear() {
        if speaker.speaking { return speaker.stop() }
        let pal = store.appearance.pal
        let v = Tokens.palVoice(pal.voice)
        // The tokens' rate is 1 for normal; AVSpeech's normal is 0.5.
        speaker.say(Tokens.palLine(pal, task: "your notes"), rate: Float(0.5 * v.rate), pitch: Float(v.pitch))
    }
}

/// Pal's shape, colour and face. He stays in sight while they change.
struct PalLookView: View {
    @Environment(ThemeStore.self) private var store
    @Environment(\.npTheme) private var theme

    var body: some View {
        let pal = store.appearance.pal
        SettingsScroll(SettingsPlace.palLook.title) {
            choice("Shape", Tokens.tables.palShapes.map(\.name), pal.shape) { $0.shape = $1 }
            VStack(alignment: .leading, spacing: 8) {
                Text("Colour").font(theme.rowTitle).foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
                NPFlowLayout(spacing: 12, lineSpacing: 12) {
                    ForEach(Tokens.tables.palColours, id: \.name) { c in
                        NPSwatch(hex: c.value, name: c.name, selected: pal.colour == c.name) { store.update { $0.pal.colour = c.name } }
                    }
                }
            }
            choice("Eyes", Tokens.tables.palEyes, pal.eyes) { $0.eyes = $1 }
            choice("Mouth", Tokens.tables.palMouths, pal.mouth) { $0.mouth = $1 }
            choice("Extras", Tokens.tables.palExtras, pal.extra) { $0.extra = $1 }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            PalAvatar(pal: pal, palette: theme.palette, size: 104, motion: theme.motionLevel,
                      accessibilityLabel: Tokens.palDescription(pal))
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(theme.surface)
                .overlay(alignment: .bottom) { NPHairline() }
        }
    }

    private func choice(_ title: String, _ options: [String], _ selection: String,
                        _ set: @escaping (inout Appearance.Pal, String) -> Void) -> some View {
        NPChoiceRow(title, options: options.map { (value: $0, label: $0) }, selection: selection) { v in store.update { set(&$0.pal, v) } }
    }
}
