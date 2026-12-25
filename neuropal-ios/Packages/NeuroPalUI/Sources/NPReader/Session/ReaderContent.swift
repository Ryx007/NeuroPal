import Foundation
import NPCore
import NPReading

/// Gets an open document: from this device when it is here, else from the
/// server, and keeps what arrives. Everything here runs away from the main
/// thread.
struct ReaderContent: Sendable {
    let id: String
    let api: any NeuroPalAPI
    let shelf: DocumentShelf
    /// No server could serve the pictures (the fixtures): they are put into the chapter.
    let isMock: Bool
    private let pass = BookPass()

    init(id: String, api: any NeuroPalAPI, shelf: DocumentShelf) {
        self.id = id
        self.api = api
        self.shelf = shelf
        isMock = api is MockNeuroPalAPI
    }

    /// An open document's structure, and an EPUB's file names.
    struct Loaded: Sendable {
        let book: ReadingBook
        let files: [String]
        let version: String
    }

    /// The server is still preparing the text.
    struct NotReady: Error {}

    private static let textFile = "text", manifestFile = "manifest"
    private static func chapterFile(_ i: Int) -> String { "chapter-\(i)" }

    // MARK: The document

    /// The copy on this device, as it is.
    func saved() async -> Loaded? {
        guard let version = shelf.entry(id)?.version else { return nil }
        if let data = shelf.data(id, Self.manifestFile), let m = try? JSONDecoder.neuropal.decode(EpubManifest.self, from: data) {
            return Loaded(book: m.book, files: m.spine.map(\.href), version: version)
        }
        if let data = shelf.data(id, Self.textFile), let t = try? JSONDecoder.neuropal.decode(DocumentText.self, from: data) {
            return Loaded(book: Self.book(t), files: [], version: version)
        }
        return nil
    }

    /// From the server; kept on this device.
    func fetch(_ document: NPDocument) async throws -> Loaded {
        let version = document.version
        if document.type == .epub {
            let m = try await api.epubManifest(documentID: id)
            guard !m.spine.isEmpty else { throw APIError.server(status: 422, message: "This book has no pages.") }
            keep(document, Self.manifestFile, try? JSONEncoder.neuropal.encode(m))
            return Loaded(book: m.book, files: m.spine.map(\.href), version: version)
        }
        do {
            let t = try await api.documentText(id: id)
            guard !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                if document.status.isProcessing { throw NotReady() }
                throw APIError.server(status: 422, message: "There is no text in this document.")
            }
            // (a text that is still being prepared will change: not worth keeping)
            if document.status == .ready { keep(document, Self.textFile, try? JSONEncoder.neuropal.encode(t)) }
            return Loaded(book: Self.book(t), files: [], version: version)
        } catch APIError.server(status: 409, _) {
            throw NotReady()
        }
    }

    private static func book(_ t: DocumentText) -> ReadingBook {
        ReadingBook(TextDocument(text: t.text, contents: t.toc.map { .init(title: $0.title, startParagraph: $0.startParagraph, startPage: $0.startPage) },
                                 pageMap: t.pageMap.map { .init(page: $0.page, startParagraph: $0.startParagraph) }, pageCount: t.pageCount ?? 0))
    }

    private func keep(_ document: NPDocument, _ name: String, _ data: Data?) {
        guard let data else { return }
        shelf.open(id, version: document.version, title: document.title)
        shelf.store(id, name, data)
        if name == Self.textFile { shelf.setComplete(id) }
        shelf.trim(open: id)
    }

    // MARK: Chapters

    /// An EPUB chapter as the server has it.
    func chapter(_ i: Int, _ loaded: Loaded) async throws -> String {
        if let data = shelf.data(id, Self.chapterFile(i)) { return String(decoding: data, as: UTF8.self) }
        let data = try await api.epubFile(documentID: id, path: loaded.files[i])
        shelf.store(id, Self.chapterFile(i), data)
        return String(decoding: data, as: UTF8.self)
    }

    /// The page's "chapter" command for one of its chapters.
    func command(_ i: Int, _ loaded: Loaded) async throws -> String {
        let book = loaded.book
        let title = book.chapterTitle(at: book.position(chapter: i, word: 0))
        if let text = book.text {
            return PageCommand.text(chapter: i, title: title, language: book.language, blocks: text.blocks(part: i)).json
        }
        let xhtml = try await chapter(i, loaded)
        let file = loaded.files[i]
        if isMock { for f in BookFiles.files(of: xhtml, chapter: file) { await savePicture(f) } }
        let filled = BookFiles.filled(xhtml, chapter: file) { shelf.data(id, "file-" + $0) }
        // What isn't on this device the page loads itself, with a pass in the address.
        let folder = api.epubFolder(documentID: id, of: file, ticket: await pass.current(api, id))
        return PageCommand.epub(chapter: i, title: title, language: book.language, xhtml: filled, base: folder.absoluteString).json
    }

    /// An EPUB chapter's words from its file, for the voice.
    func words(_ i: Int, _ loaded: Loaded) async throws -> ChapterWords { ChapterWords(xhtml: try await chapter(i, loaded)) }

    /// The same when the chapter is on this device.
    func savedWords(_ i: Int) -> ChapterWords? {
        shelf.data(id, Self.chapterFile(i)).map { ChapterWords(xhtml: String(decoding: $0, as: UTF8.self)) }
    }

    private func savePicture(_ file: String) async {
        let name = "file-" + file
        guard !shelf.has(id, name), let data = try? await api.epubFile(documentID: id, path: file) else { return }
        shelf.store(id, name, data)
    }

    /// The whole book, for later without a connection: its chapters from the
    /// one that is open on, then the pictures in them. Ends quietly when the
    /// connection does; the next opening goes on.
    func saveAll(_ loaded: Loaded, from start: Int) async {
        guard loaded.book.isEpub, shelf.entry(id)?.complete == false else { return }
        let order = Array(loaded.files.indices[min(start, loaded.files.count - 1)...]) + Array(0..<min(start, loaded.files.count - 1))
        var pictures: [String] = []
        for i in order {
            guard !Task.isCancelled, let xhtml = try? await chapter(i, loaded) else { return }
            pictures += BookFiles.files(of: xhtml, chapter: loaded.files[i])
        }
        var seen = Set<String>()
        for f in pictures where seen.insert(f).inserted {
            guard !Task.isCancelled else { return }
            await savePicture(f)
        }
        shelf.setComplete(id)
        shelf.trim(open: id)
    }
}

/// The pass that lets the page load a book's pictures: good for 12 hours.
private actor BookPass {
    private var ticket: DocTicket?

    func current(_ api: any NeuroPalAPI, _ id: String) async -> String? {
        if let ticket, ticket.expiresAt.map({ $0 > Date().addingTimeInterval(900) }) ?? true { return ticket.ticket }
        // Without one (no connection) the chapter still shows, without what isn't saved.
        guard let fresh = try? await api.ticket(documentID: id) else { return nil }
        ticket = fresh
        return fresh.ticket
    }
}
