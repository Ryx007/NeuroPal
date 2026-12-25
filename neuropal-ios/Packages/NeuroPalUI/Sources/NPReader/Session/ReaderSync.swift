import Foundation
import NPCore
import NPReading

/// Places and marks of documents that were closed without a connection:
/// they go to the server when there is one again.
@MainActor
enum ReaderSync {
    private static var running: Task<Void, Never>?

    /// - Parameter open: the document being read looks after itself.
    static func send(_ api: any NeuroPalAPI, except open: String?) {
        guard running == nil else { return }
        let shelf = ReaderStores.shelf
        running = Task {
            defer { running = nil }
            let waiting = await Task.detached { shelf.waiting() }.value
            for id in waiting where id != open {
                guard !Task.isCancelled else { return }
                do {
                    try await sendPlace(id, api, shelf)
                    try await sendMarks(id, api, shelf)
                } catch APIError.notFound {
                    // Deleted on another device.
                    shelf.forget(id)
                } catch APIError.offline, APIError.unauthorized {
                    return // no connection yet: next time
                } catch {
                    // One the server doesn't take doesn't hold up the others.
                }
            }
        }
    }

    static func stop() { running?.cancel() }

    private static func sendPlace(_ id: String, _ api: any NeuroPalAPI, _ shelf: DocumentShelf) async throws {
        guard var kept = shelf.place(id), kept.unsent else { return }
        // Read on elsewhere while this device was offline: it waits until the
        // document is opened, where the person sees both places.
        let isEpub = kept.isEpub ?? (kept.place.position != kept.lastWordIndex)
        guard kept.place.mayGo(over: try await api.readingProgress(id: id).place(isEpub: isEpub), heard: kept.heard) else { return }
        try await api.saveReadingProgress(id: id, ReadingProgressUpdate(progress: kept.progress, lastWordIndex: kept.lastWordIndex, lastPage: kept.lastPage, at: kept.place.at))
        guard shelf.place(id) == kept else { return }
        kept.unsent = false
        kept.heard = kept.place.at
        shelf.savePlace(id, kept)
    }

    private static func sendMarks(_ id: String, _ api: any NeuroPalAPI, _ shelf: DocumentShelf) async throws {
        guard var marks = shelf.marks(id) else { return }
        while !marks.toSend.isEmpty {
            let sent = marks.toSend
            marks.received(try await api.syncAnnotations(documentID: id, sent), sent: sent)
            shelf.saveMarks(id, marks)
        }
    }
}
