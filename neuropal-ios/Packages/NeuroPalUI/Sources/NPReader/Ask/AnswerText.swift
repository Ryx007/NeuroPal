import NPCore
import NPReading
import NPTheme
import SwiftUI

/// What the AI writes, as text on the screen: headings, lists, quotes,
/// tables, equations in plain characters. Links in it lead nowhere.
struct AnswerText: View {
    @Environment(\.npTheme) private var theme
    private let blocks: [AnswerBlock]
    var size: CGFloat = 16

    init(_ markdown: String, size: CGFloat = 16) {
        blocks = AnswerBlock.parse(markdown)
        self.size = size
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in view(block) }
        }
        .font(theme.font(.body, size: size, relativeTo: .body))
        .foregroundStyle(theme.onSurface)
        .lineSpacing(3)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(_ block: AnswerBlock) -> some View {
        switch block {
        case .heading(let level, let s):
            inline(s).font(theme.font(.displaySemi, size: level <= 2 ? size + 3 : size + 1, relativeTo: .headline)).padding(.top, 6).accessibilityAddTraits(.isHeader)
        case .paragraph(let s): inline(s)
        case .item(let depth, let marker, let s):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(theme.accentText).frame(minWidth: 16, alignment: .trailing)
                inline(s)
            }
            .padding(.leading, CGFloat(depth) * 18)
        case .quote(let s):
            inline(s).foregroundStyle(theme.onSurfaceVariant).padding(.leading, 12).overlay(alignment: .leading) { theme.outlineVariant.frame(width: 2) }
        case .code(let s):
            ScrollView(.horizontal, showsIndicators: false) { Text(s).font(theme.font(.mono, size: size - 2, relativeTo: .callout)).padding(10) }
                .background(theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .equation(let s):
            Text(s).font(theme.font(.bodyMedium, size: size + 1, relativeTo: .body)).frame(maxWidth: .infinity).padding(.vertical, 4)
        case .table(let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                        GridRow { ForEach(Array(row.enumerated()), id: \.offset) { _, cell in inline(cell).font(theme.font(i == 0 ? .bodySemi : .body, size: size - 1, relativeTo: .callout)) } }
                        if i == 0 { Divider() }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func inline(_ s: String) -> some View { Text(Self.attributed(s)).fixedSize(horizontal: false, vertical: true) }

    /// Bold, italic and code; a link is only its words.
    static func attributed(_ s: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        var out = (try? AttributedString(markdown: s, options: options)) ?? AttributedString(s)
        for range in out.runs.filter({ $0.link != nil }).map(\.range) { out[range].link = nil }
        return out
    }
}

/// The passages an answer stands on; each opens in the document.
struct SourceList: View {
    @Environment(\.npTheme) private var theme
    let citations: [Citation]
    let open: (Citation) -> Void

    var body: some View {
        if !citations.isEmpty {
            NPFlowLayout(spacing: 8, lineSpacing: 0) {
                ForEach(Array(citations.enumerated()), id: \.offset) { i, c in
                    Button { open(c) } label: { Text(c.label(i + 1)).lineLimit(1).truncationMode(.tail) }
                        .buttonStyle(ChipStyle())
                        .accessibilityLabel("Source \(c.label(i + 1))")
                        .accessibilityHint("Shows this passage in the document")
                }
            }
        }
    }
}

/// Copies, and says so in place.
struct CopyButton: View {
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            AccessibilityNotification.Announcement("Copied").post()
        } label: { Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") }
            .buttonStyle(BarButtonStyle())
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
    }
}
