import Foundation
import NPCore
import NPReading
import Observation

/// The library: what this device knew last at once, then what the server
/// says. Searching, sorting and filtering happen here, without asking anyone.
@MainActor
@Observable
final class LibraryModel {
    private(set) var documents: [NPDocument] = [] { didSet { if documents != oldValue { arrange() } } }
    /// Searched, filtered, sorted.
    private(set) var shown: [NPDocument] = []
    /// The one to go on with.
    private(set) var going: NPDocument?
    /// Where in it, when it was read on this device.
    private(set) var goingChapter: String?
    /// Something is known: from this device or from the server.
    private(set) var loaded = false
    private(set) var problem: String?
    var toast: Toast?

    var query = "" { didSet { if query != oldValue { arrange() } } }
    var look: Look { didSet { if look != oldValue { lookChanged(from: oldValue) } } }
    /// Choosing several; nil when not.
    var chosen: Set<String>?

    struct Look: Codable, Equatable {
        var filter = LibraryFilter.all
        var sort = LibrarySort.lastRead
        var asList = false
    }

    private static let lookKey = "np.library.look"
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var gone: Set<String> = []
    @ObservationIgnored private var trimmedCovers = false

    init() {
        look = DebugLaunch.mock ? Look() : UserDefaults.standard.data(forKey: Self.lookKey).flatMap { try? JSONDecoder().decode(Look.self, from: $0) } ?? Look()
        // A filter is for now: next time everything is there again.
        look.filter = .all
        if ReaderLaunch.libraryView == "list" { look.asList = true }
        if let query = ReaderLaunch.search { self.query = query }
    }

    var isNarrowed: Bool { look.filter != .all || !query.trimmingCharacters(in: .whitespaces).isEmpty }
    var isPreparing: Bool { documents.contains { $0.status.isProcessing } }
    func document(_ id: String) -> NPDocument? { documents.first { $0.id == id } }

    private func lookChanged(from old: Look) {
        if !DebugLaunch.mock { UserDefaults.standard.set(try? JSONEncoder().encode(look), forKey: Self.lookKey) }
        if look.filter != old.filter || look.sort != old.sort { arrange() }
    }

    private func arrange() {
        shown = LibraryRules.arrange(documents, filter: look.filter, sort: look.sort, query: query)
        let next = LibraryRules.continueReading(documents)
        if next != going {
            going = next
            let last = ReadingSnapshot.load()
            goingChapter = last?.documentID == next?.id ? last?.chapter : nil
        }
    }

    // MARK: Asking

    func start(_ api: any NeuroPalAPI) async {
        if !loaded {
            let shelf = ReaderStores.shelf
            let kept = await Task.detached { ReaderStores.library(on: shelf) }.value
            if !loaded, let kept, !kept.isEmpty {
                documents = kept
                loaded = true
            }
        }
        await refresh(api)
    }

    func refresh(_ api: any NeuroPalAPI) async {
        asked += 1
        let mine = asked
        do {
            let list = try await api.documents(query: nil).filter { !gone.contains($0.id) }
            guard mine == asked else { return }
            if problem != nil { problem = nil }
            loaded = true
            guard list != documents else { return }
            documents = list
            let shelf = ReaderStores.shelf
            ReaderStores.save(list, on: shelf)
            if !trimmedCovers {
                trimmedCovers = true
                let ids = Set(list.map(\.id))
                ReaderStores.disk.async { shelf.trimCovers(keeping: ids) }
            }
        } catch is CancellationError {
        } catch {
            guard mine == asked else { return }
            problem = ReaderCopy.problem(error)
            loaded = true
        }
    }

    // MARK: Changing

    private func change(_ id: String, _ body: (inout NPDocument) -> Void) {
        guard let i = documents.firstIndex(where: { $0.id == id }) else { return }
        body(&documents[i])
    }

    /// A book was closed: its new place shows at once.
    func wasRead(_ id: String, to fraction: Double) {
        change(id) {
            $0.readingProgress = fraction
            $0.lastReadAt = Date()
        }
    }

    func setFinished(_ list: [NPDocument], _ finished: Bool, _ api: any NeuroPalAPI) {
        chosen = nil
        let update = finished ? ReadingProgressUpdate(progress: 1) : ReadingProgressUpdate(progress: 0, lastWordIndex: 0, lastPage: 0)
        for d in list { place(d.id, update, api) }
        let what = list.count == 1 ? "“\(list[0].title)”" : "\(list.count) documents"
        guard finished else {
            toast = Toast(text: "\(what) marked as unread.")
            return
        }
        toast = Toast(text: "\(what) marked as finished.") { [weak self] in
            for d in list { self?.place(d.id, ReadingProgressUpdate(progress: d.readingProgress ?? 0), api) }
        }
    }

    private func place(_ id: String, _ update: ReadingProgressUpdate, _ api: any NeuroPalAPI) {
        let old = document(id)?.readingProgress
        change(id) { $0.readingProgress = update.progress }
        Task {
            do { try await api.saveReadingProgress(id: id, update) } catch {
                change(id) { $0.readingProgress = old }
                toast = Toast(text: ReaderCopy.problem(error))
            }
        }
    }

    /// A failed file, read again by the server.
    func processAgain(_ d: NPDocument, _ api: any NeuroPalAPI) async {
        do {
            try await api.reingestDocument(id: d.id)
            change(d.id) {
                $0.status = .pending
                $0.progress = 0
                $0.ingestError = nil
            }
            await refresh(api)
        } catch {
            toast = Toast(text: ReaderCopy.problem(error))
        }
    }

    /// Why it didn't work, or nil.
    func rename(_ d: NPDocument, title: String, subtitle: String?, _ api: any NeuroPalAPI) async -> String? {
        do {
            let new = try await api.renameDocument(id: d.id, title: title, subtitle: subtitle)
            change(d.id) {
                $0.title = new.title
                $0.subtitle = new.subtitle
            }
            ContinueReading.renamed(documentID: d.id, title: new.title)
            return nil
        } catch {
            return ReaderCopy.problem(error)
        }
    }

    /// For good: the person was asked before.
    func delete(_ list: [NPDocument], _ api: any NeuroPalAPI) async {
        chosen = nil
        let ids = Set(list.map(\.id))
        gone.formUnion(ids)
        documents.removeAll { ids.contains($0.id) }
        var back: [NPDocument] = []
        for d in list {
            do {
                try await api.deleteDocument(id: d.id)
                ReadAloudPlayer.existing?.stopIfReading(d.id)
                ContinueReading.forget(documentID: d.id)
                let shelf = ReaderStores.shelf
                ReaderStores.disk.async { shelf.forget(d.id) }
            } catch APIError.notFound {
                // (another device was faster)
            } catch {
                gone.remove(d.id)
                back.append(d)
                toast = Toast(text: "“\(d.title)” is still there. \(ReaderCopy.problem(error))")
            }
        }
        if !back.isEmpty { documents += back }
    }
}
