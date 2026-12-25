import Foundation
import NPCore
import NPTokens
import Observation
#if canImport(UIKit)
import UIKit
#endif
#if os(iOS) && canImport(WidgetKit)
import WidgetKit
#endif

/// Today, in the app: check-ins, anchors, the minimum day, Pal's brain dump
/// and "Sit with me", saved to day.json in the shared container so the widgets
/// read the same day. Pal's chat lives apart from it, in pal-chat.json.
///
/// Every change saves at once. A widget's check-in (written straight into
/// day.json) is taken in when the app comes back to the front, and is never
/// overwritten by a save in between: saves are coordinated with the widget's
/// writes (DayFile.update), and check-ins are joined, never replaced.
///
/// Anchors ring through repeating local notifications (AnchorReminders.swift),
/// and "Sit with me" sets one for the end of the block. Permission is asked
/// when the first of them is wanted, never at launch.
@MainActor
@Observable
public final class DayStore {
    public nonisolated static let fileName = "day.json"
    public nonisolated static let chatFileName = "pal-chat.json"
    /// Chat lines kept on the device (the sheet shows the last 10).
    public nonisolated static let chatKeep = 30

    public private(set) var day: DayData
    /// A thought half written, and a message to Pal. They outlive the sheet
    /// they were written in.
    public var dumpDraft = ""
    public var chatDraft = ""
    /// Pal's chat on this device, oldest first.
    public private(set) var chat: [PalChatLine]
    /// The last thing the "Sit with me" clock did (views can react to it).
    public private(set) var sitEvent: SitEventStamp? = nil
    /// Whether the running block's end will be announced while the app is
    /// closed (`.off`: notifications are off, and the sit screen says so).
    public private(set) var sitReminder: SitReminderState = .unknown
    /// Whether anchors may ring on this device.
    public private(set) var anchorPermission: ReminderPermission = .unknown
    /// Pal as the person built it: the name and talk style of what the store
    /// says out loud ("Still with it?"). Home and Pal keep it current.
    @ObservationIgnored public var pal = Appearance.Pal()

    /// Goes up with every change made on this device (never with a sync
    /// answer): day sync notices what changed while a request was out.
    @ObservationIgnored private(set) var revision = 0
    /// Day sync listens here.
    @ObservationIgnored var onLocalChange: (() -> Void)?

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let chatURL: URL?
    /// False while day.json exists but can't be read (the device hasn't been
    /// unlocked since it started, and iOS warmed the app up): nothing is
    /// saved until it could be, or an empty day would replace the real one.
    @ObservationIgnored private var loaded = true
    /// Every check-in this copy has read from or written to disk: any other
    /// one on disk came from a widget and joins. It only grows; one this copy
    /// refined away must never come back from an old file.
    @ObservationIgnored private var knownCheckins: Set<Stamp> = []
    /// Whose chat this is (`DaySync.key`), nil until someone signed in.
    @ObservationIgnored private var chatOwner: String?
    /// Changes when the chat is cleared: a reply that was on its way then
    /// belongs to a chat that is gone.
    @ObservationIgnored private var chatRound = 0
    @ObservationIgnored private let reminders: (any SitReminderScheduling)?
    @ObservationIgnored private let anchorReminders: (any AnchorReminderScheduling)?
    /// The sit's reminder being set or checked, and the anchors' (tests wait for them).
    @ObservationIgnored private(set) var reminderTask: Task<Void, Never>? = nil
    @ObservationIgnored private(set) var anchorTask: Task<Void, Never>? = nil
    /// The block whose reminder is being set up right now.
    @ObservationIgnored private var schedulingSitID: String? = nil
    @ObservationIgnored private var sitClock: Task<Void, Never>? = nil
    @ObservationIgnored private var widgetReload: Task<Void, Never>? = nil
    @ObservationIgnored nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    /// `persist: false` for previews and the -NPMock screenshots: a sample
    /// day, nothing read or written, no notifications.
    public convenience init(persist: Bool = true) {
        self.init(day: persist ? nil : .sample, fileURL: persist ? DayFile.url : nil,
                  chatURL: persist ? DayStore.defaultChatURL() : nil, reminders: persist ? DayStore.systemReminders() : nil,
                  anchorReminders: persist ? DayStore.systemAnchorReminders() : nil)
    }

    init(day: DayData?, fileURL: URL?, chatURL: URL?, reminders: (any SitReminderScheduling)? = nil,
         anchorReminders: (any AnchorReminderScheduling)? = nil, now: Date = Date()) {
        self.fileURL = fileURL
        self.chatURL = chatURL
        self.reminders = reminders
        self.anchorReminders = anchorReminders
        self.day = day ?? .starter
        (chatOwner, chat) = chatURL.map(Self.loadChat) ?? (nil, [])
        if day == nil { load() }
        knownCheckins = Set(self.day.checkins.map(\.stamp))
        if fileURL == nil { applyLaunchDemo(now: now) }
        startSitClockIfNeeded()
        observeApp()
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    /// False for previews and mock screenshots.
    public var isPersistent: Bool { fileURL != nil }

    /// Where the slider rests (nil before the first check-in).
    public var sliderLevel: Double? { day.sliderLevel }

    // MARK: Check-ins

    /// A check-in from the slider (with its level) or a button (no level).
    public func checkIn(_ state: NervousState, level: Double? = nil, at: Date = Date()) {
        mutate { $0.recordCheckIn(state, level: level, at: at) }
    }

    // MARK: The minimum day

    public func toggleTask(_ id: String) { mutate { $0.toggleTask(id) } }

    public func setTask(_ id: String, done: Bool) { mutate { $0.setTask(id, done: done) } }

    /// False when the title is empty or the day already holds five things.
    @discardableResult
    public func addTask(_ title: String) -> Bool { mutate { $0.addTask(title) != nil } }

    /// The task as it was, for Undo.
    @discardableResult
    public func removeTask(_ id: String) -> DayTask? { mutate { $0.removeTask(id) } }

    public func restoreTask(_ task: DayTask) { mutate { $0.restoreTask(task) } }

    public func renameTask(_ id: String, to title: String) { mutate { $0.renameTask(id, to: title) } }

    // MARK: Anchors

    /// Adds an anchor (`id` nil) or changes one. `rings`: whether this device
    /// reminds of it; the first one that should asks for permission.
    @discardableResult
    public func saveAnchor(_ draft: AnchorDraft, id: String? = nil, rings: Bool = true) -> DayAnchor? {
        let saved: DayAnchor? = mutate {
            guard let a = $0.saveAnchor(draft, id: id) else { return nil }
            $0.setRings(a.id, rings)
            return a
        }
        if saved != nil, rings { askForReminders() }
        return saved
    }

    @discardableResult
    public func removeAnchor(_ id: String) -> DayAnchor? { mutate { $0.removeAnchor(id) } }

    public func restoreAnchor(_ anchor: DayAnchor) { mutate { $0.restoreAnchor(anchor) } }

    public func setAnchor(_ id: String, status: DayAnchor.Status) { mutate { $0.setAnchor(id, status: status) } }

    /// The next anchor still to come today, if any.
    public func nextAnchor(after now: Date = Date()) -> DayAnchor? { day.nextAnchor(now: now) }

    // MARK: Reminders for anchors

    /// Asks for permission if it was never asked, then sets the reminders.
    public func askForReminders() { updateAnchorReminders(asking: true) }

    /// The app came to the front, or a screen about anchors opened: may they
    /// ring (Settings can have changed), and is every reminder in place?
    public func refreshAnchorReminders() { updateAnchorReminders(asking: false) }

    private func updateAnchorReminders(asking: Bool = false) {
        guard let anchorReminders, loaded else { return }
        let before = anchorTask
        anchorTask = Task { [weak self] in
            await before?.value // one at a time, in order
            let permission = asking ? await anchorReminders.ask() : await anchorReminders.permission()
            guard let self else { return }
            self.anchorPermission = permission
            let now = Date()
            await anchorReminders.set(permission == .allowed ? AnchorNotice.all(for: self.day, now: now) : [],
                                      settled: self.day.anchors.filter { self.day.status(of: $0, now: now) != .upcoming }.map(\.id))
        }
    }

    // MARK: Brain dump

    @discardableResult
    public func addDump(_ text: String) -> DumpItem? { mutate { $0.addDump(text) } }

    @discardableResult
    public func removeDump(_ id: String) -> DumpItem? { mutate { $0.removeDump(id) } }

    public func restoreDump(_ item: DumpItem) { mutate { $0.restoreDump(item) } }

    public func moveDumpToTasks(_ id: String) -> DayData.DumpMove { mutate { $0.moveDumpToTasks(id) } }

    // MARK: Sit with me

    /// Starts a block (replacing any other) and sets the notification for
    /// its end — asking for permission the first time. The clock never waits
    /// for that answer.
    @discardableResult
    public func startSit(minutes: Int, label: String = "", taskID: String? = nil, anchorID: String? = nil) -> SitSession {
        var d = day
        let s = d.startSit(minutes: minutes, label: label, taskID: taskID, anchorID: anchorID)
        day = d
        save()
        sitClock?.cancel() // a clock left from an earlier block may be napping for 30 s
        sitClock = nil
        startSitClockIfNeeded()
        scheduleSitReminder(for: s)
        return s
    }

    public func answerSitCheckIn(_ answer: SitSession.CheckIn) { mutate { $0.answerSitCheckIn(answer) } }

    /// "I’m done" or "Stop": the block ends now; Pal offers to note it.
    public func endSit() {
        mutate { $0.endSit(.done) }
        cancelSitReminder()
    }

    /// Over without a note ("Not now").
    public func clearSit() {
        mutate { $0.clearSit() }
        cancelSitReminder()
    }

    public func saveSitNote(_ note: String) {
        mutate { $0.saveSitNote(note) }
        cancelSitReminder()
    }

    /// The sit screen appeared, or the app came back: is the running block's
    /// end still going to be announced? Never asks for permission.
    public func refreshSitReminder() {
        guard let reminders, let s = day.sit, s.isRunning,
              schedulingSitID != s.id // just started: still being set up (maybe asking)
        else { return }
        let notice = PalLogic.sitEndNotice(minutes: s.minutes, pal: pal)
        reminderTask = Task { [weak self] in
            let state = await reminders.refresh(s, title: notice.title, body: notice.body)
            guard let self, self.day.sit?.id == s.id, self.day.sit?.isRunning == true else { return }
            self.sitReminder = state
        }
    }

    private func scheduleSitReminder(for s: SitSession) {
        sitReminder = .unknown
        guard let reminders else { return }
        reminders.cancel() // the block this one replaces
        let notice = PalLogic.sitEndNotice(minutes: s.minutes, pal: pal)
        schedulingSitID = s.id
        reminderTask = Task { [weak self] in
            let state = await reminders.schedule(s, title: notice.title, body: notice.body) { [weak self] in
                self?.day.sit?.id == s.id && self?.day.sit?.isRunning == true
            }
            guard let self else { return }
            if self.schedulingSitID == s.id { self.schedulingSitID = nil }
            guard self.day.sit?.id == s.id else { return }
            self.sitReminder = state
        }
    }

    private func cancelSitReminder() {
        reminders?.cancel()
        sitReminder = .unknown
    }

    // MARK: Pal's chat

    /// Where a reply will belong: taken before the message goes out.
    public struct ChatPlace: Sendable { fileprivate let round: Int }

    public var chatPlace: ChatPlace { ChatPlace(round: chatRound) }

    /// Adds a line. A reply passes the place it was asked from: when the chat
    /// was cleared meanwhile (also by signing out), it is dropped and this is false.
    @discardableResult
    public func appendChat(_ line: PalChatLine, at place: ChatPlace? = nil) -> Bool {
        guard !line.text.isEmpty, place.map({ $0.round == chatRound }) ?? true else { return false }
        chat.append(line)
        if chat.count > Self.chatKeep { chat.removeFirst(chat.count - Self.chatKeep) }
        saveChat()
        return true
    }

    /// The chat goes, here and on disk: "Clear chat", and signing out.
    public func clearChat() {
        chat = []
        chatDraft = ""
        chatOwner = nil
        chatRound += 1
        if let chatURL { try? FileManager.default.removeItem(at: chatURL) }
    }

    /// The app is about to open for this account (`AppSession.onAccount`):
    /// what another person said to Pal on this device goes before anything shows.
    public func opens(for userID: String) { if !userID.isEmpty { chatBelongs(to: DaySync.key(userID)) } }

    /// `account` is signed in now. Another person's chat goes first.
    func chatBelongs(to account: String) {
        guard chatOwner != account else { return }
        if chatOwner != nil { clearChat() }
        chatOwner = account
        if !chat.isEmpty { saveChat() }
    }

    /// The account was deleted, and the day with it: this device starts like a
    /// new one. Nothing stays, also not a damaged file that was put aside.
    public func startOver() {
        clearChat()
        cancelSitReminder()
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
            try? FileManager.default.removeItem(at: DayFile.asideURL(fileURL))
        }
        (day, dumpDraft, knownCheckins, loaded) = (.starter, "", [], true)
        save()
        updateAnchorReminders()
    }

    // MARK: - Day sync

    /// Whose day this is. One that never synced joins `account`. Another
    /// account's is put away as it is before anything is sent, and comes back
    /// when they sign in again (§8).
    func own(_ account: String) {
        guard loaded, day.sync.owner != account else { return }
        var d = day
        var away: URL?
        if let last = d.sync.owner {
            save() // what a widget wrote is still the last one's
            if let url = fileURL { DayFile.save(day, to: DayFile.awayURL(url, last)) }
            away = fileURL.map { DayFile.awayURL($0, account) }
            d = away.flatMap { DayFile.load(from: $0) } ?? .starter
            knownCheckins.formUnion(day.checkins.map(\.stamp))
            cancelSitReminder()
            dumpDraft = ""
        }
        d.sync.owner = account
        take(d)
        startSitClockIfNeeded()
        if let away { try? FileManager.default.removeItem(at: away) }
    }

    /// Sync was switched on again: the next one counts as a first (§8).
    func forgetGeneration() {
        var d = day
        d.sync.gen = nil
        take(d)
    }

    func adopt(_ answer: [String: JSONValue], now: Date = Date()) {
        var d = day
        d.adopt(answer, now: now)
        // What the server dropped or moved must not come back from the file.
        knownCheckins.formUnion(day.checkins.map(\.stamp))
        take(d)
    }

    /// The day as sync left it: saved, but not a change made on this device.
    private func take(_ d: DayData) {
        guard d != day else { return }
        var same = day
        same.sync = d.sync
        let shows = same != d // more than the note of when it synced
        day = d
        save(reloadingWidgets: shows)
        if shows { updateAnchorReminders() }
    }

    // MARK: - Reading and saving

    /// The app came to the front: take in the check-ins a widget wrote
    /// meanwhile. Only check-ins come from there; everything else here is the
    /// app's own and stays.
    public func reloadFromDisk(now: Date = Date()) {
        guard let url = fileURL else { return }
        switch (loaded, DayFile.read(url)) {
        case (false, _): load()
        // Also when the file lacks a check-in this copy has: the save joins both.
        case (_, .day(let disk, _)) where disk.checkins != day.checkins: save()
        case (_, .damaged): save()
        default: break
        }
        startSitClockIfNeeded()
        tickSit(now: now)
        refreshSitReminder()
        refreshAnchorReminders()
    }

    private func load() {
        guard let url = fileURL else { return }
        switch DayFile.read(url) {
        case .day(let d, let old):
            (day, loaded) = (d, true)
            // Written at once, so that the new ids and stamps are the ones that stay.
            if old { DayFile.save(d, to: url) }
        case .damaged:
            DayFile.putAside(url)
            loaded = true
        case .nothing:
            loaded = true
        case .closed:
            loaded = false
        }
        knownCheckins.formUnion(day.checkins.map(\.stamp))
    }

    @discardableResult
    private func mutate<T>(_ change: (inout DayData) -> T) -> T {
        if !loaded { load() }
        var d = day
        let result = change(&d)
        if d != day {
            day = d
            changedHere()
            save()
            updateAnchorReminders()
        }
        return result
    }

    private func changedHere() {
        revision += 1
        onLocalChange?()
    }

    private func save(reloadingWidgets: Bool = true) {
        guard let url = fileURL, loaded else { return }
        // A widget may have written check-ins since we last touched the file:
        // join them (same rule) under the coordinator, instead of writing over them.
        let known = knownCheckins
        let mine = day
        var joined = 0
        guard let written = DayFile.update(at: url, { disk in
            var d = mine
            if let disk { joined = d.mergeCheckins(from: disk, known: known) }
            return d
        }) else { return }
        knownCheckins.formUnion(written.checkins.map(\.stamp))
        if joined > 0 {
            day = written
            changedHere()
        }
        if reloadingWidgets || joined > 0 { reloadWidgets() }
    }

    fileprivate struct ChatSave<Line> {
        var owner: String?
        var lines: [Line]
    }

    private func saveChat() {
        guard var url = chatURL,
              let data = try? JSONEncoder.neuropal.encode(ChatSave(owner: chatOwner, lines: chat)) else { return }
        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
        // A private talk doesn't go into the phone's backup. (Set each time: an
        // atomic write makes a new file.)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private nonisolated static func loadChat(_ url: URL) -> (String?, [PalChatLine]) {
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder.neuropal.decode(ChatSave<Lenient<PalChatLine>>.self, from: data)
        else { return (nil, []) }
        return (file.owner, Array(file.lines.compactMap(\.value).suffix(chatKeep)))
    }

    /// pal-chat.json in the app's own Application Support folder: the widgets
    /// have no use for it.
    private nonisolated static func defaultChatURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "NeuroPal", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appending(path: chatFileName)
    }

    /// The system's notifications (the app); none on macOS (the tests).
    private static func systemReminders() -> (any SitReminderScheduling)? {
        #if os(iOS)
        return SystemSitReminders()
        #else
        return nil
        #endif
    }

    private static func systemAnchorReminders() -> (any AnchorReminderScheduling)? {
        #if os(iOS)
        return SystemAnchorReminders()
        #else
        return nil
        #endif
    }

    private func reloadWidgets() {
        #if os(iOS) && canImport(WidgetKit)
        widgetReload?.cancel()
        widgetReload = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }

    // MARK: - The "Sit with me" clock

    private func startSitClockIfNeeded() {
        guard day.sit != nil else {
            sitClock?.cancel()
            sitClock = nil
            return
        }
        guard sitClock == nil else { return }
        sitClock = Task { [weak self] in
            while !Task.isCancelled {
                let running = self?.day.sit?.isRunning ?? false
                try? await Task.sleep(for: .seconds(running ? 1 : 30))
                guard let self, !Task.isCancelled else { return }
                self.tickSit(now: Date())
                if self.day.sit == nil {
                    self.sitClock = nil
                    return
                }
            }
        }
    }

    private func tickSit(now: Date) {
        var d = day
        guard let event = d.tickSit(now: now) else { return }
        day = d
        save()
        sitEvent = SitEventStamp(event: event, at: now)
        switch event {
        case .ended: sitReminder = .unknown // the notification (if any) says it by itself
        case .forgotten: cancelSitReminder() // nothing left to note: clear it from Notification Center too
        case .checkInAsked: break
        }
        say(event)
    }

    /// VoiceOver hears the check-in and the end, wherever the user is.
    private func say(_ event: SitEvent) {
        let line: String
        switch event {
        case .checkInAsked: line = "\(pal.name): \(Tokens.palSay(pal, "sitCheck"))"
        case .ended: line = "\(pal.name): \(Tokens.palSay(pal, "sitEnd"))"
        case .forgotten: return
        }
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: line)
        #else
        _ = line
        #endif
    }

    // MARK: - App lifecycle

    private func observeApp() {
        #if canImport(UIKit)
        guard fileURL != nil else { return }
        let center = NotificationCenter.default
        for name in [UIApplication.willEnterForegroundNotification, UIApplication.protectedDataDidBecomeAvailableNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadFromDisk() }
            })
        }
        // Midnight, or another time zone: what was ticked early may ring again.
        observers.append(center.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil,
                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAnchorReminders() }
        })
        #endif
    }

    // MARK: - Screenshots

    /// Mock launches only (-NPMock 1, nothing persisted): optional launch
    /// arguments that put the day in a state worth a screenshot.
    ///   -NPCheckIn green|yellow|red   a check-in now (and two earlier today)
    ///   -NPSitMinutes 25              a "Sit with me" block running for 6 min
    ///   -NPSitReminder off|scheduled  with it: notifications off (the sit says so) or set
    ///   -NPPalChat 1 | crisis         a short chat with Pal (or one the safety net answered)
    ///   -NPPalDump 1                  a few brain-dump lines
    private func applyLaunchDemo(now: Date) {
        if let raw = DebugLaunch.string("NPCheckIn"), let state = NervousState(rawValue: raw) {
            var d = day
            let cal = Calendar.current
            let morning = cal.date(bySettingHour: 8, minute: 5, second: 0, of: now) ?? now
            let noon = cal.date(bySettingHour: 12, minute: 40, second: 0, of: now) ?? now
            if morning < now { d.recordCheckIn(.green, level: 0.12, at: morning, now: now) }
            if noon < now { d.recordCheckIn(.yellow, level: 0.46, at: noon, now: now) }
            d.recordCheckIn(state, level: state.middleLevel + 0.03, at: now, now: now)
            day = d
        }
        let minutes = DebugLaunch.int("NPSitMinutes") ?? 0
        if minutes > 0 {
            var d = day
            d.startSit(minutes: minutes, label: "Intro of the thesis", taskID: nil, now: now.addingTimeInterval(-6 * 60))
            day = d
            switch DebugLaunch.string("NPSitReminder") {
            case "off": sitReminder = .off
            case "scheduled": sitReminder = .scheduled
            default: break
            }
        }
        if DebugLaunch.bool("NPPalDump") {
            var d = day
            d.addDump("Email the lab about the SPAD array time slot", now: now.addingTimeInterval(-3600))
            d.addDump("Buy coffee filters", now: now.addingTimeInterval(-1800))
            d.addDump("That idea about correlation imaging with two cameras", now: now.addingTimeInterval(-300))
            day = d
        }
        if DebugLaunch.string("NPPalChat") == "crisis" {
            chat = [
                PalChatLine(role: .user, text: "I don’t want to be here anymore", at: now.addingTimeInterval(-60)),
                PalChatLine(role: .pal, text: PalLogic.crisisReply, at: now.addingTimeInterval(-59), crisis: true, local: true),
            ]
        } else if DebugLaunch.bool("NPPalChat") {
            chat = [
                PalChatLine(role: .user, text: "Everything feels loud today and I can’t start the paper.",
                            at: now.addingTimeInterval(-120)),
                PalChatLine(role: .pal, text: "That sounds like a lot to hold at once. Want to pick just the next small "
                                + "thing together? Opening the paper counts.", at: now.addingTimeInterval(-110)),
            ]
        }
    }
}

extension DayStore.ChatSave: Encodable where Line: Encodable {}
extension DayStore.ChatSave: Decodable where Line: Decodable {}

/// One line of Pal's chat.
public struct PalChatLine: Codable, Hashable, Sendable, Identifiable {
    public enum Role: String, Codable, Sendable { case user, pal }

    public var id: String
    public var role: Role
    public var text: String
    public var at: Date
    /// Pal's careful crisis answer: shows the calming steps and help lines.
    public var crisis: Bool
    /// Written on this device (the crisis answer or an offline line), not by the server.
    public var local: Bool

    public init(id: String = UUID().uuidString, role: Role, text: String, at: Date = Date(), crisis: Bool = false,
                local: Bool = false) {
        self.id = id
        self.role = role
        self.text = String(text.prefix(4000))
        self.at = at
        self.crisis = crisis
        self.local = local
    }
}

/// A "Sit with me" event with when it happened (so two equal events differ).
public struct SitEventStamp: Equatable, Sendable {
    public let event: SitEvent
    public let at: Date
}
