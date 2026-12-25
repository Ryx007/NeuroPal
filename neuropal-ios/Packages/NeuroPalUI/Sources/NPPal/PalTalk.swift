import NPCore
import NPDay
import NPDayViews
import NPTheme
import NPTokens
import SwiftUI

/// A short talk with Pal (POST /api/pal/chat). Safety first, and offline: a
/// message that sounds like a crisis is never sent; Pal answers on the device
/// with his careful words, the calming steps and people to call. The check
/// sees the message exactly as the server would (`PalLogic.outgoing`). It can
/// miss things, and the page says so.
@MainActor
@Observable
final class TalkModel {
    var draft = ""
    /// Mock screenshots: the text given at launch goes out by itself.
    @ObservationIgnored var sendsAtOnce = false
    @ObservationIgnored var visible = false
    private(set) var sending = false

    func send(day: DayStore, api: any NeuroPalAPI, pal: Appearance.Pal) {
        guard !sending else { return }
        let text: String
        switch PalLogic.outgoing(draft, max: PalLogic.messageMaxChars) {
        case .nothing: return
        case .crisis(let message):
            draft = ""
            day.appendChat(PalChatLine(role: .user, text: message))
            day.appendChat(PalChatLine(role: .pal, text: PalLogic.crisisReply, crisis: true, local: true))
            announce("\(pal.name): \(PalLogic.crisisReply)")
            return
        case .send(let message): text = message
        }
        draft = ""
        let place = day.chatPlace
        let context = PalLogic.chatContext(for: day.day, pal: pal)
        day.appendChat(PalChatLine(role: .user, text: text))
        sending = true
        announce("\(pal.name) is thinking…")
        Task {
            let line: PalChatLine
            do {
                let r = try await api.palChat(message: text, context: context)
                let reply = r.reply.trimmingCharacters(in: .whitespacesAndNewlines)
                line = reply.isEmpty ? PalChatLine(role: .pal, text: Tokens.palSay(pal, "talkError"), local: true)
                    : PalChatLine(role: .pal, text: reply, crisis: r.crisis)
            } catch {
                line = PalChatLine(role: .pal, text: Self.words(for: error, pal: pal), local: true)
            }
            sending = false
            // The answer belongs to the talk it was asked in: once that was
            // cleared, or the person signed out, it goes nowhere.
            if day.appendChat(line, at: place), visible { announce("\(pal.name): \(line.text)") }
        }
    }

    /// What Pal says when the server can't answer (reachable but failing isn't offline).
    private static func words(for error: Error, pal: Appearance.Pal) -> String {
        switch error as? APIError {
        case .offline?: return Tokens.palSay(pal, "talkOffline")
        case .rateLimited?: return "That’s a lot of chat for now. The other tools here still work."
        case .unauthorized?: return "You’re signed out, so chat is off for now. Everything else here works."
        default: return Tokens.palSay(pal, error is URLError ? "talkOffline" : "talkError")
        }
    }
}

/// The talk itself: the person's words on a tint at the right, Pal's plain at the left.
struct TalkPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppSession.self) private var session
    @Environment(AppNavigator.self) private var nav
    let model: TalkModel
    @State private var asksToClear = false
    @State private var said: String?

    private static let shown = 30

    var body: some View {
        let pal = theme.appearance.pal
        VStack(alignment: .leading, spacing: 16) {
            if day.day.currentCheckIn()?.state == .red {
                Button { nav.open(.calm) } label: { NPButtonLabel("Open the calming steps", systemImage: "leaf") }.buttonStyle(.npCalm)
            }
            Text("Talk goes to your NeuroPal server’s AI, with today’s plan. If something sounds like a crisis, \(pal.name) answers on "
                 + "this device and sends nothing. That check can miss things.")
                .font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(day.chat.suffix(Self.shown)) { MessageView(line: $0).id($0.id) }
            if model.sending {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("\(pal.name) is thinking…").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                }
                .accessibilityElement(children: .combine)
            }
            if let said { Text(said).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true) }
            if !day.chat.isEmpty && !model.sending {
                Button("Clear this talk") { asksToClear = true }.buttonStyle(.npText)
                    .confirmationDialog("Clear this talk?", isPresented: $asksToClear, titleVisibility: .visible) {
                        Button("Clear it", role: .destructive, action: clear)
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("It goes from this device and from your server, and can’t come back.")
                    }
            }
        }
        .onAppear {
            model.visible = true
            if model.sendsAtOnce {
                model.sendsAtOnce = false
                model.send(day: day, api: session.api, pal: pal)
            }
        }
        .onDisappear { model.visible = false }
    }

    private func clear() {
        day.clearChat()
        let api = session.api
        Task {
            do {
                try await api.clearPalChat()
                said = "Cleared here and on your server."
            } catch {
                said = "Cleared on this device. Your server couldn’t be reached, so its copy is still there."
            }
            announce(said ?? "")
        }
    }
}

private struct MessageView: View {
    @Environment(\.npTheme) private var theme
    let line: PalChatLine

    var body: some View {
        if line.role == .user {
            Text(line.text).font(theme.bodyFont).foregroundStyle(theme.selectedInk)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.selected))
                .accessibilityLabel("You: \(line.text)")
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else if line.crisis {
            // It is scrolled to the top: clear of the sheet's grip there.
            CrisisAnswer(line.text).padding(.top, 24)
        } else {
            Text(line.text).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(theme.appearance.pal.name): \(line.text)")
                .padding(.trailing, 24)
        }
    }
}

/// Where the message is written: at the bottom, above the keyboard.
struct TalkField: View {
    @Environment(\.npTheme) private var theme
    @Environment(DayStore.self) private var day
    @Environment(AppSession.self) private var session
    @Bindable var model: TalkModel

    var body: some View {
        let pal = theme.appearance.pal
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message to \(pal.name)", text: $model.draft, prompt: theme.prompt("Message \(pal.name)"), axis: .vertical)
                .lineLimit(1...5)
                .npField()
                .submitLabel(.send)
                .onChange(of: model.draft) { old, new in
                    if new == old + "\n" { // a field that grows takes Return as a new line; here it sends
                        model.draft = old
                        send(pal)
                    } else if new.utf16.count > PalLogic.messageMaxChars { // the server counts UTF-16 units
                        model.draft = PalLogic.capUTF16(new, PalLogic.messageMaxChars)
                    }
                }
            NPRoundButton("arrow.up", label: "Send", filled: true) { send(pal) }
                .disabled(PalLogic.collapseWhitespace(model.draft).isEmpty || model.sending)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .background(theme.surface)
        .overlay(alignment: .top) { NPHairline() }
    }

    private func send(_ pal: Appearance.Pal) { model.send(day: day, api: session.api, pal: pal) }
}
