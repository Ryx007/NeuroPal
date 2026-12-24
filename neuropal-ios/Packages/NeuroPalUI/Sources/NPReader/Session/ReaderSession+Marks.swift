import Foundation
import NPCore
import NPReading
import UIKit

// Bookmarks, highlights and notes: on this device first, then to the server.
extension ReaderSession {
    /// Highlights as the page paints them.
    var pageMarks: [PageMark] {
        guard let book else { return [] }
        return marks.live.compactMap { a in
            guard a.kind == .highlight, let color = a.color else { return nil }
            let at = book.screen(a.wordStart)
            return PageMark(id: a.id, chapter: at.chapter, start: at.word, end: at.word + a.wordEnd - a.wordStart, color: color.rawValue, note: !a.note.isEmpty)
        }
    }

    func mark(_ id: String) -> ReadingAnnotation? { marks.live.first { $0.id == id } }

    private func apply(_ next: [ReadingAnnotation]) {
        var m = marks
        m.apply(next)
        change(marks: m)
        page.send(.marks(pageMarks))
        refreshBookmark()
        saveMarks()
        marksSaver.soon()
    }

    func saveMarks() {
        let id = documentID, m = marks
        ReaderStores.disk.async { [shelf] in shelf.saveMarks(id, m) }
    }

    /// The words of a range, for the list of notes.
    private func words(_ start: Int, _ end: Int) -> String {
        guard let book else { return "" }
        if let text = book.text { return text.words[max(0, start)..<min(text.words.count, max(start, end) + 1)].joined(separator: " ") }
        let (chapter, first) = ReadingPosition.unpack(start)
        guard let w = chapterWords[chapter], first < w.words.count else { return "" }
        let last = min(w.words.count - 1, first + end - start)
        return (first...max(first, last)).reduce(into: "") { out, i in
            if w.kind(i) == .word { out += (out.isEmpty || w.glued.contains(i) ? "" : " ") + w.words[i] }
        }
    }

    private func label(_ position: Int) -> String? { book?.pages.label(at: position) }

    // MARK: Bookmarks

    func toggleBookmark() {
        guard let view else { return }
        tick()
        let r = ReadingAnnotations.toggleBookmark(marks.items, id: UUID().uuidString, from: view.lowerBound, to: view.upperBound - 1,
                                                  excerpt: words(view.lowerBound, min(view.lowerBound + 13, view.upperBound - 1)), page: label(view.lowerBound), now: now)
        apply(r.items)
        if UIAccessibility.isVoiceOverRunning { UIAccessibility.post(notification: .announcement, argument: r.added ? "Bookmark added" : "Bookmark removed") }
    }

    // MARK: Highlights and notes

    /// Highlights the selected words. Returns the highlight's id.
    @discardableResult
    func highlightSelection(_ color: HighlightColour) -> String? {
        guard let s = selection, let book else { return nil }
        let start = book.position(chapter: s.chapter, word: s.start)
        let r = ReadingAnnotations.highlight(marks.items, id: UUID().uuidString, wordStart: start, wordEnd: start + s.end - s.start, color: color.rawValue,
                                             page: label(start), now: now) { self.words($0, $1) }
        apply(r.items)
        clearSelection()
        return r.id
    }

    func recolour(_ id: String, _ color: HighlightColour) {
        apply(ReadingAnnotations.edit(marks.items, id: id, color: color, now: now))
        openMark = nil
    }

    func write(note: String, on id: String) { apply(ReadingAnnotations.edit(marks.items, id: id, note: note, now: now)) }

    /// Deletes with a way back for a few seconds.
    func delete(_ a: ReadingAnnotation) {
        openMark = nil
        apply(ReadingAnnotations.delete(marks.items, id: a.id, now: now))
        say(a.kind == .bookmark ? "Bookmark removed." : a.note.isEmpty ? "Highlight removed." : "Note removed.") { [weak self] in
            guard let self else { return }
            // As something new: the deletion may have reached the server already.
            let back = ReadingAnnotation(id: UUID().uuidString, kind: a.kind.rawValue, wordStart: Double(a.wordStart), wordEnd: Double(a.wordEnd),
                                         color: a.color?.rawValue, excerpt: a.excerpt, note: a.note, page: a.page, createdAt: a.createdAt, updatedAt: self.now)
            if let back { self.apply(ReadingAnnotations.sorted(self.marks.items + [back])) }
        }
    }

    func clearSelection() {
        selection = nil
        page.send(.clear)
    }

    var selectedText: String { selection?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    /// Everything as Markdown, to take out.
    var exportedNotes: String {
        ReadingAnnotations.markdown(title: title, author: document?.authors.joined(separator: ", ") ?? "", marks.items) { [book] a in book?.chapterTitle(at: a.wordStart) ?? "" }
    }

    // MARK: Sync

    func sendMarks() async {
        guard !sendingMarks else { return }
        sendingMarks = true
        defer { sendingMarks = false }
        // One question even with nothing to send: another device may have more.
        repeat {
            let sent = marks.toSend
            guard let answer = try? await api.syncAnnotations(documentID: documentID, sent) else { return }
            var m = marks
            m.received(answer, sent: sent)
            guard m != marks else { return }
            change(marks: m)
            page.send(.marks(pageMarks))
            refreshBookmark()
            saveMarks()
        } while !marks.toSend.isEmpty && !Task.isCancelled
    }
}
