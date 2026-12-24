import NPCore
import NPTheme
import SwiftUI

/// A document's title and an optional second line.
struct RenameSheet: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let document: NPDocument
    /// Why it didn't work, or nil.
    let save: (_ title: String, _ subtitle: String?) async -> String?
    @State private var title: String
    @State private var subtitle: String
    @State private var problem: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    init(document: NPDocument, save: @escaping (_ title: String, _ subtitle: String?) async -> String?) {
        self.document = document
        self.save = save
        _title = State(initialValue: document.title)
        _subtitle = State(initialValue: document.subtitle ?? "")
    }

    private var newTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var newSubtitle: String { subtitle.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool { newTitle != document.title || newSubtitle != (document.subtitle ?? "") }

    var body: some View {
        VStack(spacing: 0) {
            PanelHead(title: "Rename") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("Title", $title).focused($focused)
                    field("Second line, if you want one", $subtitle)
                    if let problem { Label(problem, systemImage: "exclamationmark.circle").font(theme.bodyFont).foregroundStyle(theme.onSurface) }
                    Button("Save") {
                        saving = true
                        Task {
                            problem = await save(newTitle, newSubtitle.isEmpty ? nil : newSubtitle)
                            saving = false
                            if problem == nil { dismiss() }
                        }
                    }
                    .buttonStyle(.npPrimary)
                    .disabled(newTitle.isEmpty || !changed || saving)
                }
                .padding(20)
            }
        }
        // What was typed isn't lost by a swipe.
        .interactiveDismissDisabled(changed)
        .onAppear { focused = true }
    }

    private func field(_ name: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            TextField(name, text: text, prompt: Text(""), axis: .vertical)
                .font(theme.bodyFont)
                .foregroundStyle(theme.onSurface)
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .background(theme.surfaceHigh, in: RoundedRectangle(cornerRadius: theme.corner, style: .continuous))
        }
    }
}
