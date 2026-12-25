import NPCore
import NPTheme
import SwiftUI

/// A field with its name above it, and under it its rule or what went wrong
/// with it. A password has an eye button inside the field.
struct LabeledField<Focus: Hashable>: View {
    @Environment(\.npTheme) private var theme
    let label: String
    @Binding var text: String
    var prompt = ""
    var secure = false
    var rule: String?
    var problem: String?
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .never
    var submitLabel: SubmitLabel = .next
    let focus: FocusState<Focus?>.Binding
    let id: Focus
    var onSubmit: () -> Void = {}
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(theme.font(.bodyMedium, size: 14, relativeTo: .subheadline)).foregroundStyle(theme.onSurface)
                .accessibilityHidden(true)
            input
                .textInputAutocapitalization(capitalization)
                .autocorrectionDisabled()
                .keyboardType(keyboard)
                .textContentType(contentType)
                .submitLabel(submitLabel)
                .focused(focus, equals: id)
                .onSubmit(onSubmit)
                .padding(.trailing, secure ? 40 : 0)
                .npField(invalid: problem != nil)
                .overlay(alignment: .trailing) { if secure { eye } }
                .accessibilityLabel(label)
                .accessibilityHint(problem ?? rule ?? "")
            if let line = problem ?? rule {
                Text(line).font(theme.secondLine).foregroundStyle(problem == nil ? theme.onSurfaceVariant : theme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(problem == nil) // the rule is the field's hint
            }
        }
        .onChange(of: problem) { _, new in if let new { Announce.say(new) } }
    }

    @ViewBuilder private var input: some View {
        let words = Text(prompt).foregroundStyle(theme.onSurfaceVariant)
        if secure && !revealed {
            SecureField(label, text: $text, prompt: words)
        } else {
            TextField(label, text: $text, prompt: words)
        }
    }

    private var eye: some View {
        Button {
            // The secure field is swapped for a plain one, which drops the
            // keyboard: the new field takes the focus back.
            let had = focus.wrappedValue == id
            revealed.toggle()
            if had { Task { focus.wrappedValue = id } }
        } label: {
            Image(systemName: revealed ? "eye.slash" : "eye").font(.system(size: 17)).foregroundStyle(theme.onSurfaceVariant)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.npRow)
        .accessibilityLabel(revealed ? "Hide the \(label.lowercased())" : "Show the \(label.lowercased())")
    }
}

/// What went wrong, where it belongs to no field. VoiceOver hears it at once.
struct ErrorLine: View {
    @Environment(\.npTheme) private var theme
    let text: String?

    var body: some View {
        if let text {
            Text(text).font(theme.bodyFont).foregroundStyle(theme.error)
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { Announce.say(text) }
                .onChange(of: text) { _, new in Announce.say(new) }
        }
    }
}

enum Announce {
    /// Before anything else VoiceOver has to say.
    @MainActor static func say(_ text: String) {
        var s = AttributedString(text)
        s.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(s).post()
    }
}

/// A button's words with a wheel in front while it works.
struct BusyLabel: View {
    let text: String
    let busy: Bool

    var body: some View {
        HStack(spacing: 10) {
            if busy { ProgressView() }
            Text(text)
        }
    }
}

/// Plain words for what went wrong on the way to the server.
enum AccountWords {
    /// "invalid email or password" → "Invalid email or password".
    static func sentence(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    static func message(for error: Error) -> String {
        switch error {
        case APIError.offline: return "Can’t reach the server. Check the address below, then try again."
        case APIError.rateLimited(let seconds): return tooManyTries(seconds)
        case APIError.forbidden(let m): return m.isEmpty ? "That isn’t allowed on this server." : sentence(m)
        case APIError.notFound: return "No NeuroPal server answered at this address."
        case APIError.server(let status, let m):
            if !m.isEmpty { return sentence(m) }
            return status >= 500 ? "Something went wrong on the server. Try again in a moment." : "That didn’t work. Try again."
        case APIError.decoding: return "The server sent something unexpected. Try again."
        case APIError.unauthorized: return "Your session has ended. Sign in again."
        default: return "That didn’t work. Try again."
        }
    }

    static func tooManyTries(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "Too many tries for now. Wait a moment, then try again." }
        if seconds < 90 { return "Too many tries for now. You can try again in \(seconds) seconds." }
        return "Too many tries for now. You can try again in \(Int((Double(seconds) / 60).rounded(.up))) minutes."
    }
}
