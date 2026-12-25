import NPCore
import NPDay
import NPDayViews
import NPReading
import NPTheme
import SwiftUI

extension ReaderSession.Panel {
    /// Small things that are a sheet on every screen.
    var isAlwaysSheet: Bool {
        switch self {
        case .goTo, .note: return true
        default: return false
        }
    }
}

extension View {
    /// How far a panel comes up on a phone. Display options leave the page
    /// in sight and in reach, so every change shows at once.
    func readerSheet(_ panel: ReaderSession.Panel, _ theme: NPTheme) -> some View {
        let sizes: Set<PresentationDetent> = switch panel {
        case .display, .voice: [.medium, .large]
        case .contents, .recap, .about: [.medium, .large]
        case .note: [.medium, .large]
        case .goTo: [.height(280), .medium]
        case .search, .ask, .study: [.large]
        }
        return presentationDetents(sizes)
            .presentationDragIndicator(.visible)
            .presentationBackground(theme.surfaceContainer)
            .presentationBackgroundInteraction(panel == .display ? .enabled(upThrough: .medium) : .automatic)
            .presentationContentInteraction(panel == .display ? .scrolls : .automatic)
    }
}

extension EnvironmentValues {
    /// A sheet lies over the page: going to a place in the document closes it.
    /// A panel at the side stays.
    @Entry var panelCoversPage = true
}

/// What a sheet or the side panel holds.
struct ReaderPanelView: View {
    let session: ReaderSession
    let panel: ReaderSession.Panel
    /// It is a sheet.
    let covers: Bool

    var body: some View {
        Group {
            switch panel {
            case .contents: ContentsPanel(session: session)
            case .search: SearchPanel(session: session)
            case .display: DisplayPanel(session: session)
            case .ask: AskView(session: session)
            case .study: StudyView(session: session)
            case .recap: RecapPanel(session: session)
            case .about: if let d = session.document { DocumentDetails(document: d, pages: session.book?.pages.count) { session.panel = nil } }
            case .goTo: GoToPanel(session: session)
            case .voice: VoicePanel(session: session)
            case .note(let id): NotePanel(session: session, id: id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay { if covers { ToastView(toast: Bindable(session).toast) } }
        .environment(\.panelCoversPage, covers)
    }
}

// MARK: - Contents, bookmarks, notes

struct ContentsPanel: View {
    enum Tab: String, CaseIterable { case chapters = "Chapters", bookmarks = "Bookmarks", notes = "Notes" }

    @Environment(\.npTheme) private var theme
    @Environment(\.panelCoversPage) private var covers
    let session: ReaderSession
    @State private var tab: Tab
    @State private var colour: HighlightColour?

    init(session: ReaderSession) {
        self.session = session
        _tab = State(initialValue: ReaderLaunch.show == "bookmarks" ? .bookmarks : ReaderLaunch.show == "notes" ? .notes : .chapters)
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHead(title: "Contents") { session.panel = nil }
            Picker("Show", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            switch tab {
            case .chapters: chapters
            case .bookmarks: bookmarks
            case .notes: notes
            }
        }
    }

    private func go(_ position: Int, _ flash: ClosedRange<Int>? = nil) {
        session.skimming = false
        if covers { session.panel = nil }
        session.jump(to: position, flash: flash)
    }

    @ViewBuilder
    private var chapters: some View {
        if session.contents.isEmpty {
            EmptyNote(text: "This document has no chapters.")
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(session.contents) { entry in
                            ChapterRow(entry: entry, page: session.book?.pages.label(at: entry.position) ?? "", isHere: entry.id == session.currentEntry,
                                       isRead: isRead(entry)) { go(entry.position) }
                                .id(entry.id)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .onAppear { if let here = session.currentEntry { proxy.scrollTo(here, anchor: .center) } }
            }
        }
    }

    /// The place is past the end of it.
    private func isRead(_ entry: ReadingBook.Entry) -> Bool {
        let next = session.contents.first { $0.id > entry.id && $0.depth <= entry.depth }
        return next.map { session.place.position >= $0.position } ?? (session.fraction >= 1)
    }

    @ViewBuilder
    private var bookmarks: some View {
        let list = session.marks.live.filter { $0.kind == .bookmark }
        if list.isEmpty {
            EmptyNote(text: "Tap the top right corner of a page to bookmark it.")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list) { b in
                        MarkRow(page: b.page, chapter: session.book?.chapterTitle(at: b.wordStart), title: b.excerpt, note: "", color: nil,
                                open: { go(b.wordStart) }, delete: { session.delete(b) })
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        let all = session.marks.live.filter { $0.kind == .highlight }
        let list = all.filter { colour == nil || $0.color == colour }
        if all.isEmpty {
            EmptyNote(text: "Press and hold a word to highlight it or to write a note.")
        } else {
            HStack(spacing: 0) {
                NPChip("All", selected: colour == nil) { colour = nil }
                ForEach(HighlightColour.allCases) { c in
                    Button { colour = colour == c ? nil : c } label: { ColourMark(color: c, dark: theme.palette.dark, size: 26, chosen: colour == c).frame(width: 48, height: 48).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Only \(c.rawValue)")
                        .accessibilityAddTraits(colour == c ? .isSelected : [])
                }
                Spacer(minLength: 0)
                ShareLink(item: session.exportedNotes, subject: Text(session.title)) { Label("Export as Markdown", systemImage: "square.and.arrow.up") }
                    .buttonStyle(BarButtonStyle())
            }
            .padding(.horizontal, 16)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if list.isEmpty { EmptyNote(text: "No highlights in this colour.") }
                    ForEach(list) { h in
                        MarkRow(page: h.page, chapter: session.book?.chapterTitle(at: h.wordStart), title: h.excerpt, note: h.note, color: h.color,
                                open: { go(h.wordStart, h.wordStart...h.wordEnd) }, delete: { session.delete(h) }, edit: { session.panel = .note(h.id) })
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }
}

private struct ChapterRow: View {
    @Environment(\.npTheme) private var theme
    let entry: ReadingBook.Entry
    let page: String
    let isHere: Bool
    let isRead: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(entry.title)
                    .font(theme.font(isHere ? .bodySemi : .body, size: 16, relativeTo: .body))
                    .foregroundStyle(isHere ? theme.selectedInk : theme.onSurface)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if isRead { Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.onSurfaceVariant) }
                Text(page).font(theme.secondLine).monospacedDigit().foregroundStyle(isHere ? theme.selectedInk : theme.onSurfaceVariant)
            }
            .padding(.leading, 20 + CGFloat(entry.depth) * 18)
            .padding(.trailing, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background { if isHere { theme.controlShape.fill(theme.selected).padding(.horizontal, 8) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.title), page \(page)\(isRead ? ", read" : "")\(isHere ? ", you are here" : "")")
        .accessibilityAddTraits(isHere ? [.isButton, .isSelected] : .isButton)
    }
}

private struct MarkRow: View {
    @Environment(\.npTheme) private var theme
    let page: String?
    let chapter: String?
    let title: String
    let note: String
    let color: HighlightColour?
    let open: () -> Void
    let delete: () -> Void
    var edit: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: open) {
                HStack(alignment: .top, spacing: 12) {
                    if let color { ColourMark(color: color, dark: theme.palette.dark, size: 20).padding(.top, 2) } else {
                        Image(systemName: "bookmark.fill").font(.system(size: 14)).foregroundStyle(theme.accentText).frame(width: 20).padding(.top, 3)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(theme.bodyFont).foregroundStyle(theme.onSurface).lines(4).multilineTextAlignment(.leading)
                        if !note.isEmpty { Text(note).font(theme.font(.bodyMedium, size: 15, relativeTo: .callout)).foregroundStyle(theme.onSurface).multilineTextAlignment(.leading) }
                        Text([page.map { "Page \($0)" }, chapter].compactMap { $0 }.joined(separator: ", ")).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([color.map { "\($0.label) highlight" } ?? "Bookmark", title, note.isEmpty ? nil : "Note: \(note)", page.map { "page \($0)" }].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
            Menu {
                if let edit { Button(action: edit) { Label(note.isEmpty ? "Write a note" : "Edit the note", systemImage: "square.and.pencil") } }
                Button(role: .destructive, action: delete) { Label("Delete", systemImage: "trash") }
            } label: { Label("More for this one", systemImage: "ellipsis") }
                .buttonStyle(BarButtonStyle())
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5).padding(.leading, 52) }
    }
}

// MARK: - Search

struct SearchPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.panelCoversPage) private var covers
    let session: ReaderSession
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var search = session.search
        VStack(spacing: 0) {
            PanelHead(title: "Search") { session.panel = nil }
            SearchField(prompt: "Words in this document", text: $search.query, focused: $focused)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            if PalLogic.soundsLikeOwnCrisis(search.query) { CalmLine().padding(.horizontal, 20).padding(.bottom, 8) }
            results
        }
        .task(id: search.query) {
            if !search.query.isEmpty { try? await Task.sleep(for: .milliseconds(280)) }
            guard !Task.isCancelled else { return }
            await search.run(in: session)
        }
        .onAppear {
            if let q = ReaderLaunch.search { search.query = q } else if search.query.isEmpty { focused = true }
        }
    }

    @ViewBuilder
    private var results: some View {
        let search = session.search
        switch search.phase {
        case .idle: Spacer(minLength: 0)
        case .searching where search.hits.isEmpty: ProgressView().padding(40).accessibilityLabel("Searching")
        case .failed(let why): EmptyNote(text: why)
        case .searching, .done:
            if search.hits.isEmpty {
                EmptyNote(text: search.isPartial ? "Nothing in the chapters on this device. Connect to search the whole book." : "Nothing in this document for these words.")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            Text(count(search)).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).padding(.horizontal, 20).padding(.vertical, 6)
                            ForEach(search.hits) { hit in row(hit).id(hit.id) }
                        }
                        .padding(.bottom, 24)
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .onAppear { if let c = search.chosen { proxy.scrollTo(c, anchor: .center) } }
                }
            }
        }
    }

    private func count(_ s: ReaderSearch) -> String {
        let n = s.hits.count
        return (s.more ? "The first \(n) places" : n == 1 ? "1 place" : "\(n) places") + (s.isPartial ? ", in the chapters on this device" : "")
    }

    /// The dots of a passage stay with the word beside them.
    private func tied(_ words: String) -> String {
        words.replacingOccurrences(of: "… ", with: "…\u{A0}").replacingOccurrences(of: " …", with: "\u{A0}…")
    }

    private func row(_ hit: ReaderSearch.Hit) -> some View {
        let page = session.book?.pages.label(at: hit.start) ?? ""
        let chapter = session.book?.chapterTitle(at: hit.start)
        let on = session.search.chosen == hit.id
        return Button {
            session.search.chosen = hit.id
            session.skimming = false
            if covers { session.panel = nil }
            session.jump(to: hit.start, flash: hit.start...hit.end)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                (Text(tied(hit.before) + " ") + Text(hit.match).font(theme.font(.bodyBold, size: 16, relativeTo: .body)).foregroundColor(theme.accentText) + Text(" " + tied(hit.after)))
                    .font(theme.bodyFont)
                    .foregroundStyle(theme.onSurface)
                    .multilineTextAlignment(.leading)
                Text(["Page \(page)", chapter].compactMap { $0 }.joined(separator: ", ")).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background { if on { theme.selected } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5).padding(.leading, 20) }
    }
}

/// A search field in the skin's shape, with a button to empty it.
struct SearchField: View {
    @Environment(\.npTheme) private var theme
    let prompt: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: theme.prompt(prompt))
                .font(theme.bodyFont)
                .foregroundStyle(theme.onSurface)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(minHeight: 48)
                .accessibilityLabel(prompt)
            if !text.isEmpty {
                Button { text = "" } label: { Label("Clear", systemImage: "xmark.circle.fill") }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: 44, height: 48)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, text.isEmpty ? 14 : 2)
        // The whole box takes the tap, not only the line of text in it.
        .background { theme.controlShape.fill(theme.surfaceHigh).onTapGesture { focused.wrappedValue = true }.accessibilityHidden(true) }
        .overlay(theme.controlShape.strokeBorder(theme.isSignal ? theme.control : theme.hairline, lineWidth: 1).allowsHitTesting(false))
    }
}

// MARK: - Small ones

/// A page as printed: "xiv" works.
struct GoToPanel: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    @State private var label = ""
    @State private var wrong = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHead(title: "Go to page") { session.panel = nil }
            VStack(alignment: .leading, spacing: 14) {
                NPField("Page", text: $label, prompt: "Page")
                    .keyboardType(romans ? .default : .numberPad)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.go)
                    .focused($focused)
                    .onSubmit(go)
                    .onChange(of: label) { wrong = false }
                Text(range)
                    .font(theme.secondLine)
                    .foregroundStyle(wrong ? theme.error : theme.onSurfaceVariant)
                Button("Go", action: go)
                    .buttonStyle(.npPrimary)
                    .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(20)
        }
        .onAppear { focused = true }
    }

    private var pages: ReadingPages? { session.book?.pages }
    private var first: String { pages.flatMap { $0.isReal ? $0.anchors.first?.label : "1" } ?? "1" }
    /// "This document has pages 1–210."
    private var range: String { "This document has pages \(first)–\(pages?.last ?? "1")." }
    private var romans: Bool { pages?.anchors.contains { Int($0.label) == nil } ?? false }

    private func go() {
        session.skimming = false
        if session.goToPage(label) {
            session.panel = nil
        } else {
            wrong = true
            AccessibilityNotification.Announcement(range).post()
        }
    }
}

/// Writing on a highlight.
struct NotePanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    let session: ReaderSession
    let id: String
    @State private var text = ""
    @State private var asking = false
    @FocusState private var focused: Bool

    private var mark: ReadingAnnotation? { session.mark(id) }
    private var changed: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines) != (mark?.note ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button("Cancel") { if changed { asking = true } else { session.panel = nil } }.buttonStyle(.npText)
                Spacer()
                Text("Note").font(theme.sectionTitle).foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Save", action: save).buttonStyle(.npText)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            if let mark {
                HStack(alignment: .top, spacing: 12) {
                    if let c = mark.color { ColourMark(color: c, dark: theme.palette.dark, size: 20) }
                    Text(mark.excerpt).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lineLimit(3)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            TextEditor(text: $text)
                .font(theme.bodyFont)
                .foregroundStyle(theme.onSurface)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(.horizontal, 15)
                .accessibilityLabel("Your note")
        }
        .onAppear {
            text = mark?.note ?? ""
            focused = true
        }
        // Something written never goes with a swipe, nor with an app that the
        // system ends in the background.
        .interactiveDismissDisabled(changed)
        .onChange(of: scenePhase) {
            if scenePhase != .active, changed { session.write(note: text.trimmingCharacters(in: .whitespacesAndNewlines), on: id) }
        }
        .confirmationDialog("Keep what you wrote?", isPresented: $asking, titleVisibility: .visible) {
            Button("Save", action: save)
            Button("Discard", role: .destructive) { session.panel = nil }
        }
    }

    private func save() {
        session.write(note: text.trimmingCharacters(in: .whitespacesAndNewlines), on: id)
        session.panel = nil
    }
}
