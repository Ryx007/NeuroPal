import NPCore
import NPReading
import NPTheme
import SwiftUI

/// The library, and over it the open book. The book's session is made here,
/// above everything that depends on the shape of the window: turning the
/// phone or resizing a window changes nothing in it.
public struct LibraryRootView: View {
    @Environment(AppSession.self) private var session
    @Environment(AppNavigator.self) private var nav
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @Environment(\.scenePhase) private var scene
    @State private var model = LibraryModel()
    @State private var reading: ReaderSession?

    public init() {}

    public var body: some View {
        LibraryView(model: model) { d, how in
            switch how {
            case .read: nav.open(.reader(documentID: d.id))
            case .listen: nav.open(.listen(documentID: d.id))
            case .ask: nav.open(.ask(documentID: d.id))
            }
        }
        .fullScreenCover(item: $reading) { book in
            ReaderView(session: book) { nav.openDocumentID = nil }.npTheme(theme)
        }
        .onChange(of: nav.openDocumentID, initial: true) { _, id in show(id) }
        // A link to another place in the app closes the book over it.
        .onChange(of: nav.tab) { _, tab in if tab != .library, tab != .calm { nav.openDocumentID = nil } }
        .task { UploadCenter.shared.resume() }
        // A file has arrived.
        .task(id: UploadCenter.shared.arrived) { if UploadCenter.shared.arrived > 0 { await model.refresh(session.api) } }
        .task(id: session.phase) {
            await model.start(session.api)
            ReaderSync.send(session.api, except: nav.openDocumentID)
            await OfflineCopies.shared.refresh()
            if session.phase == .signedIn { OfflineCopies.shared.finish(model.documents, session.api) }
            PageReserve.prepare()
        }
        .task(id: Watching(preparing: model.isPreparing, seen: scene == .active && nav.tab == .library && reading == nil)) {
            // Only while something is being prepared and somebody looks.
            guard model.isPreparing, scene == .active, nav.tab == .library, reading == nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { await model.refresh(session.api) }
            }
        }
        .onChange(of: scene) { _, now in
            guard now == .active else { return }
            Task { await model.refresh(session.api) }
            ReaderSync.send(session.api, except: nav.openDocumentID)
        }
    }

    private struct Watching: Equatable {
        let preparing: Bool
        let seen: Bool
    }

    private func show(_ id: String?) {
        guard reading?.documentID != id else { return }
        if let book = reading {
            book.close()
            if book.phase == .reading { model.wasRead(book.documentID, to: book.fraction) }
            // (not while the book slides away)
            Task {
                try? await Task.sleep(for: .seconds(1))
                PageReserve.prepare()
            }
        }
        let next = id.map { ReaderSession(documentID: $0, known: model.document($0), app: session, prefs: prefs) }
        next?.listensWhenOpen = nav.takeListen()
        var change = Transaction()
        change.disablesAnimations = !theme.animates
        withTransaction(change) { reading = next }
    }
}

/// How a document is opened.
enum Opening { case read, listen, ask }

/// What can be done with a document, from its menu.
enum DocumentAction: Hashable {
    case open, listen, ask, details, rename, finished(Bool), keep(Bool), processAgain, delete
}

struct LibraryView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var width
    @Bindable var model: LibraryModel
    let open: (NPDocument, Opening) -> Void
    @State private var sheet: Sheet?
    @State private var toDelete: [NPDocument] = []
    @State private var adding = false
    @State private var dropping = false
    @FocusState private var searching: Bool

    private enum Sheet: Identifiable {
        case details(NPDocument), rename(NPDocument)
        var id: String {
            switch self {
            case .details(let d): return "details \(d.id)"
            case .rename(let d): return "rename \(d.id)"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                head
                if let problem = model.problem, session.phase != .offline { trouble(problem) }
                if !UploadCenter.shared.uploads.isEmpty { LibraryUploadList() }
                if !model.loaded { WaitingCovers() } else if model.documents.isEmpty { empty } else { documents }
            }
            .padding(.horizontal, width == .compact ? 20 : 32)
            .padding(.vertical, 24)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(NPBackground())
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await model.refresh(session.api) }
        .safeAreaInset(edge: .bottom, spacing: 0) { if let chosen = model.chosen { ChosenBar(count: chosen.count, act: actOnChosen) } }
        .overlay { if dropping { DropHere() } }
        .overlay { ToastView(toast: $model.toast) }
        .fileImporter(isPresented: $adding, allowedContentTypes: UploadFiles.types, allowsMultipleSelection: true) { result in
            if case .success(let files) = result { UploadCenter.shared.add(files, copied: false, api: session.api) }
        }
        .dropDestination(for: DroppedFile.self) { files, _ in
            UploadCenter.shared.add(files.map(\.url), copied: true, api: session.api)
            return !files.isEmpty
        } isTargeted: { dropping = $0 }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .details(let d): DocumentDetails(document: d) { self.sheet = nil }
                case .rename(let d): RenameSheet(document: d) { await model.rename(d, title: $0, subtitle: $1, session.api) }
                }
            }
            .npTheme(theme)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(theme.surfaceContainer)
        }
        .confirmationDialog(toDelete.count == 1 ? "Delete “\(toDelete[0].title)”?" : "Delete \(toDelete.count) documents?",
                            isPresented: Binding(get: { !toDelete.isEmpty }, set: { if !$0 { toDelete = [] } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { [toDelete] in Task { await model.delete(toDelete, session.api) } }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("The file goes from every device, with your place, highlights and notes. This can’t be undone.")
        }
        .onChange(of: model.loaded) { if ReaderLaunch.librarySelect { model.chosen = Set(model.shown.prefix(2).map(\.id)) } }
    }

    // MARK: What is there

    private var head: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Library").font(theme.pageTitle(wide: width != .compact)).tracking(theme.displayTracking).foregroundStyle(theme.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if width != .compact { search.frame(maxWidth: 340) }
                NPRoundButton("plus", label: "Add a document") { adding = true }.keyboardShortcut("o", modifiers: .command)
            }
            if width == .compact { search }
        }
    }

    @ViewBuilder
    private var search: some View {
        if !model.documents.isEmpty {
            SearchField(prompt: "Title or author", text: $model.query, focused: $searching)
                .background { Button("Search the library") { searching = true }.keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true) }
        }
    }

    @ViewBuilder
    private var documents: some View {
        if let going = model.going, model.chosen == nil, !model.isNarrowed { ContinueCard(document: going, chapter: model.goingChapter, open: open) }
        LibraryControls(model: model)
        if model.shown.isEmpty {
            EmptyNote(text: model.query.isEmpty ? "Nothing here. Another filter shows more." : "Nothing has these words in its title or author.")
        } else if model.look.asList || textSize.isAccessibilitySize {
            LazyVStack(spacing: 0) {
                ForEach(model.shown) { d in DocumentRow(document: d, chosen: model.chosen?.contains(d.id)) { act($0, d) } }
            }
        } else {
            LazyVGrid(columns: width == .compact ? Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 2)
                : [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 24, alignment: .top)], alignment: .leading, spacing: 24) {
                ForEach(model.shown) { d in CoverCell(document: d, chosen: model.chosen?.contains(d.id)) { act($0, d) } }
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nothing here yet").font(theme.sectionTitle).foregroundStyle(theme.onSurface).accessibilityAddTraits(.isHeader)
            Text("Add a PDF, an EPUB, a Word or a text file. You can read it, listen to it and ask about it.")
                .font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
            Button("Add a document") { adding = true }.buttonStyle(.npPrimary)
        }
        .padding(.top, 24)
    }

    private func trouble(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Label(text, systemImage: "exclamationmark.circle").font(theme.secondLine).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Try again") { Task { await model.refresh(session.api) } }.buttonStyle(.npText)
        }
    }

    // MARK: Doing things

    private func act(_ action: DocumentAction, _ d: NPDocument) {
        if model.chosen != nil {
            if model.chosen?.remove(d.id) == nil { model.chosen?.insert(d.id) }
            return
        }
        switch action {
        case .open: open(d, .read)
        case .listen: open(d, .listen)
        case .ask: open(d, .ask)
        case .details: sheet = .details(d)
        case .rename: sheet = .rename(d)
        case .finished(let on): model.setFinished([d], on, session.api)
        case .keep(let on): OfflineCopies.shared.keep(d, on, session.api)
        case .processAgain: Task { await model.processAgain(d, session.api) }
        case .delete: toDelete = [d]
        }
    }

    private func actOnChosen(_ action: DocumentAction) {
        let list = model.documents.filter { model.chosen?.contains($0.id) == true }
        switch action {
        case .finished(let on): model.setFinished(list, on, session.api)
        case .keep(let on):
            list.forEach { OfflineCopies.shared.keep($0, on, session.api) }
            model.chosen = nil
        case .delete: toDelete = list
        default: break
        }
    }
}

/// Filter, sort, covers or list, and choosing several.
private struct LibraryControls: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Bindable var model: LibraryModel

    var body: some View {
        if let chosen = model.chosen {
            HStack(spacing: 16) {
                Text(chosen.isEmpty ? "Tap the ones you mean" : "\(chosen.count) chosen").font(theme.bodyFont).foregroundStyle(theme.onSurface)
                Spacer(minLength: 0)
                Button("All") { model.chosen = Set(model.shown.map(\.id)) }.buttonStyle(.npText)
                Button("Done") { model.chosen = nil }.buttonStyle(.npText)
            }
        } else {
            NPFlowLayout(spacing: 8, lineSpacing: 8) {
                Menu {
                    Picker("Show", selection: $model.look.filter) { ForEach(LibraryFilter.allCases) { Text($0.title).tag($0) } }
                } label: { word(model.look.filter.title) }
                    .buttonStyle(ChoiceStyle(chosen: model.look.filter != .all))
                    .accessibilityLabel("Show: \(model.look.filter.title)")
                Menu {
                    Picker("Sort by", selection: $model.look.sort) { ForEach(LibrarySort.allCases) { Text($0.title).tag($0) } }
                } label: { word(model.look.sort.title) }
                    .buttonStyle(ChoiceStyle())
                    .accessibilityLabel("Sorted by \(model.look.sort.title.lowercased())")
                if !textSize.isAccessibilitySize {
                    Button { model.look.asList.toggle() } label: { Label(model.look.asList ? "Show covers" : "Show a list", systemImage: model.look.asList ? "square.grid.2x2" : "list.bullet") }
                        .buttonStyle(BarButtonStyle())
                }
                Button("Select") { model.chosen = [] }.buttonStyle(ChoiceStyle())
            }
        }
    }

    private func word(_ s: String) -> some View {
        HStack(spacing: 6) {
            Text(s)
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
        }
    }
}

/// What to do with the chosen ones.
private struct ChosenBar: View {
    @Environment(\.npTheme) private var theme
    let count: Int
    let act: (DocumentAction) -> Void

    var body: some View {
        NPFlowLayout(spacing: 8, lineSpacing: 0) {
            Button("Keep on this device") { act(.keep(true)) }
            Button("Mark as finished") { act(.finished(true)) }
            Button("Delete", role: .destructive) { act(.delete) }
        }
        .buttonStyle(ChoiceStyle())
        .disabled(count == 0)
        .opacity(count == 0 ? 0.5 : 1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfaceContainer)
        .overlay(alignment: .top) { theme.hairline.frame(height: 0.5) }
    }
}

/// Grey shapes after a moment, words after two seconds.
private struct WaitingCovers: View {
    @Environment(\.npTheme) private var theme
    @State private var waited = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if waited > 1 { Text("Getting your library…").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
            if waited > 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)], alignment: .leading, spacing: 24) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.onSurface.opacity(0.07)).aspectRatio(2.0 / 3.0, contentMode: .fit)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(140))
            waited = 1
            try? await Task.sleep(for: .seconds(2))
            waited = 2
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Getting your library")
    }
}

/// iPad: files are being dragged over the library.
private struct DropHere: View {
    @Environment(\.npTheme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(theme.accentText, style: StrokeStyle(lineWidth: 3, dash: [10, 8]))
            .background(theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { Text("Drop to add").font(theme.sectionTitle).foregroundStyle(theme.onSurface) }
            .padding(10)
            .allowsHitTesting(false)
    }
}

/// Files on their way in.
private struct LibraryUploadList: View {
    @Environment(\.npTheme) private var theme
    @Environment(AppSession.self) private var session
    private let center = UploadCenter.shared

    var body: some View {
        VStack(spacing: 0) { ForEach(center.uploads) { row($0) } }
    }

    private func row(_ upload: UploadCenter.Upload) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(upload.name).font(theme.font(.bodySemi, size: 15, relativeTo: .body)).foregroundStyle(theme.onSurface).lineLimit(2)
                switch upload.state {
                case .preparing: note("Getting the file")
                case .sending(let part):
                    note(session.phase == .offline ? "Goes up when you’re online" : part >= 1 ? "Almost there" : "Uploading \(Int(part * 100)) %")
                    ProgressLine(part: part)
                case .failed(let why): note(why)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if case .failed = upload.state, center.canTryAgain(upload.id) {
                Button("Try again") { center.tryAgain(upload.id, session.api) }.buttonStyle(.npText)
            }
            Button { center.cancel(upload.id) } label: { Label("Stop adding \(upload.name)", systemImage: "xmark") }.buttonStyle(BarButtonStyle())
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(theme.secondLine).monospacedDigit().foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
    }
}
