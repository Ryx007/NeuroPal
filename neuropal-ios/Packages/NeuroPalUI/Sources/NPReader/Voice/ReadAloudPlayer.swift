import AVFoundation
import MediaPlayer
import NPCore
import NPReading
import NPTheme
import Observation
import UIKit

/// The app's one read-aloud voice. A single instance, so the lock screen,
/// the remote controls and the audio session always agree about what's
/// playing; the open document hooks in with `onWord`.
///
/// Speech runs utterance by utterance (`SpokenText`), three queued ahead. The
/// spoken word comes from `willSpeakRangeOfSpeechString`. Pausing stops the
/// synthesizer; playing restarts at the current word (reliable across voice
/// and speed changes, and after an interruption).
@MainActor
@Observable
final class ReadAloudPlayer {
    static let shared = ReadAloudPlayer()
    /// The player when there is one already. Making it starts the speech
    /// synthesizer: nothing to do only to stop it.
    static var existing: ReadAloudPlayer? { wasMade ? shared : nil }
    private static var wasMade = false

    /// What the voice reads: a text, or one chapter of a book.
    struct Script {
        /// Tells one content from another.
        let id: String
        let text: SpokenText
        /// For the lock screen.
        let title: String
        let subtitle: String
        /// The document's own; nil when it can't be told.
        let language: String?
    }

    /// The document the voice belongs to.
    private(set) var documentID: String?
    private(set) var isPlaying = false

    /// The word being spoken, or where the voice starts next.
    @ObservationIgnored private(set) var word = 0
    @ObservationIgnored private(set) var script: Script?
    /// For the lock screen.
    @ObservationIgnored var cover: UIImage? {
        didSet {
            guard cover !== oldValue else { return }
            artwork = cover.map(lockScreenPicture)
            updateNowPlaying()
        }
    }
    @ObservationIgnored private var artwork: MPMediaItemArtwork?

    /// The open document: every spoken word, the end of the script, and the
    /// remote "next/previous" buttons.
    @ObservationIgnored var onWord: (@MainActor (Int) -> Void)?
    @ObservationIgnored var onFinish: (@MainActor () -> Void)?
    @ObservationIgnored var onStep: (@MainActor (_ forward: Bool) -> Void)?
    /// Played or paused, from wherever.
    @ObservationIgnored var onState: (@MainActor () -> Void)?
    /// It spoke without a sound and stopped, back where that began.
    @ObservationIgnored var onSilence: (@MainActor () -> Void)?

    @ObservationIgnored private var settings = VoiceSettings()
    @ObservationIgnored private var voice: AVSpeechSynthesisVoice?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private let delegate = SpeechDelegate()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var queued: [ObjectIdentifier: Queued] = [:]
    @ObservationIgnored private var nextUnit = 0
    @ObservationIgnored private var pace = SpeechPace()
    /// Where the stretch that `pace` counts began.
    @ObservationIgnored private var paceFrom = 0
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var restartWork: DispatchWorkItem?
    @ObservationIgnored private var commandsReady = false
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var commandTargets: [Any] = []

    private struct Queued {
        let generation: Int
        let utterance: AVSpeechUtterance
        let said: SpokenText.Utterance
    }

    private init() {
        Self.wasMade = true
        synth.usesApplicationAudioSession = true
        synth.delegate = delegate
        delegate.player = self
        observeSession()
    }

    // MARK: Content

    /// Load content (stopping whatever else was reading).
    func load(_ script: Script, documentID: String, at word: Int) {
        halt()
        self.script = script
        if self.documentID != documentID { self.documentID = documentID }
        self.word = clamp(word)
        voice = VoiceChoice.voice(for: script.language, settings: settings)
        updateNowPlaying()
    }

    func isReading(_ documentID: String) -> Bool { self.documentID == documentID }

    /// Stop and forget the content (its document was closed).
    func stop() {
        halt()
        script = nil
        documentID = nil
        cover = nil
        onWord = nil
        onFinish = nil
        onStep = nil
        onState = nil
        onSilence = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        setCommandsEnabled(false)
        deactivateSoon()
    }

    func stopIfReading(_ documentID: String) {
        if self.documentID == documentID { stop() }
    }

    // MARK: Transport

    func play(from start: Int? = nil) {
        guard let script, script.text.count > 0 else { return }
        prepareCommands()
        activateSession()
        resumeAfterInterruption = false
        generation += 1
        let gen = generation
        queued.removeAll()
        restartWork?.cancel()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        word = clamp(start ?? word)
        pace = SpeechPace()
        setPlaying(true)
        nextUnit = script.text.unit(at: word)
        updateNowPlaying()
        // Speak on the next turn of the run loop: a stop and a speak in the
        // same turn can drop the new utterance.
        DispatchQueue.main.async { [weak self] in
            onMain {
                guard let self, self.generation == gen, self.isPlaying else { return }
                self.fill(from: self.word)
            }
        }
    }

    func pause() {
        resumeAfterInterruption = false
        guard isPlaying else { return }
        halt()
        updateNowPlaying()
        deactivateSoon()
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    /// Move the voice (keeps reading if it was).
    func seek(to word: Int) {
        guard script != nil else { return }
        let target = clamp(word)
        if isPlaying {
            play(from: target)
        } else {
            self.word = target
            updateNowPlaying()
        }
    }

    /// Speed, pitch and voice. A change while reading restarts at the current word.
    func apply(_ next: VoiceSettings) {
        guard next != settings else { return }
        settings = next
        if let script { voice = VoiceChoice.voice(for: script.language, settings: next) }
        guard isPlaying else {
            updateNowPlaying()
            return
        }
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            onMain {
                guard let self, self.isPlaying else { return }
                self.play(from: self.word)
            }
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    // MARK: Queue

    private func setPlaying(_ on: Bool) {
        guard isPlaying != on else { return }
        isPlaying = on
        onState?()
    }

    private func halt() {
        generation += 1
        queued.removeAll()
        restartWork?.cancel()
        pace = SpeechPace()
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        setPlaying(false)
    }

    private func fill(from start: Int?) {
        guard let text = script?.text else { return }
        var from = start
        while queued.count < 3, nextUnit < text.units.count {
            let unit = nextUnit
            nextUnit += 1
            // (a unit of pictures only says nothing)
            guard let said = text.utterance(unit, from: from ?? 0) else {
                from = nil
                continue
            }
            from = nil
            let utterance = AVSpeechUtterance(string: said.text)
            utterance.rate = AppPreferences.speechRate(forWordsPerMinute: settings.wordsPerMinute)
            utterance.pitchMultiplier = Float(min(2, max(0.5, settings.pitch)))
            utterance.volume = settings.muted ? 0 : 1
            utterance.voice = voice
            utterance.postUtteranceDelay = text.pauses[unit]
            utterance.prefersAssistiveTechnologySettings = false
            queued[ObjectIdentifier(utterance)] = Queued(generation: generation, utterance: utterance, said: said)
            synth.speak(utterance)
        }
        if queued.isEmpty, nextUnit >= text.units.count { finished() }
    }

    private func finished() {
        word = max(0, (script?.text.count ?? 1) - 1)
        // The document may carry straight on (the next chapter, read ahead):
        // the session never drops, and iOS keeps the app running.
        let gen = generation
        onFinish?()
        guard generation == gen else { return }
        setPlaying(false)
        updateNowPlaying()
        // Long enough for a chapter that is still on its way.
        deactivateSoon(after: 40)
    }

    private func clamp(_ w: Int) -> Int { min(max(0, w), max(0, (script?.text.count ?? 1) - 1)) }

    private func setWord(_ w: Int) {
        guard w != word else { return }
        word = w
        onWord?(w)
    }

    // MARK: Synthesizer callbacks (hopped to the main actor by SpeechDelegate)

    /// The queue entry of this very utterance. Callbacks carry the object
    /// itself, so a late one can never match a newer utterance that happens
    /// to reuse a freed one's address.
    private func entry(_ utterance: AVSpeechUtterance) -> Queued? {
        guard let q = queued[ObjectIdentifier(utterance)], q.utterance === utterance else { return nil }
        return q
    }

    fileprivate func didStart(_ utterance: AVSpeechUtterance) {
        guard let q = entry(utterance), q.generation == generation, let first = q.said.words.first else { return }
        startedAt = Date()
        if pace.isEmpty { paceFrom = first }
        setWord(first)
        updateNowPlaying()
    }

    fileprivate func willSpeak(_ utterance: AVSpeechUtterance, at location: Int) {
        guard let q = entry(utterance), q.generation == generation else { return }
        setWord(q.said.word(at: location))
    }

    fileprivate func didFinish(_ utterance: AVSpeechUtterance) {
        guard let q = entry(utterance) else { return }
        queued.removeValue(forKey: ObjectIdentifier(utterance))
        guard q.generation == generation else { return }
        if pace.isTooFast(after: q.said.text.count, in: Date().timeIntervalSince(startedAt), wordsPerMinute: settings.wordsPerMinute) {
            pause()
            setWord(paceFrom)
            onSilence?()
            return
        }
        fill(from: nil)
    }

    fileprivate func didCancel(_ utterance: AVSpeechUtterance) {
        guard entry(utterance) != nil else { return }
        queued.removeValue(forKey: ObjectIdentifier(utterance))
    }

    // MARK: Audio session

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
    }

    private func deactivateSoon(after seconds: Double = 1.2) {
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            onMain {
                guard let self, !self.isPlaying, self.generation == gen, !self.resumeAfterInterruption else { return }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            onMain { self?.interrupted(type, options) }
        })
        // The calming steps come first: the voice pauses when they open.
        observers.append(center.addObserver(forName: AppNavigator.calmingStepsOpened, object: nil, queue: .main) { [weak self] _ in
            onMain { self?.pause() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            // Headphones out: stop talking out loud in the room.
            onMain { if reason == .oldDeviceUnavailable { self?.pause() } }
        })
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, _ options: AVAudioSession.InterruptionOptions) {
        if type == .began {
            // A call, Siri. The system has silenced the session by itself; it
            // must not be switched off here as well, or iOS never says when
            // the interruption is over.
            let was = isPlaying
            halt()
            updateNowPlaying()
            resumeAfterInterruption = was
        } else if type == .ended {
            let resume = resumeAfterInterruption && options.contains(.shouldResume)
            resumeAfterInterruption = false
            if resume { play() } else { deactivateSoon() }
        }
    }

    // MARK: Lock screen and remote controls

    private func prepareCommands() {
        defer { setCommandsEnabled(true) }
        guard !commandsReady else { return }
        commandsReady = true
        let c = MPRemoteCommandCenter.shared()
        /// Commands can come on any thread.
        func on(_ command: MPRemoteCommand, _ act: @escaping @MainActor @Sendable (ReadAloudPlayer) -> Void) {
            commandTargets.append(command.addTarget { [weak self] _ in
                DispatchQueue.main.async { onMain { if let self { act(self) } } }
                return .success
            })
        }
        on(c.playCommand) { $0.play() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        on(c.nextTrackCommand) { $0.onStep?(true) }
        on(c.previousTrackCommand) { $0.onStep?(false) }
        commandTargets.append(c.changePlaybackPositionCommand.addTarget { [weak self] event in
            let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
            DispatchQueue.main.async {
                onMain {
                    guard let self else { return }
                    self.seek(to: SpokenText.words(minutes: seconds / 60, wordsPerMinute: self.settings.wordsPerMinute))
                    self.onWord?(self.word)
                }
            }
            return .success
        })
    }

    private func setCommandsEnabled(_ on: Bool) {
        let c = MPRemoteCommandCenter.shared()
        for command in [c.playCommand, c.pauseCommand, c.togglePlayPauseCommand, c.nextTrackCommand, c.previousTrackCommand, c.changePlaybackPositionCommand] {
            command.isEnabled = on
        }
    }

    private func updateNowPlaying() {
        guard let script else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let wpm = max(60, settings.wordsPerMinute)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: script.title,
            MPMediaItemPropertyArtist: script.subtitle,
            MPMediaItemPropertyPlaybackDuration: Double(script.text.count) * 60 / wpm,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(word) * 60 / wpm,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

/// Outside the main actor: iOS asks for the picture on a thread of its own.
private func lockScreenPicture(_ cover: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: cover.size) { _ in cover } }

/// How the voice sounds.
struct VoiceSettings: Equatable {
    var wordsPerMinute: Double = 180
    var pitch: Double = 1
    /// The voice chosen in Settings, for its own language.
    var voiceIdentifier: String?
    /// The voices chosen in the reader, by language.
    var voices: [String: String] = [:]
    /// Screenshots and UI checks read silently.
    var muted = false
}

/// Which voice reads a document: one that speaks its language, whatever
/// language the phone is set to.
enum VoiceChoice {
    /// - Parameter language: the document's ("en", "it-IT"); nil when it can't be told.
    static func voice(for language: String?, settings: VoiceSettings) -> AVSpeechSynthesisVoice? {
        let chosen = settings.voiceIdentifier.flatMap(AVSpeechSynthesisVoice.init(identifier:))
        guard let language, !language.isEmpty else {
            return chosen ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        }
        let base = VoiceDirectory.base(language)
        if let own = settings.voices[base].flatMap(AVSpeechSynthesisVoice.init(identifier:)) { return own }
        if let chosen, VoiceDirectory.base(chosen.language) == base { return chosen }
        return best(language) ?? chosen
    }

    /// The system's own pick for the language: the document's region, else
    /// the phone's when it speaks the same language, else the best quality.
    private static func best(_ language: String) -> AVSpeechSynthesisVoice? {
        let base = VoiceDirectory.base(language)
        let device = AVSpeechSynthesisVoice.currentLanguageCode()
        for code in [language.contains("-") ? language : "", VoiceDirectory.base(device) == base ? device : "", base == "en" ? "en-US" : ""] where !code.isEmpty {
            if let v = AVSpeechSynthesisVoice(language: code) { return v }
        }
        return AVSpeechSynthesisVoice.speechVoices().filter { VoiceDirectory.base($0.language) == base }
            .max { ($0.quality.rawValue, $1.language) < ($1.quality.rawValue, $0.language) }
    }
}

/// AVSpeechSynthesizer's delegate: hops every callback onto the main actor,
/// in order (the main queue is serial), carrying the utterance itself.
private final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    weak var player: ReadAloudPlayer?

    /// The utterance across the hop (only ever touched on the main thread).
    private struct Ref: @unchecked Sendable {
        let utterance: AVSpeechUtterance
    }

    private func hop(_ utterance: AVSpeechUtterance, _ act: @escaping @MainActor @Sendable (ReadAloudPlayer, AVSpeechUtterance) -> Void) {
        let ref = Ref(utterance: utterance)
        DispatchQueue.main.async { [weak player = self.player] in onMain { if let player { act(player, ref.utterance) } } }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) { hop(utterance) { $0.didStart($1) } }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        let location = characterRange.location
        hop(utterance) { $0.willSpeak($1, at: location) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { hop(utterance) { $0.didFinish($1) } }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { hop(utterance) { $0.didCancel($1) } }
}

/// Runs `body` on the main actor from code that is on the main thread already
/// (traps if that's ever not true).
func onMain(_ body: @MainActor () -> Void) {
    MainActor.assumeIsolated(body)
}
