import Foundation
import NPCore
import NPDay
import NPReading
import Observation
import SwiftUI

/// A conversation with the open document: its history, sending, problems in
/// plain words with a way to try again. The thread continues the last one.
@MainActor
@Observable
final class AskModel {
    struct Item: Identifiable, Equatable {
        enum Kind: Equatable {
            case question
            case answer
            /// The person wrote about themselves: Pal's careful words and people to call.
            case care
            /// The question wasn't answered; the message says why.
            case problem(String)
        }

        let id: String
        var kind: Kind
        var text: String
        var citations: [Citation]
        /// For a problem: the question to try again.
        var question: String?
    }

    let documentID: String
    private(set) var items: [Item] = []
    var input = ""
    /// Words picked in the document: the question is about them.
    var quote: String?
    private(set) var sending = false
    private(set) var loaded = false
    @ObservationIgnored private var threadID: String?

    init(documentID: String) { self.documentID = documentID }

    func load(_ api: any NeuroPalAPI) async {
        guard !loaded else { return }
        do {
            let history = try await api.chat(documentID: documentID, threadID: nil)
            items = history.compactMap(Self.item) + items
            threadID = history.last(where: { $0.threadId != nil })?.threadId
            loaded = true
        } catch {
            // Earlier answers are missing; asking still works.
        }
    }

    private static func item(_ m: ChatMessage) -> Item? {
        if m.role == .user { return Item(id: m.id, kind: .question, text: m.content, citations: []) }
        if m.role == .assistant { return Item(id: m.id, kind: .answer, text: m.content, citations: m.citations) }
        return nil
    }

    func send(_ raw: String, _ api: any NeuroPalAPI) async {
        let typed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !sending else { return }
        let question = quote.map { "About this passage: “\($0.prefix(1200))”\n\n\(typed)" } ?? typed
        quote = nil
        items.append(Item(id: UUID().uuidString, kind: .question, text: question, citations: []))
        if PalLogic.soundsLikeOwnCrisis(typed) {
            // It never leaves this device.
            care(PalLogic.crisisReply)
            return
        }
        sending = true
        defer { sending = false }
        do {
            let answer = try await api.ask(documentID: documentID, question: question, threadID: threadID)
            threadID = answer.threadId ?? threadID
            if answer.mode == "safety" { return care(answer.answer) }
            items.append(Item(id: UUID().uuidString, kind: .answer, text: answer.answer, citations: answer.citations))
            AccessibilityNotification.Announcement("Answer ready").post()
        } catch {
            let message = ReaderCopy.problem(error)
            items.append(Item(id: UUID().uuidString, kind: .problem(message), text: "", citations: [], question: question))
            AccessibilityNotification.Announcement("The question wasn’t answered. \(message)").post()
        }
    }

    private func care(_ words: String) {
        items.append(Item(id: UUID().uuidString, kind: .care, text: words, citations: []))
        AccessibilityNotification.Announcement(words).post()
    }

    /// Try a failed question again (its question and the problem go away first).
    func retry(_ problem: Item, _ api: any NeuroPalAPI) async {
        guard let question = problem.question, let index = items.firstIndex(of: problem) else { return }
        items.remove(at: index)
        if index > 0, items[index - 1].kind == .question, items[index - 1].text == question { items.remove(at: index - 1) }
        await send(question, api)
    }
}

extension Citation {
    /// "Page 4, Limits", numbered as the answer counts it.
    func label(_ number: Int) -> String {
        let parts = [page.map { "Page \($0)" }, sectionHeading?.trimmingCharacters(in: .whitespaces)].compactMap { $0 }.filter { !$0.isEmpty }
        return "\(number). " + (parts.isEmpty ? "Source" : parts.joined(separator: ", "))
    }
}

extension ReaderSession {
    /// Shows the passage a source quotes. The model may have shortened it, so
    /// its first words are looked for; the page it names is the second best.
    func show(_ c: Citation) async {
        guard let loaded else { return }
        let quote = c.excerpt ?? ""
        let words = ReadingText.searchQuery(String(quote.prefix(200)))
        var found: ClosedRange<Int>?
        for length in [12, 6, 4] where found == nil && words.count >= min(length, 4) {
            let query = Array(words.prefix(length))
            if let text = loaded.book.text {
                found = await Task.detached { ReadingText.search(ReadingText.searchIndex(text.words), for: query, limit: 1).first.map { $0.start...$0.end } }.value
            } else if let hit = try? await api.epubSearch(documentID: documentID, query: query.joined(separator: " ")).hits.first {
                found = ReadingPosition.pack(chapter: hit.chapter, word: hit.start)...ReadingPosition.pack(chapter: hit.chapter, word: hit.end)
            }
        }
        skimming = false
        if let found {
            jump(to: found.lowerBound, flash: found)
        } else if let page = c.page, goToPage(String(page)) {
            say("The passage itself wasn’t found. This is its page.")
        } else {
            say("This passage wasn’t found in the text.")
        }
    }
}
