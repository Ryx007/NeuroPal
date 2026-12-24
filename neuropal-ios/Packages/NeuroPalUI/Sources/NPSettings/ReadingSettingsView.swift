import AVFoundation
import NPTheme
import SwiftUI

/// How reading aloud sounds: the voice, the speed, the pitch. How a page
/// looks is set in the reader, where it can be seen.
struct ReadingSettingsView: View {
    @Environment(AppPreferences.self) private var prefs
    @State private var speaker = NPSpeaker()

    var body: some View {
        @Bindable var prefs = prefs
        SettingsScroll(SettingsPlace.reading.title) {
            PlaceLink(place: .voices, value: prefs.voiceIdentifier.flatMap { AVSpeechSynthesisVoice(identifier: $0)?.name } ?? "The device’s own")
            SettingSlider(title: "Speed", value: $prefs.wordsPerMinute, range: AppPreferences.wordsPerMinuteRange, step: 10) {
                "\(Int($0)) words a minute"
            }
            SettingSlider(title: "Pitch", value: $prefs.pitch, range: 0.5...2, step: 0.05) {
                abs($0 - 1) < 0.01 ? "Normal" : $0 < 1 ? "\(Int(((1 - $0) * 100).rounded())) % lower" : "\(Int((($0 - 1) * 100).rounded())) % higher"
            }
            Button {
                if speaker.speaking { speaker.stop() } else {
                    speaker.say("The noise of the light falls below that of the vacuum, at certain phases of the field.",
                                voice: prefs.voiceIdentifier, rate: prefs.speechRate, pitch: Float(prefs.pitch))
                }
            } label: {
                NPButtonLabel(speaker.speaking ? "Stop" : "Hear it", systemImage: speaker.speaking ? "stop.fill" : "speaker.wave.2")
            }
            .buttonStyle(.npSecondary)
        }
        .onDisappear { speaker.stop() }
    }
}

/// Every installed voice: the device's language first, the others folded.
struct VoiceListView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @State private var speaker = NPSpeaker()
    @State private var groups: [VoiceDirectory.Group] = []
    @State private var preferred = 0
    @State private var open: Set<String> = []

    var body: some View {
        SettingsScroll(SettingsPlace.voices.title) {
            VStack(alignment: .leading, spacing: 0) {
                row(id: nil, name: "The device’s own", sub: "")
                NPHairline()
                ForEach(groups.prefix(preferred)) { voices($0) }
            }
            Note("Voices marked Enhanced or Premium sound the most natural. Get them in the Settings app, under Accessibility, Spoken Content, Voices.")
            if groups.count > preferred {
                NPSection("Other languages") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups.dropFirst(preferred)) { group in
                            DisclosureGroup(isExpanded: Binding(get: { open.contains(group.id) },
                                                                set: { if $0 { open.insert(group.id) } else { open.remove(group.id) } })) {
                                voices(group)
                            } label: {
                                Text(group.title).font(theme.bodyFont).foregroundStyle(theme.onSurface).frame(minHeight: 48)
                            }
                            .tint(theme.onSurfaceVariant)
                            NPHairline()
                        }
                    }
                }
            }
        }
        .task {
            groups = await Task.detached { VoiceDirectory.groups() }.value
            preferred = VoiceDirectory.preferredCount(groups)
            // The chosen voice is in sight, whatever its language.
            if let g = groups.dropFirst(preferred).first(where: { $0.voices.contains { $0.id == prefs.voiceIdentifier } }) { open.insert(g.id) }
        }
        .onDisappear { speaker.stop() }
    }

    private func voices(_ group: VoiceDirectory.Group) -> some View {
        ForEach(group.voices) { v in
            row(id: v.id, name: v.name, sub: [v.region, v.quality].filter { !$0.isEmpty }.joined(separator: ", "))
            NPHairline()
        }
    }

    private func row(id: String?, name: String, sub: String) -> some View {
        let on = prefs.voiceIdentifier == id
        return HStack(spacing: 8) {
            Button { prefs.voiceIdentifier = id } label: {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accentText)
                        .opacity(on ? 1 : 0)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name).font(on ? theme.rowTitle : theme.bodyFont).foregroundStyle(theme.onSurface)
                        if !sub.isEmpty { Text(sub).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .frame(minHeight: 52)
            }
            .buttonStyle(.npRow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(sub)
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            Button {
                speaker.say("This is how your books will sound.", voice: id, rate: prefs.speechRate, pitch: Float(prefs.pitch))
            } label: {
                Image(systemName: "speaker.wave.2").font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant).frame(width: 48, height: 48)
            }
            .buttonStyle(.npRow)
            .accessibilityLabel("Hear \(name)")
        }
    }
}
