import Foundation
import NPCore
import NPReading
import UIKit

// Listening: the voice reads on through the whole document, with the page
// on the screen or the phone locked in a pocket. For a book the next
// chapters' words are ready before they are needed, from the files alone
// (iOS lets no web view work while the phone is locked).
extension ReaderSession {
    /// The voice is reading this document now: then it is the one that moves the place.
    var voiceLeads: Bool { isListening && player.isPlaying && player.isReading(documentID) }

    private var voiceSettings: VoiceSettings {
        VoiceSettings(wordsPerMinute: prefs.wordsPerMinute, pitch: prefs.pitch, voiceIdentifier: prefs.voiceIdentifier, voices: store.voices,
                      muted: ReaderLaunch.readAloud)
    }

    /// Speed, pitch, voice or the reading of equations changed.
    func voiceSettingsChanged() {
        player.apply(voiceSettings)
        refreshStatus()
    }

    func equationsChanged() {
        scripts = [:]
        guard isListening, let at = voicePosition else { return }
        let playing = player.isPlaying
        startVoice(at: at, play: playing)
    }

    // MARK: Start and stop

    /// Listen starts at the first word on the page, or where the voice was if
    /// that is on this page.
    func listen() {
        guard book != nil else { return }
        if showsOriginal {
            showsOriginal = false
            say("Reading aloud works in the flowing text.")
        }
        if isListening {
            if player.isPlaying { player.pause() } else { resumeVoice() }
            return
        }
        let page = view ?? place.position..<(place.position + 1)
        startVoice(at: voicePosition.flatMap { page.contains($0) ? $0 : nil } ?? page.lowerBound)
    }

    /// Space: play or pause, starting if it has to.
    func toggleVoice() { listen() }

    /// The voice goes on where it stopped, or from this page when the person
    /// has moved on meanwhile.
    private func resumeVoice() {
        if player.isReading(documentID), let at = voicePosition, view?.contains(at) ?? true, player.script != nil {
            player.play()
        } else {
            startVoice(at: view?.lowerBound ?? place.position)
        }
    }

    func startVoice(at position: Int, play: Bool = true) {
        guard let book else { return }
        voiceStart?.cancel()
        showListening(true)
        sleepChapter = nil
        let (chapter, word) = book.isEpub ? ReadingPosition.unpack(position) : (0, position)
        // The voice of another document goes quiet first.
        if !player.isReading(documentID) { player.stop() }
        player.onWord = { [weak self] in self?.spoke($0) }
        player.onFinish = { [weak self] in self?.chapterEnded() }
        player.onStep = { [weak self] in self?.stepVoice(by: $0 ? 1 : -1, paragraph: true) }
        player.onState = { [weak self] in self?.voiceStateChanged() }
        player.onSilence = { [weak self] in self?.say("There was no sound, so the voice stopped. Play starts it again.") }
        player.apply(voiceSettings)
        voiceStart = Task { await self.read(chapter: chapter, word: word, play: play) }
    }

    func stopListening() {
        voiceStart?.cancel()
        readAhead?.cancel()
        setSleep(nil)
        if player.isReading(documentID) { player.stop() }
        guard isListening else { return }
        showListening(false)
        page.send(.hush)
        savePlaceHere()
        placeSaver.soon()
    }

    // MARK: Chapter after chapter

    /// Reads from here on. A chapter that has nothing to say (a drawn cover,
    /// a blank page) is passed over; one that can't be had is asked for again
    /// for half a minute, then the voice stops where it is.
    private func read(chapter first: Int, word: Int, play: Bool) async {
        guard let book else { return }
        var chapter = first
        var from = word
        let patience = Date().addingTimeInterval(28)
        // Nothing sounds while the next chapter is awaited: without this iOS
        // would put the app to sleep with the phone locked.
        let awake = UIApplication.shared.beginBackgroundTask()
        defer {
            showWaiting(false)
            if awake != .invalid { UIApplication.shared.endBackgroundTask(awake) }
        }
        while !Task.isCancelled {
            guard let text = await script(chapter) else {
                if Task.isCancelled { return }
                if Date() > patience {
                    say("The next part of the book can’t be reached right now.")
                    return
                }
                showWaiting(true)
                try? await Task.sleep(for: .seconds(3))
                continue
            }
            guard !Task.isCancelled else { return }
            guard let start = text.firstSpoken(from: from) else {
                if book.isEpub, chapter + 1 < book.chapterCount {
                    chapter += 1
                    from = 0
                    continue
                }
                voiceFinished()
                return
            }
            voiceChapter = chapter
            let position = book.isEpub ? ReadingPosition.pack(chapter: chapter, word: start) : start
            player.load(spoken(text, chapter, position), documentID: documentID, at: start)
            player.cover = cover
            showVoiceElsewhere(false)
            voicePosition = position
            if play { player.play() }
            spoke(start)
            if book.isEpub { getReady(after: chapter) }
            return
        }
    }

    private func spoken(_ text: SpokenText, _ chapter: Int, _ position: Int) -> ReadAloudPlayer.Script {
        .init(id: "\(documentID)#\(chapter)", text: text, title: title, subtitle: book?.chapterTitle(at: position) ?? document?.byline ?? "NeuroPal", language: book?.language)
    }

    /// What the voice says in a chapter; a text document is one piece.
    private func script(_ chapter: Int) async -> SpokenText? {
        if let s = scripts[chapter] { return s }
        guard let loaded else { return nil }
        let how = store.equations
        let known = chapterWords[chapter].flatMap { $0.words.isEmpty ? nil : $0 }
        let content = self.content
        let s = await Task.detached(priority: .userInitiated) { () -> SpokenText? in
            if let text = loaded.book.text { return SpokenText(text, equations: how) }
            if let known { return SpokenText(known, equations: how) }
            return (try? await content.words(chapter, loaded)).map { SpokenText($0, equations: how) }
        }.value
        guard self.loaded?.version == loaded.version, store.equations == how else { return nil }
        if let s { scripts[chapter] = s }
        return s
    }

    /// The next chapters, until there are 25 minutes to listen to.
    private func getReady(after chapter: Int) {
        readAhead?.cancel()
        scripts = scripts.filter { $0.key >= chapter && $0.key <= chapter + 12 }
        readAhead = Task { [weak self] in
            var words = 0
            var next = chapter + 1
            while let self, !Task.isCancelled, let book = self.book, next < book.chapterCount, next <= chapter + 12,
                  words < SpokenText.words(minutes: 25, wordsPerMinute: self.prefs.wordsPerMinute) {
                if let s = await self.script(next) {
                    words += s.count
                    next += 1
                } else {
                    try? await Task.sleep(for: .seconds(10))
                }
            }
        }
    }

    private func chapterEnded() {
        guard let book else { return }
        if book.isEpub, voiceChapter + 1 < book.chapterCount {
            let next = voiceChapter + 1
            guard sleep != .chapter else {
                // The next evening starts with the next chapter.
                setSleep(nil)
                voicePosition = ReadingPosition.pack(chapter: next, word: 0)
                voiceMoved(to: ReadingPosition.pack(chapter: next, word: 0))
                player.pause()
                return
            }
            if let ready = scripts[next], let start = ready.firstSpoken(from: 0) {
                // In the same breath: the audio session never rests, so iOS
                // keeps the app running with the phone locked.
                voiceChapter = next
                let position = ReadingPosition.pack(chapter: next, word: start)
                player.load(spoken(ready, next, position), documentID: documentID, at: start)
                player.play()
                spoke(start)
                getReady(after: next)
            } else {
                voiceStart?.cancel()
                voiceStart = Task { await self.read(chapter: next, word: 0, play: true) }
            }
            return
        }
        voiceFinished()
    }

    private func voiceFinished() {
        setSleep(nil)
        stopListening()
        voiceReachedTheEnd()
    }

    // MARK: Every word

    private func spoke(_ word: Int) {
        guard let book else { return }
        let position = book.isEpub ? ReadingPosition.pack(chapter: voiceChapter, word: word) : word
        voicePosition = position
        if sleep == .chapter, !book.isEpub {
            let chapter = book.timeline.chapter(of: position)
            if let start = sleepChapter, chapter != start {
                setSleep(nil)
                player.pause()
            } else {
                sleepChapter = chapter
            }
        }
        if voiceIsElsewhere, view?.contains(position) == true { showVoiceElsewhere(false) }
        voiceMoved(to: position)
        tellPageTheVoice()
    }

    /// Marks the spoken word on the page. Not while nobody can see it: a
    /// sleeping page would get every word of an hour at once later.
    func tellPageTheVoice() {
        guard isListening, isActive, !showsOriginal, let book, let position = voicePosition, let text = scripts[book.isEpub ? voiceChapter : 0] else { return }
        let at = book.screen(position)
        let shift = at.word - (book.isEpub ? ReadingPosition.unpack(position).word : position)
        let sentence = text.flow.sentence(at: position % (book.isEpub ? ReadingPosition.stride : Int.max))
        page.send(.speak(chapter: at.chapter, word: at.word, sentence: max(0, sentence.lowerBound + shift)...max(0, sentence.upperBound + shift),
                         playing: player.isPlaying, follow: settings.follow && !voiceIsElsewhere))
    }

    private func voiceStateChanged() {
        tellPageTheVoice()
        if !player.isPlaying {
            savePlaceHere()
            placeSaver.soon()
        }
        voicePlayingChanged()
    }

    /// The person went to another page, or came back to the voice.
    func noticeVoice(byPerson: Bool) {
        guard voiceLeads, let at = voicePosition, let view else {
            showVoiceElsewhere(false)
            return
        }
        if view.contains(at) { showVoiceElsewhere(false) } else if byPerson { showVoiceElsewhere(true) }
    }

    func backToTheVoice() {
        guard let at = voicePosition else { return }
        showVoiceElsewhere(false)
        showQuietly(at)
        tellPageTheVoice()
    }

    // MARK: Steps and sleep

    /// A sentence or a paragraph back or forward.
    func stepVoice(by: Int, paragraph: Bool) {
        guard isListening, let book, let position = voicePosition, let text = scripts[book.isEpub ? voiceChapter : 0] else { return }
        let word = book.isEpub ? ReadingPosition.unpack(position).word : position
        let flow = text.flow
        var to = by < 0 ? (paragraph ? flow.paragraphBefore(word) : flow.sentenceBefore(word)) : (paragraph ? flow.paragraphAfter(word) : flow.sentenceAfter(word))
        if by > 0, to >= text.count - 1, word >= flow.sentence(at: text.count - 1).lowerBound, book.isEpub, voiceChapter + 1 < book.chapterCount {
            startVoice(at: ReadingPosition.pack(chapter: voiceChapter + 1, word: 0), play: player.isPlaying)
            return
        }
        if by < 0, word == 0, book.isEpub, voiceChapter > 0 {
            startVoice(at: ReadingPosition.pack(chapter: voiceChapter - 1, word: 0), play: player.isPlaying)
            return
        }
        to = text.firstSpoken(from: to) ?? to
        player.seek(to: to)
        spoke(to)
        if !player.isPlaying { showQuietly(book.isEpub ? ReadingPosition.pack(chapter: voiceChapter, word: to) : to) }
    }

    func setSleep(_ timer: SleepTimer?) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepChapter = nil
        showSleep(timer)
        guard case .minutes(_, let until) = timer else { return }
        sleepTask = Task { [weak self] in
            try? await Task.sleep(until: .now + .seconds(max(0, until.timeIntervalSinceNow)), clock: .continuous)
            guard let self, !Task.isCancelled else { return }
            self.player.pause()
            self.showSleep(nil)
        }
    }
}
