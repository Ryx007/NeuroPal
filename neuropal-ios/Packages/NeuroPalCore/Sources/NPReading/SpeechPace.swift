import Foundation

/// Notices a voice nobody can hear. With nothing to play to (a call has the
/// sound, the audio system isn't there yet) iOS speaks as fast as it can
/// calculate: a chapter is over in a minute, and the reading place with it.
public struct SpeechPace: Sendable {
    /// Short stretches vary too much: some 40 words are looked at together.
    static let stretch = 240

    private var characters = 0
    private var seconds = 0.0
    private var due = 0.0

    public init() {}

    /// Nothing counted yet: a new stretch begins.
    public var isEmpty: Bool { characters == 0 }

    /// Counts what was just spoken. True when the last stretch went by far too fast for any voice.
    public mutating func isTooFast(after characters: Int, in seconds: Double, wordsPerMinute: Double) -> Bool {
        self.characters += characters
        self.seconds += seconds
        due += Double(characters) / (wordsPerMinute * 6 / 60) // six letters a word, with the space
        guard self.characters >= Self.stretch else { return false }
        let tooFast = self.seconds < due * 0.4
        self = SpeechPace()
        return tooFast
    }
}
