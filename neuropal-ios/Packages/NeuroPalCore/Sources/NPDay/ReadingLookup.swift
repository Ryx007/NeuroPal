import Foundation
import NPCore

/// What is being read right now: Home's "Continue reading" and Pal's "What
/// now?" ask the same question.
public enum ReadingLookup {
    /// The newer of reading.json (what the reader on this device left) and the
    /// server's most recently read unfinished document. With
    /// `fallbackToFirst`, a document nobody opened yet when nothing is in
    /// progress (Home offers to start it).
    /// - Parameters:
    ///   - api: nil when signed out (reading.json alone is used).
    ///   - useSnapshot: false in previews and mock screenshots.
    public static func current(api: (any NeuroPalAPI)?, useSnapshot: Bool, wordsPerMinute: Double = 180,
                               fallbackToFirst: Bool = false) async -> PalLogic.ReadingItem? {
        let here = useSnapshot ? ReadingSnapshot.load().map(PalLogic.ReadingItem.init) : nil
        guard let api, let docs = try? await api.documents(query: nil) else { return unfinished(here) }
        // Deleted meanwhile: it isn't offered any more.
        let mine = unfinished(here.flatMap { h in docs.contains { $0.id == h.id } ? h : nil })
        let theirs = PalLogic.unfinishedReading(docs, wordsPerMinute: wordsPerMinute)
        if let mine, (mine.lastReadAt ?? .distantPast) >= (theirs?.lastReadAt ?? .distantPast) || mine.id == theirs?.id { return mine }
        if let theirs { return theirs }
        guard fallbackToFirst, let first = docs.first(where: { $0.status == .ready && ($0.readingProgress ?? 0) < 1 }) else { return nil }
        return PalLogic.ReadingItem(first, wordsPerMinute: wordsPerMinute)
    }

    private static func unfinished(_ item: PalLogic.ReadingItem?) -> PalLogic.ReadingItem? {
        item.flatMap { $0.progress < 1 ? $0 : nil }
    }
}
