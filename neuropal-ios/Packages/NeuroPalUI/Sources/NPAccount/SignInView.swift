import NPCore
import NPTheme
import SwiftUI

/// Sign in, or create an account, on a server that has accounts (a single-user
/// server signs in by itself and never shows this). One column, 400 wide;
/// what went wrong stands under the field it belongs to; the server is one
/// line; the calming steps are one tap away without an account.
public struct SignInView: View {
    @Environment(AppSession.self) private var session
    @Environment(AppNavigator.self) private var nav
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    enum Field: Hashable { case name, email, password, invite }
    enum ServerState: Equatable { case checking, ready(AuthConfig), down }

    @State private var creating: Bool
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var inviteCode = ""
    @State private var busy = false
    @State private var trouble: String?
    @State private var problems: [Field: String] = [:]
    @State private var waitUntil: Date?
    @State private var server: ServerState = .checking
    @State private var editingServer: Bool
    @State private var switchingServer = false
    @FocusState private var focus: Field?
    private let serverText: String?

    /// `creatingAccount`: open on "Create your account"; `editingServer`: with
    /// the address open; `serverText`: one already typed (all for screenshots).
    public init(creatingAccount: Bool = false, editingServer: Bool = false, serverText: String? = nil) {
        _creating = State(initialValue: creatingAccount)
        _editingServer = State(initialValue: editingServer || serverText != nil)
        self.serverText = serverText
    }

    public var body: some View {
        GeometryReader { geo in
            ScrollView {
                form
                    .frame(maxWidth: 400)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(NPBackground())
        .task(id: session.host) { await loadConfig() }
    }

    // MARK: The form

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(signingUp ? "Create your account" : "Sign in to NeuroPal")
                .font(theme.pageTitle()).tracking(theme.displayTracking).foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)
            fields
            TimelineView(.periodic(from: .now, by: 1)) { ctx in submitButton(wait: Int(ceil(waitUntil?.timeIntervalSince(ctx.date) ?? 0))) }
            ErrorLine(text: trouble)
            if config.signupOpen {
                Button(signingUp ? "I have an account" : "Create an account") {
                    (trouble, problems) = (nil, [:])
                    creating.toggle()
                }
                .buttonStyle(.npText)
            } else {
                note("New accounts are closed on this server.")
            }
            NPHairline()
            serverPart
            NPHairline()
            Button { nav.open(.calm) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "leaf").foregroundStyle(theme.calm).accessibilityHidden(true)
                    Text("Calming steps").font(theme.buttonFont).foregroundStyle(theme.onSurface)
                }
                .frame(minHeight: 48)
            }
            .buttonStyle(.npRow)
            .accessibilityHint("Works without an account and without a connection")
            note("Your documents and notes are on your own server. Your questions are answered by the AI service it uses.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var fields: some View {
        if signingUp {
            LabeledField(label: "Name", text: $name, prompt: "What should Pal call you?", contentType: .name, capitalization: .words,
                         focus: $focus, id: .name, onSubmit: { focus = .email })
        }
        LabeledField(label: "Email", text: $email, problem: problems[.email], contentType: .username, keyboard: .emailAddress,
                     focus: $focus, id: .email, onSubmit: { focus = .password })
        LabeledField(label: "Password", text: $password, secure: true, rule: signingUp ? "At least \(Self.minPassword) characters" : nil,
                     problem: problems[.password], contentType: signingUp ? .newPassword : .password,
                     submitLabel: signingUp && config.needsInvite ? .next : signingUp ? .join : .go, focus: $focus, id: .password,
                     onSubmit: { if signingUp && config.needsInvite { focus = .invite } else { Task { await submit() } } })
        if signingUp && config.needsInvite {
            LabeledField(label: "Invite code", text: $inviteCode, prompt: "From whoever runs the server", problem: problems[.invite],
                         submitLabel: .join, focus: $focus, id: .invite, onSubmit: { Task { await submit() } })
        }
    }

    private func submitButton(wait: Int) -> some View {
        Button { Task { await submit() } } label: {
            BusyLabel(text: wait > 0 ? "Try again in \(wait) s" : signingUp ? (busy ? "Creating the account…" : "Create account")
                : (busy ? "Signing in…" : "Sign in"), busy: busy)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.npPrimary)
        .disabled(busy || wait > 0 || switchingServer)
    }

    // MARK: Which server

    private var serverPart: some View {
        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 12) {
            line {
                Text(serverLine).font(theme.bodyFont).foregroundStyle(serverDown ? theme.error : theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                HStack(spacing: 16) {
                    if serverDown && !editingServer {
                        Button("Try again") { Task { await loadConfig() } }.buttonStyle(.npText)
                    }
                    Button(editingServer ? "Cancel" : "Change") { editingServer.toggle() }
                        .buttonStyle(.npText)
                        .accessibilityLabel(editingServer ? "Keep this server" : "Change the server")
                        // The server can't change under a sign-in that is on its way.
                        .disabled(busy || session.isAuthenticating || switchingServer)
                }
            }
            if editingServer {
                ServerAddressEditor(preset: serverText, connecting: $switchingServer, onDone: { editingServer = false })
            }
        }
    }

    private var serverDown: Bool { server == .down && !session.isChecking }

    private var serverLine: String {
        let label = ServerAddress.label(session.host)
        return serverDown ? "Can’t reach \(label)" : "Server: \(label)"
    }

    // MARK: State

    static let minPassword = 8

    /// Until the server answers: sign-in, with sign-up by invite.
    private var config: AuthConfig {
        if case .ready(let c) = server { return c }
        return AuthConfig(localMode: false, signup: "invite")
    }

    private var signingUp: Bool { creating && config.signupOpen }

    private func loadConfig() async {
        server = .checking
        let asked = session.host
        do {
            let c = try await session.api.authConfig()
            guard session.host == asked else { return }
            server = .ready(c)
            // A NeuroPal server answered: a newly chosen address is kept.
            session.serverAnswered()
            // A single-user server signs in by itself: back to the session check.
            if c.localMode { await session.recheck() }
        } catch is CancellationError {
        } catch APIError.offline {
            server = .down
        } catch {
            // An older server without /config: sign-in with an invite.
            server = .ready(AuthConfig(localMode: false, signup: "invite"))
        }
    }

    private func submit() async {
        if busy || switchingServer || (waitUntil.map { $0 > Date() } ?? false) { return }
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let invite = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = signingUp
        (trouble, problems) = (nil, [:])
        if mail.isEmpty { problems[.email] = "Type your email." }
        if password.isEmpty {
            problems[.password] = "Type your password."
        } else if new && password.count < Self.minPassword {
            problems[.password] = "Use at least \(Self.minPassword) characters."
        }
        if new && config.needsInvite && invite.isEmpty { problems[.invite] = "This server needs an invite code." }
        if let first = [Field.email, .password, .invite].first(where: { problems[$0] != nil }) {
            focus = first
            return
        }

        busy = true
        focus = nil
        defer { busy = false }
        do {
            if new {
                let given = name.trimmingCharacters(in: .whitespacesAndNewlines)
                try await session.register(email: mail, password: password, name: given.isEmpty ? nil : given,
                                           inviteCode: config.needsInvite ? invite : nil)
            } else {
                try await session.signIn(email: mail, password: password)
            }
            Announce.say(new ? "Account created" : "Signed in")
        } catch is CancellationError {
        } catch APIError.rateLimited(let seconds) {
            let until = Date().addingTimeInterval(TimeInterval(max(1, seconds ?? 30)))
            (waitUntil, trouble) = (until, AccountWords.tooManyTries(seconds))
            Task {
                try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
                if waitUntil == until { (waitUntil, trouble) = (nil, nil) }
            }
        } catch APIError.server(status: 401, let message) {
            problems[.password] = message.isEmpty ? "That email and password don’t match." : AccountWords.sentence(message)
        } catch APIError.forbidden(let message) where new {
            problems[.invite] = message.isEmpty ? "That invite code isn’t right." : AccountWords.sentence(message)
        } catch APIError.server(status: 409, let message) {
            problems[.email] = message.isEmpty ? "That email already has an account." : AccountWords.sentence(message)
        } catch {
            trouble = AccountWords.message(for: error)
        }
    }
}

#Preview("Sign in") {
    SignInView()
        .environment(AppSession(host: URL(string: "https://mock.neuropal.invalid")!, store: MemorySessionStore(),
                                makeAPI: { MockNeuroPalAPI(host: $0, token: nil, latency: .zero) }))
        .environment(AppNavigator())
}
