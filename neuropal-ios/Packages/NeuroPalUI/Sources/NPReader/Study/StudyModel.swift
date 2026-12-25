import Foundation
import NPCore
import NPDay
import NPReading
import Observation
import SwiftUI

/// What the study tools made from the open document. A request goes on while
/// the panel is closed; results stay while the document is open, and the
/// deck of cards stays on this device.
@MainActor
@Observable
final class StudyModel {
    enum Tool: String, CaseIterable, Identifiable {
        case summary, quiz, cheatsheet, flashcards, explain
        var id: String { rawValue }

        var title: String {
            switch self {
            case .summary: return "Summary"
            case .quiz: return "Quiz"
            case .cheatsheet: return "Cheat sheet"
            case .flashcards: return "Cards"
            case .explain: return "Explain"
            }
        }

        /// In a sentence: "Your … is ready."
        var noun: String {
            switch self {
            case .cheatsheet: return "cheat sheet"
            case .flashcards: return "deck of cards"
            case .explain: return "explanation"
            default: return rawValue
            }
        }
    }

    struct Result: Equatable {
        let text: String
        let citations: [Citation]
        let quiz: StudyQuiz?
        /// Not about the document but about the person: people to call come with it.
        var care = false
    }

    struct Slot: Equatable {
        var result: Result?
        var isWorking = false
        var problem: String?
    }

    let documentID: String
    var tool = Tool.summary
    var depth = StudyRequest.Depth.intuitive
    var questions = 10
    var difficulty = StudyRequest.Difficulty.mixed
    var cardCount = 15
    private(set) var slots: [Tool: Slot] = [:]
    /// Explain: the words picked in the document.
    private(set) var passage: String?
    /// Quiz: whose answers are showing.
    var revealed: Set<Int> = []
    private(set) var deck: StudyDeck?
    var flipped = false
    @ObservationIgnored private let shelf: DocumentShelf
    @ObservationIgnored private var tasks: [Tool: Task<Void, Never>] = [:]

    init(documentID: String, shelf: DocumentShelf) {
        self.documentID = documentID
        self.shelf = shelf
    }

    func slot(_ t: Tool) -> Slot { slots[t] ?? Slot() }

    func loadDeck() async {
        guard deck == nil else { return }
        let shelf = self.shelf, id = documentID
        let kept = await Task.detached { shelf.deck(id) }.value
        if deck == nil { deck = kept }
    }

    // MARK: Making things

    func make(_ t: Tool, in session: ReaderSession) {
        guard !slot(t).isWorking else { return }
        if t == .explain, passage == nil { return }
        slots[t, default: Slot()].isWorking = true
        slots[t]?.problem = nil
        let api = session.api, id = documentID, passage = self.passage
        let request: StudyRequest? = switch t {
        case .summary: .summary(depth)
        case .quiz: .quiz(count: questions, difficulty)
        case .cheatsheet: .cheatsheet
        case .explain: .explain(passage: passage ?? "", depth)
        case .flashcards: nil
        }
        let count = cardCount
        tasks[t] = Task { [weak self, weak session] in
            do {
                if let request {
                    let answer = try await api.study(documentID: id, request)
                    guard let self, !Task.isCancelled else { return }
                    guard !answer.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw APIError.server(status: 502, message: "") }
                    if t == .quiz { self.revealed = [] }
                    self.slots[t] = Slot(result: Result(text: answer.answer, citations: answer.citations, quiz: t == .quiz ? StudyQuiz(answer.answer) : nil, care: answer.mode == "safety"))
                } else {
                    let cards = try await api.flashcards(documentID: id, count: count)
                    guard let self, !Task.isCancelled else { return }
                    guard let made = StudyDeck(cards, madeAt: Date()) else { throw APIError.server(status: 502, message: "") }
                    self.flipped = false
                    self.change(made)
                    self.slots[t] = Slot()
                }
                // Somebody who went on reading hears about it once.
                if let session, session.panel != .study || self?.tool != t { session.say("Your \(t.noun) is ready, in Study.") } else {
                    AccessibilityNotification.Announcement("Your \(t.noun) is ready").post()
                }
            } catch {
                guard let self, !Task.isCancelled, !(error is CancellationError) else { return }
                self.slots[t]?.isWorking = false
                self.slots[t]?.problem = Self.problem(error, t.noun)
            }
        }
    }

    func stop(_ t: Tool) {
        tasks[t]?.cancel()
        slots[t]?.isWorking = false
    }

    func close() { tasks.values.forEach { $0.cancel() } }

    /// Explains the words picked in the document.
    func explain(_ text: String, in session: ReaderSession) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        stop(.explain)
        passage = words
        slots[.explain] = Slot()
        tool = .explain
        if PalLogic.soundsLikeOwnCrisis(words) {
            // It never leaves this device.
            slots[.explain] = Slot(result: Result(text: PalLogic.crisisReply, citations: [], quiz: nil, care: true))
            AccessibilityNotification.Announcement(PalLogic.crisisReply).post()
        } else {
            make(.explain, in: session)
        }
    }

    static func problem(_ error: any Error, _ noun: String) -> String {
        switch error as? APIError {
        case .server(status: 409, _): return "This document is still being prepared. Study works once that is done."
        case .server(status: 503, _): return "The AI is busy right now. Try again in a little while."
        case .rateLimited(let wait): return wait.map { "Too many at once. Try again in \($0) seconds." } ?? "That was today’s last AI answer. Reading and listening still work."
        case .server(let status, _) where status >= 500: return "Your \(noun) couldn’t be made this time. It often works the second time."
        default: return ReaderCopy.problem(error)
        }
    }

    // MARK: Cards

    private func change(_ next: StudyDeck) {
        deck = next
        let shelf = self.shelf, id = documentID
        ReaderStores.disk.async { shelf.saveDeck(id, next) }
    }

    func grade(gotIt: Bool) {
        guard var d = deck else { return }
        d.grade(gotIt: gotIt)
        flipped = false
        change(d)
    }

    func shuffle() {
        guard var d = deck else { return }
        d.restart(d.cards.indices.shuffled())
        flipped = false
        change(d)
    }
}
