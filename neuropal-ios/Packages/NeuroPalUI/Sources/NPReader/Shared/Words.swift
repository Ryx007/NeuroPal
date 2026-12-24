import Foundation
import NPCore
import NPReading

/// The reader's wording: plain, calm, short. No exclamation marks.
enum ReaderCopy {
    /// Why a request failed, and what to do.
    static func problem(_ error: any Error) -> String {
        guard let api = error as? APIError else { return "That didn’t work. Try again in a moment." }
        switch api {
        case .offline: return "No connection right now. Try again when you’re online."
        case .rateLimited(let seconds):
            return seconds.map { "That was a lot in a short time. Try again in \($0) seconds." } ?? "That was a lot in a short time. Try again in a minute."
        case .unauthorized: return "Your session has ended. Sign in again to go on."
        case .notFound: return "This document isn’t in your library any more."
        case .server(status: 413, _): return "This file is too big to upload."
        case .server(let status, _) where status >= 500: return "The server is busy right now. Try again in a moment."
        case .server(_, let message): return message.isEmpty ? "The server couldn’t do that just now." : message
        default: return api.errorDescription ?? "That didn’t work. Try again in a moment."
        }
    }

    /// The same in place of a chapter.
    static func chapterProblem(_ error: any Error) -> String {
        (error as? APIError) == .offline ? "This part isn’t on this device yet. It loads when you’re online." : problem(error)
    }
}

extension DocumentType {
    var label: String {
        switch rawValue {
        case "pdf": return "PDF"
        case "epub": return "EPUB"
        case "docx": return "Word"
        case "pptx": return "Slides"
        case "md": return "Markdown"
        case "txt": return "Text"
        case "djvu": return "DjVu"
        case "arxiv": return "arXiv"
        case "web": return "Web page"
        default: return "File"
        }
    }

    /// Its pages exist as pictures (GET …/page/:n).
    var hasPageImages: Bool { rawValue == "pdf" || rawValue == "arxiv" }
}

extension NPDocument {
    /// Why it couldn’t be read, in plain words.
    var failureText: String {
        let reason = (ingestError ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return reason.isEmpty ? "This file couldn’t be read." : reason
    }

    /// "Preparing 62 %"
    var preparingText: String {
        let percent = progress.map { Int(($0 * 100).rounded(.down)) } ?? 0
        return percent > 0 ? "Preparing \(percent) %" : "Preparing"
    }

    /// How far, in words: nothing for one that wasn’t begun.
    func placeText(wordsPerMinute wpm: Double) -> String? {
        if isFinished { return "Finished" }
        guard let read = readingProgress, read > 0 else { return nil }
        guard let left = wordsLeft else { return "\(max(1, Int(read * 100))) % read" }
        return "\(ReadingStatus.duration(words: Double(left), wordsPerMinute: wpm)) left"
    }
}
