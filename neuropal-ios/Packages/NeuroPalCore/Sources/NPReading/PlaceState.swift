// Where the person is in one open document, and who gets told. One owner of
// the place, ported from packages/reader/src/place.js (which tells what went
// wrong without it) and checked against Fixtures/place-cases.json. No clock,
// no network: a state and an event in, a new state and what to do out.
import Foundation

public struct ReadingPlaceState: Sendable, Equatable {
    public enum Move: String, Sendable { case turn, voice, jump, scroll }

    /// What the server should be told. `place` is nil when only time was spent.
    public struct Update: Sendable, Equatable {
        public let place: ReadingPlace?
        public let seconds: Int
        public init(place: ReadingPlace?, seconds: Int) {
            self.place = place
            self.seconds = seconds
        }
    }

    public private(set) var position: Int
    public private(set) var at: String?
    /// Does anybody (this device, the server) know where the person was?
    public private(set) var known: Bool
    /// The stamp of the server's place this device last heard of.
    public private(set) var heard: String?
    /// The place still has to go to the server.
    public private(set) var unsent: Bool
    /// Did the person or the voice move in this app since it was opened?
    public private(set) var moved = false
    /// The page has to be taken to `position`.
    public private(set) var go = false
    /// "Back to page …": where the person was reading before a jump.
    public private(set) var back: Int?
    /// Turns since the last jump: a few of them, and this is where they read now.
    public private(set) var settled = 3
    /// Seconds read and not sent yet.
    public private(set) var seconds = 0.0

    /// The document is being opened.
    /// - Parameters:
    ///   - device: the place kept on this device, or nil.
    ///   - heard: what this device had heard of the server's place then.
    ///   - unsent: the server never got the kept one.
    public init(device: ReadingPlace?, heard: String? = nil, unsent: Bool = false) {
        position = device?.position ?? 0
        at = device?.at
        known = device != nil
        self.heard = heard
        self.unsent = unsent
    }

    private var here: ReadingPlace? { at.map { ReadingPlace(position: position, at: $0) } }

    /// The server has answered. Nil = it has no place for this document.
    public mutating func serverKnows(_ server: ReadingPlace?) {
        known = true
        guard let server else {
            // Only this device has one: the server should have it too.
            if at != nil { unsent = true }
            return
        }
        let before = heard
        heard = server.at
        guard let here else {
            go = server.position != position
            position = server.position
            at = server.at
            return
        }
        if ReadingPlace.newer(here, server) == here {
            unsent = unsent || server != here
            // Read somewhere else since this device last heard of it: this
            // place stands, that one is a tap away.
            if here.misses(server, heard: before) { back = server.position }
            return
        }
        let elsewhere = server.position != position
        // They were reading here: leave the way back.
        if elsewhere, moved { back = position }
        if elsewhere { settled = 0 }
        position = server.position
        at = server.at
        unsent = false
        go = elsewhere
    }

    /// The person or the voice is somewhere else now. Not for a new layout
    /// (type size, window): that shows the same place in another way.
    public mutating func move(to position: Int, now: String, how: Move = .turn) {
        if position == self.position, moved { return }
        // Looking around with several jumps keeps the place where reading stopped.
        if how == .jump, settled >= 3 { back = self.position }
        settled = how == .jump ? 0 : min(3, settled + 1)
        self.position = position
        at = at.map { $0 > now ? ReadingStamp.later(now, than: $0) : now } ?? now
        known = true
        moved = true
        unsent = true
        go = false
    }

    public mutating func read(seconds: Double) { self.seconds += max(0, seconds) }
    /// The page was taken to `position`.
    public mutating func shown() { go = false }
    /// The way back was used, or closed.
    public mutating func backDone() {
        back = nil
        settled = 3
    }
    /// It is only a few lines away: no other place to go back to.
    public mutating func withoutBack() { back = nil }

    /// What the server should be told, or nil when there is nothing: never a
    /// place nobody knows, never one that only was loaded.
    public var toSend: Update? {
        let whole = Int(seconds.rounded(.down))
        if known, unsent, let here { return Update(place: here, seconds: whole) }
        return whole >= 5 ? Update(place: nil, seconds: whole) : nil
    }

    /// The server has stored `sent` and says what holds now (nil from an older server).
    public mutating func sent(_ sent: Update, answer: ReadingPlace?) {
        seconds = max(0, seconds - Double(sent.seconds))
        heard = answer?.at ?? sent.place?.at ?? heard
        // Moved again while it was on its way: that still has to go.
        if let place = sent.place, place == here { unsent = false }
        if let answer, let at, answer.at > at { serverKnows(answer) }
    }
}

public extension ReadingPlace {
    /// Read somewhere else since this device last heard of it, without a word
    /// about it here.
    fileprivate func misses(_ server: ReadingPlace, heard: String?) -> Bool {
        server.position != position && server.at != at && (heard.map { server.at > $0 } ?? true)
    }

    /// May this place, kept here, go to the server while its document is
    /// closed? Not over one from another device that the person hasn't seen here.
    func mayGo(over server: ReadingPlace?, heard: String?) -> Bool {
        server.map { !misses($0, heard: heard) } ?? true
    }

    /// GET/PATCH …/progress → a place, or nil when the document was never opened.
    /// - Parameter at: `positionAt`, or `lastOpenedAt` from an older server.
    static func fromServer(isEpub: Bool, lastWordIndex: Double?, lastPage: Double?, at: Date?) -> ReadingPlace? {
        guard let at, let word = lastWordIndex, word.isFinite else { return nil }
        func whole(_ v: Double) -> Int { Int(max(0, v).rounded(.down)) }
        let stamp = ReadingStamp.string(at)
        guard isEpub else { return ReadingPlace(position: whole(word), at: stamp) }
        let chapter = lastPage.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return ReadingPlace(position: ReadingPosition.pack(chapter: whole(chapter), word: whole(word)), at: stamp)
    }
}
