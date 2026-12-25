import NPCore
import NPTheme
import SwiftUI

/// Settings, Account: who is signed in, the password, signing out. A server
/// with a single user has no account to sign out of.
public struct AccountSettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    @State private var asksEverywhere = false
    @State private var changingPassword = false
    @State private var deleting = false
    @State private var busy = false
    @State private var trouble: String?
    @State private var said: String?

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let user = session.user, hasAccount {
                VStack(alignment: .leading, spacing: 2) {
                    if let name = user.name, !name.isEmpty { Text(name).font(theme.sectionTitle).foregroundStyle(theme.onSurface) }
                    Text(user.email).font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            } else {
                Text(session.isLocalMode ? "This server has a single user and no sign-in." : "Signed in on this device.")
                    .font(theme.bodyFont).foregroundStyle(theme.onSurface)
            }
            if hasAccount {
                VStack(alignment: .leading, spacing: 0) {
                    row("Change password") { changingPassword = true }
                    row("Sign out") { session.signOut() }
                    row("Sign out on every device", color: theme.error) { asksEverywhere = true }
                }
                .disabled(busy)
                Text("Signing out removes your talk with Pal and the saved documents from this device. Your day stays.")
                    .font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if busy { BusyLabel(text: "Signing out…", busy: true).font(theme.bodyFont) }
            ErrorLine(text: trouble)
            if let said {
                Text(said).font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
                    .onAppear { Announce.say(said) }
            }
            if hasAccount {
                Button("Delete account") { deleting = true }
                    .font(theme.bodyFont)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(minHeight: 48)
                    .buttonStyle(.npRow)
                    .disabled(busy)
                    .padding(.top, 24)
            }
        }
        .onAppear {
            // Mock screenshots only: -NPAccountSheet password | delete.
            guard DebugLaunch.mock, let sheet = DebugLaunch.string("NPAccountSheet") else { return }
            (changingPassword, deleting) = (sheet == "password", sheet == "delete")
        }
        .sheet(isPresented: $deleting) { DeleteAccountSheet().npTheme(theme) }
        .confirmationDialog("Sign out on every device?", isPresented: $asksEverywhere, titleVisibility: .visible) {
            Button("Sign out on every device", role: .destructive) { Task { await signOutEverywhere() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each one, this one too, asks for the password again.")
        }
        .sheet(isPresented: $changingPassword) {
            ChangePasswordSheet { (trouble, said) = (nil, "Password changed. Other devices were signed out.") }.npTheme(theme)
        }
    }

    private func row(_ title: String, color: Color? = nil, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                Text(title).font(theme.rowTitle).foregroundStyle(color ?? theme.onSurface)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            }
            .buttonStyle(.npRow)
            NPHairline()
        }
    }

    /// A real account, not the fixed user of a single-user server.
    private var hasAccount: Bool { !session.isLocalMode && session.user?.email != "local@neuropal.app" }

    private func signOutEverywhere() async {
        (busy, trouble, said) = (true, nil, nil)
        defer { busy = false }
        do {
            try await session.signOutEverywhere()
        } catch APIError.offline {
            trouble = "Can’t reach the server, so the other devices are still signed in. Try again when you’re online."
        } catch {
            trouble = AccountWords.message(for: error)
        }
    }
}

/// What goes with the account, and the password: this can't be undone. When it
/// is done the session ends, and sign-in is there instead of all this.
struct DeleteAccountSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var trouble: String?
    @FocusState private var focus: Field?

    enum Field: Hashable { case password }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your account on \(ServerAddress.label(session.host)) goes, with everything in it: your documents, notes and "
                         + "questions, and your day. So does what this device has of it.")
                        .font(theme.bodyFont).foregroundStyle(theme.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("It happens at once, and nobody can bring it back.").font(theme.rowTitle).foregroundStyle(theme.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                    LabeledField(label: "Password", text: $password, secure: true, problem: problem, contentType: .password, submitLabel: .done,
                                 focus: $focus, id: .password)
                    Button { Task { await delete() } } label: {
                        BusyLabel(text: busy ? "Deleting…" : "Delete my account", busy: busy).frame(maxWidth: .infinity)
                            .foregroundStyle(theme.error)
                    }
                    .buttonStyle(.npSecondary)
                    .disabled(busy || password.isEmpty)
                    ErrorLine(text: trouble)
                }
                .padding(20)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NPBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NPBarTitle("Delete account")
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func delete() async {
        guard !busy else { return }
        (busy, problem, trouble) = (true, nil, nil)
        focus = nil
        defer { busy = false }
        do {
            try await session.deleteAccount(password: password)
            Announce.say("Your account is deleted.")
            dismiss()
        } catch APIError.forbidden {
            problem = "That isn’t your password."
            focus = .password
        } catch APIError.offline {
            trouble = "Can’t reach the server, so nothing was deleted. Try again when you’re online."
        } catch {
            trouble = AccountWords.message(for: error)
        }
    }
}

/// The current password, and the new one twice. The server signs every other
/// device out and gives this one a fresh session.
struct ChangePasswordSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    var onChanged: () -> Void
    @State private var current = ""
    @State private var new = ""
    @State private var again = ""
    @State private var busy = false
    @State private var trouble: String?
    @State private var problems: [Field: String] = [:]
    @FocusState private var focus: Field?

    enum Field: Hashable { case current, new, again }

    static let length = 8...200

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LabeledField(label: "Current password", text: $current, secure: true, problem: problems[.current],
                                 contentType: .password, focus: $focus, id: .current, onSubmit: { focus = .new })
                    LabeledField(label: "New password", text: $new, secure: true, rule: "At least \(Self.length.lowerBound) characters",
                                 problem: problems[.new], contentType: .newPassword, focus: $focus, id: .new, onSubmit: { focus = .again })
                    LabeledField(label: "New password again", text: $again, secure: true, problem: problems[.again],
                                 contentType: .newPassword, submitLabel: .done, focus: $focus, id: .again, onSubmit: { Task { await save() } })
                    Button { Task { await save() } } label: {
                        BusyLabel(text: busy ? "Saving…" : "Save", busy: busy).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.npPrimary)
                    .disabled(busy)
                    ErrorLine(text: trouble)
                    Text("Other devices will be signed out. This one stays signed in.")
                        .font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NPBackground())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                NPBarTitle("Change password")
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
            }
        }
        // What was typed isn't lost to a careless swipe.
        .interactiveDismissDisabled(busy || !(current + new + again).isEmpty)
        .onAppear { focus = .current }
    }

    private func save() async {
        guard !busy else { return }
        (trouble, problems) = (nil, [:])
        if current.isEmpty { return fail(.current, "Type your current password.") }
        if new.count < Self.length.lowerBound { return fail(.new, "Use at least \(Self.length.lowerBound) characters.") }
        if new.count > Self.length.upperBound { return fail(.new, "Use at most \(Self.length.upperBound) characters.") }
        if new != again { return fail(.again, "The two new passwords aren’t the same.") }
        busy = true
        defer { busy = false }
        do {
            try await session.changePassword(current: current, new: new)
            onChanged()
            dismiss()
        } catch is CancellationError {
            // The server took the new password, but this device was signed out
            // (or moved to another server) before the answer came.
            trouble = "Your password was changed. This device was signed out meanwhile: sign in with the new password."
        } catch APIError.server(status: 401, let message) {
            fail(.current, message.isEmpty ? "That isn’t the current password." : AccountWords.sentence(message))
        } catch {
            trouble = AccountWords.message(for: error)
        }
    }

    private func fail(_ field: Field, _ text: String) {
        problems = [field: text]
        focus = field
    }
}
