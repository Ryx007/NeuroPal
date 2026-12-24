import NPCore
import NPReading
import NPTheme
import SwiftUI

/// Questions about the open document. Answers come from its text and name
/// the pages; a source shows its passage on the page.
struct AskView: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    @FocusState private var focused: Bool

    private static let starters = ["Summarise this in plain words", "What’s the main result?", "Explain the setup step by step", "What should I remember for an exam?"]

    private var model: AskModel { session.ask }
    /// The answers come from the index, which is made last.
    private var ready: Bool { session.document?.status.isProcessing != true && session.document?.status != .failed }

    var body: some View {
        @Bindable var model = session.ask
        VStack(spacing: 0) {
            PanelHead(title: "Ask about this document") { session.panel = nil }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if !ready {
                            Text("Ask works once this document is prepared. You can already read it.").font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                        } else if model.items.isEmpty, !model.sending { starters }
                        ForEach(model.items) { item in turn(item).id(item.id) }
                        if model.sending { WaitingLines(text: "Reading the document").id("waiting") }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                .onChange(of: model.items.count, initial: true) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: model.sending) { withAnimation(theme.animates ? .easeOut(duration: 0.2) : nil) { proxy.scrollTo("end", anchor: .bottom) } }
            }
            composer(model)
        }
        .task { await model.load(session.api) }
        .onAppear { if model.quote != nil { focused = true } }
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Self.starters, id: \.self) { s in
                Button { send(s) } label: { Text(s).frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(ChoiceStyle(chosen: false))
            }
        }
    }

    @ViewBuilder
    private func turn(_ item: AskModel.Item) -> some View {
        switch item.kind {
        case .question:
            Text(item.text)
                .font(theme.font(.bodySemi, size: 16, relativeTo: .body))
                .foregroundStyle(theme.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.chosen, in: RoundedRectangle(cornerRadius: theme.corner, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 32)
                .accessibilityLabel("You asked: \(item.text)")
        case .answer:
            VStack(alignment: .leading, spacing: 6) {
                AnswerText(item.text)
                HStack(alignment: .top, spacing: 0) {
                    SourceList(citations: item.citations) { open($0) }
                    Spacer(minLength: 0)
                    CopyButton(text: AnswerBlock.plain(item.text))
                }
            }
        case .problem(let why):
            VStack(alignment: .leading, spacing: 4) {
                Label(why, systemImage: "exclamationmark.circle").font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await model.retry(item, session.api) } }.buttonStyle(WordButtonStyle())
            }
        }
    }

    private func composer(_ model: AskModel) -> some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 8) {
            if let quote = model.quote {
                HStack(alignment: .top, spacing: 8) {
                    Text("“\(quote)”").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lineLimit(2)
                    Spacer(minLength: 0)
                    Button { model.quote = nil } label: { Label("Ask without the passage", systemImage: "xmark") }.buttonStyle(BarButtonStyle())
                }
                .padding(.leading, 14)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(model.quote == nil ? "Your question" : "What about these words?", text: $model.input, axis: .vertical)
                    .lineLimit(1...5)
                    .font(theme.bodyFont)
                    .foregroundStyle(theme.onSurface)
                    .focused($focused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .background(theme.surfaceHigh, in: RoundedRectangle(cornerRadius: theme.corner, style: .continuous))
                    .disabled(!ready)
                Button { send(model.input) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 19, weight: .bold)).foregroundStyle(theme.accentInk).frame(width: 48, height: 48).background(theme.accentFill, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .opacity(canSend ? 1 : 0.4)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Send the question")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.surfaceContainer)
        .overlay(alignment: .top) { theme.hairline.frame(height: 0.5) }
    }

    private var canSend: Bool { ready && !model.sending && !model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ text: String) {
        guard ready, !model.sending else { return }
        model.input = ""
        Task { await model.send(text, session.api) }
    }

    private func open(_ c: Citation) {
        // On a phone the sheet would cover the passage.
        if UIDevice.current.userInterfaceIdiom == .phone { session.panel = nil }
        Task { await session.show(c) }
    }
}
