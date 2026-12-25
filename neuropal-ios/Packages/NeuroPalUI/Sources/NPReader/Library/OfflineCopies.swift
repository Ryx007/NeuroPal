import NPCore
import NPReading
import Observation

/// Documents the person asked to keep on this device, and which of them are
/// all here. (The last ones opened are here too, by themselves.)
@MainActor
@Observable
final class OfflineCopies {
    static let shared = OfflineCopies()
    private(set) var kept: Set<String> = []
    /// Here with all their parts, kept or only opened lately.
    private(set) var complete: Set<String> = []
    private(set) var saving: Set<String> = []
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    func refresh() async {
        let shelf = ReaderStores.shelf
        let entries = await Task.detached { shelf.entries() }.value
        guard !shelf.isOver else { return }
        let nowKept = Set(entries.filter(\.kept).map(\.id)), nowComplete = Set(entries.filter(\.complete).map(\.id))
        if kept != nowKept { kept = nowKept }
        if complete != nowComplete { complete = nowComplete }
    }

    func keep(_ d: NPDocument, _ on: Bool, _ api: any NeuroPalAPI) {
        let shelf = ReaderStores.shelf, id = d.id
        tasks[id]?.cancel()
        tasks[id] = nil
        guard on else {
            kept.remove(id)
            saving.remove(id)
            ReaderStores.disk.async { shelf.setKept(id, false) }
            return
        }
        kept.insert(id)
        saving.insert(id)
        tasks[id] = Task {
            await Task.detached(priority: .utility) {
                if shelf.entry(id) == nil { shelf.open(id, version: nil, title: d.title) }
                shelf.setKept(id, true)
                let content = ReaderContent(id: id, api: api, shelf: shelf)
                var loaded = await content.saved()
                if loaded == nil { loaded = try? await content.fetch(d) }
                if let loaded { await content.saveAll(loaded, from: 0) }
            }.value
            guard !Task.isCancelled else { return }
            tasks[id] = nil
            saving.remove(id)
            await refresh()
        }
    }

    /// Goes on with what was interrupted.
    func finish(_ documents: [NPDocument], _ api: any NeuroPalAPI) {
        for d in documents where kept.contains(d.id) && !complete.contains(d.id) && !saving.contains(d.id) && d.status == .ready { keep(d, true, api) }
    }

    func forget() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        kept = []
        complete = []
        saving = []
    }
}
