import AVFoundation
import NPCore
import Observation

/// Says something out loud that isn't reading: a voice sample, the phases of
/// the breathing guide. Audible with the ring switch off (many people keep it
/// off, and these are only spoken when someone asked for them), over quieter
/// music, and the music is back afterwards.
@MainActor
@Observable
public final class NPSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var speaking = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    /// Goes up with every utterance: the end of an old one changes nothing.
    @ObservationIgnored private var round = 0

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// - Parameters:
    ///   - voice: AVSpeechSynthesisVoice identifier; nil = the device's own for its language.
    ///   - rate: AVSpeechUtterance.rate.
    public func say(_ text: String, voice: String? = nil, rate: Float = AVSpeechUtteranceDefaultSpeechRate, pitch: Float = 1) {
        // Two voices at once help nobody: reading aloud pauses.
        NotificationCenter.default.post(name: AppNavigator.pausesReading, object: self)
        round += 1
        synthesizer.stopSpeaking(at: .immediate)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice.flatMap(AVSpeechSynthesisVoice.init(identifier:))
            ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        u.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
        u.pitchMultiplier = min(2, max(0.5, pitch))
        speaking = true
        synthesizer.speak(u)
    }

    public func stop() {
        guard speaking else { return }
        round += 1
        synthesizer.stopSpeaking(at: .immediate)
        rest()
    }

    private func rest() {
        speaking = false
        // A moment later: the next phase or sample may follow at once.
        let now = round
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard now == round, !speaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.synthesizer.isSpeaking { self.rest() } }
    }
}
