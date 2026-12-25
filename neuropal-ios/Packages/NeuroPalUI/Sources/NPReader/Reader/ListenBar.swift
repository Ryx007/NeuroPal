import NPCore
import NPReading
import NPTheme
import SwiftUI

/// While listening: one slim row under the page. Back and forward a
/// sentence, play and pause, the speed, the sleep timer, more.
struct ListenBar: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    let session: ReaderSession

    var body: some View {
        HStack(spacing: 0) {
            Button { session.stepVoice(by: -1, paragraph: false) } label: { Label("Back a sentence", systemImage: "gobackward") }
                .buttonStyle(BarButtonStyle())
            Button { session.toggleVoice() } label: {
                Group {
                    if session.voiceIsWaiting {
                        ProgressView().tint(theme.accentInk)
                    } else {
                        Image(systemName: session.player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(theme.accentInk)
                    }
                }
                .frame(width: 46, height: 46)
                .background(theme.accentFill, in: Circle())
                .frame(width: 54, height: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.voiceIsWaiting ? "Waiting for the next part" : session.player.isPlaying ? "Pause" : "Play")
            Button { session.stepVoice(by: 1, paragraph: false) } label: { Label("Forward a sentence", systemImage: "goforward") }
                .buttonStyle(BarButtonStyle())
            Spacer(minLength: 0)
            speed
            sleep
            Button { session.toggle(.voice) } label: { Label("Voice and more", systemImage: "ellipsis") }
                .buttonStyle(BarButtonStyle(chosen: session.panel == .voice))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .frame(maxWidth: 620)
        .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: theme.isSignal ? min(20, theme.radiusControl) : 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.isSignal ? min(20, theme.radiusControl) : 28, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Listening")
    }

    private var speed: some View {
        Menu {
            ForEach([120, 140, 160, 180, 200, 220, 250, 280, 320, 360, 400], id: \.self) { wpm in
                Button { prefs.wordsPerMinute = Double(wpm) } label: {
                    if Int(prefs.wordsPerMinute) == wpm { Label("\(wpm) words a minute", systemImage: "checkmark") } else { Text("\(wpm) words a minute") }
                }
            }
        } label: {
            Text("\(Int(prefs.wordsPerMinute))")
                .font(theme.font(.bodySemi, size: 16, relativeTo: .body))
                .monospacedDigit()
                .foregroundStyle(theme.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: 52, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Speed")
        .accessibilityValue("\(Int(prefs.wordsPerMinute)) words a minute")
    }

    private var sleep: some View {
        Menu {
            Section("Stop listening after") {
                ForEach([5, 10, 15, 25], id: \.self) { m in
                    Button("\(m) minutes") { session.setSleep(.minutes(m, until: Date().addingTimeInterval(Double(m) * 60))) }
                }
                if !session.contents.isEmpty { Button("The end of the chapter") { session.setSleep(.chapter) } }
            }
            if session.sleep != nil { Button("No timer", role: .destructive) { session.setSleep(nil) } }
        } label: {
            Group {
                if case .minutes(_, let until) = session.sleep {
                    Text(timerInterval: Date()...max(Date(), until), countsDown: true)
                        .font(theme.font(.bodySemi, size: 13, relativeTo: .footnote))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Image(systemName: session.sleep == .chapter ? "moon.zzz.fill" : "moon.zzz").font(.system(size: 19, weight: .medium))
                }
            }
            .foregroundStyle(session.sleep == nil ? theme.onSurface : theme.selectedInk)
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Sleep timer")
        .accessibilityValue(session.sleep == nil ? "Off" : session.sleep == .chapter ? "At the end of the chapter" : "On")
    }
}

/// The voice and its pitch, what it does with equations, and the end of listening.
struct VoicePanel: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let session: ReaderSession
    @State private var groups: [VoiceDirectory.Group] = []
    @State private var allLanguages = false

    private var language: String { VoiceDirectory.base(session.book?.language ?? AVLanguage.device) }
    private var chosen: String? { session.store.voices[language] ?? prefs.voiceIdentifier }

    var body: some View {
        @Bindable var prefs = prefs
        @Bindable var store = session.store
        VStack(spacing: 0) {
            PanelHead(title: "Listening") { session.panel = nil }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // (VoiceOver has two taps of its own; there it is Read from here, in a selection.)
                    if !voiceOver { Text("Tap a word twice to hear it from there.").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
                    StepRow(title: "Speed", value: "\(Int(prefs.wordsPerMinute)) words a minute", spoken: "\(Int(prefs.wordsPerMinute)) words a minute",
                            number: $prefs.wordsPerMinute, range: AppPreferences.wordsPerMinuteRange, step: 10)
                    StepRow(title: "Pitch", value: String(format: "%.1f", prefs.pitch), spoken: String(format: "%.1f", prefs.pitch), number: $prefs.pitch, range: 0.5...2, step: 0.1)
                    NPChoiceRow("Equations", options: [(SpokenText.Equations.name, "Say “equation”"), (.read, "Read them out"), (.skip, "Skip them")], value: $store.equations)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Voice").font(theme.sectionTitle).foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
                        ForEach(groups.filter { allLanguages || $0.id == language }) { group in
                            if allLanguages { Text(group.title).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).padding(.top, 10) }
                            ForEach(group.voices) { voice in row(voice) }
                        }
                        if groups.isEmpty { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
                        if groups.count > 1 {
                            Button(allLanguages ? "Only this document’s language" : "Voices for other languages") { allLanguages.toggle() }.buttonStyle(.npText)
                        }
                        Text("More voices: Settings, Accessibility, Read & Speak, Voices.").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                    }
                    if session.isListening {
                        Button("Stop listening") {
                            session.panel = nil
                            session.stopListening()
                        }
                        .buttonStyle(.npSecondary)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(20)
            }
        }
        .task {
            let first = session.book?.language.map { [$0] } ?? []
            groups = await Task.detached { VoiceDirectory.groups(preferring: first) }.value
        }
    }

    private func row(_ voice: VoiceDirectory.Voice) -> some View {
        let on = chosen == voice.id
        return Button {
            session.store.voices[VoiceDirectory.base(voice.language)] = voice.id
            if VoiceDirectory.base(voice.language) == language { prefs.voiceIdentifier = voice.id }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(voice.name).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                    Text([voice.region, voice.quality].filter { !$0.isEmpty }.joined(separator: ", ")).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                }
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(theme.accentText) }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
    }
}

enum AVLanguage {
    static var device: String { Locale.preferredLanguages.first ?? "en" }
}

/// A number with − and + (48 points each) and a slider between them.
struct StepRow: View {
    @Environment(\.npTheme) private var theme
    let title: String
    let value: String
    let spoken: String
    @Binding var number: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                Spacer()
                Text(value).font(theme.font(.bodySemi, size: 16, relativeTo: .body)).monospacedDigit().foregroundStyle(theme.onSurface)
            }
            .accessibilityHidden(true)
            HStack(spacing: 4) {
                button(-1, "minus", "Less")
                Slider(value: $number, in: range, step: step).tint(theme.accentText).accessibilityLabel(title).accessibilityValue(spoken)
                button(1, "plus", "More")
            }
        }
    }

    private func button(_ by: Double, _ symbol: String, _ name: String) -> some View {
        Button { number = min(range.upperBound, max(range.lowerBound, ((number / step).rounded() + by) * step)) } label: { Label("\(title): \(name.lowercased())", systemImage: symbol) }
            .buttonStyle(BarButtonStyle())
            .disabled(by < 0 ? number <= range.lowerBound + step / 10 : number >= range.upperBound - step / 10)
    }
}
