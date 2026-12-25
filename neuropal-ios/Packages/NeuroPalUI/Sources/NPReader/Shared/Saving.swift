import Foundation
import NPCore
import NPReading
import WidgetKit

/// When to save: a moment after things stop changing, and at least every
/// 15 s while they go on (the voice reading), so a long listen isn't lost if
/// the app is closed.
@MainActor
final class SaveScheduler {
    var action: (@MainActor () async -> Void)?
    private let quiet: Double
    private var task: Task<Void, Never>?
    private var since: Date?

    init(quiet: Double) { self.quiet = quiet }

    func soon() {
        let now = Date()
        let first = since ?? now
        since = first
        task?.cancel()
        if now.timeIntervalSince(first) >= 15 {
            fire()
            return
        }
        task = Task { [weak self] in
            guard let quiet = self?.quiet else { return }
            try? await Task.sleep(for: .seconds(quiet))
            guard let self, !Task.isCancelled else { return }
            self.fire()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        since = nil
    }

    private func fire() {
        task = nil
        since = nil
        let run = self.action
        // Its own task: the next move must not cancel a save on its way.
        Task { await run?() }
    }
}

/// What Home and the widget show under "Continue reading": reading.json
/// (`ReadingSnapshot`) and the document's cover beside it. The widget reloads
/// when something it shows changed, at most every 30 seconds while reading,
/// and once when the book is closed.
@MainActor
enum ContinueReading {
    /// The widget's kind (NeuroPalWidgets).
    static let widgetKind = "io.neuropal.ios.reading"

    private static var lastReload = Date.distantPast
    private static var shown: ReadingSnapshot?
    /// Whose cover lies there, or is on its way.
    private static var cover: String?

    static func record(_ now: ReadingSnapshot, _ document: NPDocument?, _ api: any NeuroPalAPI, _ shelf: DocumentShelf, leaving: Bool) {
        if let document { bringCover(document, api, shelf) }
        now.save()
        guard !same(now, shown), leaving || Date().timeIntervalSince(lastReload) >= 30 else { return }
        reload(now)
    }

    private static func same(_ a: ReadingSnapshot, _ b: ReadingSnapshot?) -> Bool {
        guard var b else { return false }
        b.updatedAt = a.updatedAt
        if Int(a.progress * 100) == Int(b.progress * 100) { b.progress = a.progress }
        return a == b
    }

    private static func bringCover(_ d: NPDocument, _ api: any NeuroPalAPI, _ shelf: DocumentShelf) {
        let key = "\(d.id) \(d.version) \(d.hasCover)"
        guard cover != key else { return }
        cover = key
        // Another book's cover goes at once; the same one's stays until the new one is here.
        if ReadingSnapshot.load()?.documentID != d.id || !d.hasCover { SharedContainer.remove(ReadingSnapshot.coverName) }
        guard d.hasCover else { return }
        Task {
            let data = await Task.detached(priority: .utility) { await CoverLoader.data(d, api, shelf) }.value
            guard cover == key else { return }
            guard let data, !shelf.isOver else { return cover = nil }
            try? data.write(to: SharedContainer.url(ReadingSnapshot.coverName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if let shown { reload(shown) }
        }
    }

    /// A renamed document keeps its place under its new title.
    static func renamed(documentID: String, title: String) {
        guard var snapshot = ReadingSnapshot.load(), snapshot.documentID == documentID, snapshot.title != title else { return }
        snapshot.title = title
        snapshot.save()
        reload(snapshot)
    }

    /// A deleted document leaves Home and the widget.
    static func forget(documentID: String) {
        guard ReadingSnapshot.load()?.documentID == documentID else { return }
        SharedContainer.remove(ReadingSnapshot.fileName)
        SharedContainer.remove(ReadingSnapshot.coverName)
        cover = nil
        reload(nil)
    }

    /// Signed out (the app removed the files and reloads every widget).
    static func forgetShown() {
        shown = nil
        cover = nil
        lastReload = .distantPast
    }

    private static func reload(_ next: ReadingSnapshot?) {
        lastReload = Date()
        shown = next
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }
}
