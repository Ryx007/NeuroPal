import NPCore
import NPTheme
import SwiftUI

/// The server's address, to change: in sign-in, and in Settings under
/// Advanced. Nothing changes until a NeuroPal server answers there; a plain
/// http:// address says before it is used what that means. The first request to
/// a server at home makes iOS ask about the local network, and fails until
/// that is answered, so this goes on trying for a while and can be stopped.
struct ServerAddressEditor: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    /// An address already typed in (screenshots).
    var preset: String?
    /// True while the new address is tried: the sign-in screen holds its own button.
    @Binding var connecting: Bool
    var onDone: () -> Void
    @State private var text = ""
    @State private var filled = false
    @State private var problem: String?
    @State private var search: Task<Void, Never>?
    @FocusState private var focus: Field?

    enum Field: Hashable { case address }

    init(preset: String? = nil, connecting: Binding<Bool> = .constant(false), onDone: @escaping () -> Void = {}) {
        self.preset = preset
        _connecting = connecting
        self.onDone = onDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledField(label: "Server address", text: $text, prompt: ServerAddress.defaultHost.absoluteString, problem: problem,
                         contentType: .URL, keyboard: .URL, submitLabel: .go, focus: $focus, id: .address, onSubmit: connect)
                .disabled(connecting)
            if notEncrypted {
                Text("This address isn’t encrypted: anyone on the same network can read what the app sends, your password too. Use it only "
                     + "on a network you trust.")
                    .font(theme.secondLine).foregroundStyle(theme.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if connecting {
                HStack(spacing: 12) {
                    BusyLabel(text: "Looking for the server…", busy: true).font(theme.bodyFont).foregroundStyle(theme.onSurface)
                    Spacer(minLength: 0)
                    Button("Stop") { search?.cancel() }.buttonStyle(.npText)
                }
                if atHome {
                    Text("If iOS asks whether NeuroPal may find devices on your local network, allow it.")
                        .font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                NPFlowLayout(spacing: 16, lineSpacing: 8) {
                    Button("Connect", action: connect).buttonStyle(.npSecondary)
                    if AppSession.origin(session.host) != AppSession.origin(ServerAddress.defaultHost) {
                        Button("Use \(ServerAddress.label(ServerAddress.defaultHost))") {
                            text = ServerAddress.defaultHost.absoluteString
                            connect()
                        }
                        .buttonStyle(.npText)
                    }
                }
                .disabled(session.isAuthenticating)
            }
        }
        .onAppear {
            guard !filled else { return }
            filled = true
            text = preset ?? session.host.absoluteString
        }
        .onChange(of: text) { _, _ in problem = nil }
        .onChange(of: notEncrypted) { _, on in if on { Announce.say("This address isn’t encrypted.") } }
        .onDisappear { search?.cancel() }
    }

    private var typed: URL? { try? ServerAddress.parse(text) }
    private var atHome: Bool { typed.map(ServerAddress.isOnLocalNetwork) == true }
    /// http:// to this device itself never crosses a network.
    private var notEncrypted: Bool { typed.map { ServerAddress.isUnencrypted($0) && ServerAddress.kind(of: $0) != .loopback } == true }

    private func connect() {
        guard !connecting, !session.isAuthenticating else { return }
        switch ServerAddress.validate(text) {
        case .failure(let p):
            problem = p.errorDescription
            focus = .address
        case .success(let url):
            text = url.absoluteString
            problem = nil
            focus = nil
            if url == session.host { return onDone() }
            connecting = true
            search = Task {
                await reach(url)
                connecting = false
            }
        }
    }

    private func reach(_ url: URL) async {
        // The built-in address is known to be a NeuroPal server.
        if !AppSession.isDefault(url), await !session.serverAnswers(at: url, patience: .seconds(20)) {
            guard !Task.isCancelled else { return }
            problem = "No NeuroPal server answered at \(ServerAddress.label(url)). "
                + (ServerAddress.isOnLocalNetwork(url)
                    ? "Check that it is on, and that NeuroPal is allowed under Settings, Privacy & Security, Local Network."
                    : "Check the address.")
            focus = .address
            return
        }
        // A sign-in started meanwhile finishes on the server it began with.
        guard !Task.isCancelled, !session.isAuthenticating else { return }
        await session.switchHost(url)
        onDone()
    }
}

/// Settings, Advanced: which server the app talks to.
public struct ServerSettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    @State private var changing = false

    public init() {}

    public var body: some View {
        NPSection("Server", trailing: {
            Button(changing ? "Cancel" : "Change") { changing.toggle() }.buttonStyle(.npText)
                .accessibilityLabel(changing ? "Cancel" : "Change the server")
        }) {
            VStack(alignment: .leading, spacing: 16) {
                Text(ServerAddress.label(session.host)).font(theme.bodyFont).foregroundStyle(theme.onSurface).textSelection(.enabled)
                if changing {
                    ServerAddressEditor(onDone: { changing = false })
                    Text("Another server has its own accounts: you sign in there.").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
