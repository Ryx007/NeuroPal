import Foundation
import NPCore
import NPTokens
import Observation

/// Day sync, this device's side of docs/DAY-SYNC.md §8: the day follows the
/// person across their devices. The server is the only merger; this device
/// sends everything it has (DayWire.swift) and takes the merged answer.
///
/// When: only while signed in and with "Keep my day in sync" on: at start, on
/// coming to the front, 2.5 s after the last change, when the connection or
/// the session comes back, every 5 minutes in front, and now and then in the
/// background (iOS decides when).
///
/// Trouble never interrupts anyone; it only shows in the line under the switch
/// in Settings. No answer or a 5xx, 408, 429: again after 5 s, 30 s, then
/// every 5 minutes. 401: the session ended, so sync waits for a new one, and
/// signs nobody out itself. 404 (a server without day sync) and any other 4xx
/// (it refused the day; the same again can't help): not until the next start.
///
/// Whose day it is: the day remembers the account it last synced as, by the
/// account's id and never by the address. One that never synced joins the
/// first account; another account's is put away before anything is sent.
@MainActor
@Observable
public final class DaySync {
    public enum Phase: Equatable, Sendable {
        /// The switch in Settings is off.
        case off
        case signedOut
        /// The server ended the session; sync waits for a new one.
        case ended
        /// Signed in, nothing synced yet.
        case waiting
        case syncing
        case synced(Date)
        /// No answer from the server.
        case offline
        /// An answer worth another try (5xx, 408, 429, one that can't be read).
        case failed
        /// This server has no day sync.
        case unsupported
        /// The server refused the day.
        case stopped
    }

    /// The UserDefaults key of the switch.
    public nonisolated static let switchKey = "np.day.sync"
    static let debounce: TimeInterval = 2.5
    static let every: TimeInterval = 300
    static let ladder: [TimeInterval] = [5, 30, 300]

    /// "Keep my day in sync", on unless switched off. On again counts as a
    /// first sync: the generation is forgotten, so a day that was erased
    /// elsewhere meanwhile is added back instead of lost.
    public var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults?.set(enabled, forKey: Self.switchKey)
            if enabled {
                store.forgetGeneration()
                (failures, problem) = (0, nil)
                kick()
            } else {
                cancelTimers()
            }
        }
    }

    private(set) var running = false
    private var problem: Phase?
    /// Servers without day sync, accounts whose day was refused: until the next start.
    private var unsupported: Set<String> = []
    private var stopped: Set<String> = []
    /// The session a 401 answered.
    private var ended: (host: URL, token: String?)?

    @ObservationIgnored private let store: DayStore
    @ObservationIgnored private let session: AppSession
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let timer: DayTimer.Make
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var started = false
    @ObservationIgnored private var inFront = true
    @ObservationIgnored private var again = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var lastAccount: String?
    @ObservationIgnored private var changeTimer: (any DayTimer)?
    @ObservationIgnored private var nextTimer: (any DayTimer)?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// `defaults: nil` keeps the switch in memory (previews, screenshots).
    public convenience init(store: DayStore, session: AppSession, defaults: UserDefaults? = .standard) {
        self.init(store: store, session: session, defaults: defaults, timer: TaskTimer.make, now: { Date() })
    }

    init(store: DayStore, session: AppSession, defaults: UserDefaults?, timer: @escaping DayTimer.Make,
         now: @escaping @MainActor () -> Date) {
        self.store = store
        self.session = session
        self.defaults = defaults
        self.timer = timer
        self.now = now
        enabled = defaults?.object(forKey: Self.switchKey) as? Bool ?? true
    }

    /// An account as the day remembers it: made from its id alone, and not
    /// readable. (Not cryptographic: it only has to tell accounts apart.)
    nonisolated static func key(_ userID: String) -> String {
        func fnv(_ seed: UInt32) -> String {
            String(userID.utf16.reduce(seed) { ($0 ^ UInt32($1)) &* 0x0100_0193 }, radix: 36)
        }
        return "\(fnv(0x811C_9DC5))-\(fnv(0x2B2D_5A7F))"
    }

    /// The account the day would sync as right now.
    private var account: String? {
        guard session.isSignedIn, let id = session.user?.id, !id.isEmpty else { return nil }
        return Self.key(id)
    }

    public var phase: Phase {
        if !enabled { return .off }
        guard let account else { return .signedOut }
        if sessionEnded { return .ended }
        if unsupported.contains(AppSession.origin(session.host)) { return .unsupported }
        if stopped.contains(account) { return .stopped }
        if let problem { return problem }
        if store.day.sync.owner == account, let at = store.day.sync.at { return .synced(at.date) }
        return running ? .syncing : session.phase == .offline ? .offline : .waiting
    }

    // MARK: - When

    /// Once, when the app starts.
    public func start() {
        guard !started else { return }
        started = true
        store.onLocalChange = { [weak self] in self?.dayChanged() }
        watchSession()
        sessionChanged()
    }

    /// The app is in front again.
    public func cameToFront() {
        inFront = true
        kick()
    }

    /// The app leaves the front: no timed syncs until it's back, but what
    /// changed just before still goes out now, while iOS lets it.
    public func leftFront() async {
        inFront = false
        nextTimer?.cancel()
        nextTimer = nil
        guard changeTimer != nil || task != nil else { return }
        changeTimer?.cancel()
        changeTimer = nil
        await syncNow()
    }

    /// The connection is back.
    public func reconnected() {
        failures = 0
        kick()
    }

    /// One sync, or the one already running. Returns when it's done.
    public func syncNow() async {
        kick()
        await task?.value
    }

    private func kick() {
        guard started, enabled, task == nil else { return }
        task = Task { [weak self] in
            repeat {
                self?.again = false
                await self?.attempt()
            } while self?.again == true && !Task.isCancelled
            self?.task = nil
        }
    }

    private func dayChanged() {
        guard started, enabled, mayTry else { return } // signed out, it simply waits: signing in sends everything
        changeTimer?.cancel()
        changeTimer = timer(Self.debounce) { [weak self] in
            self?.changeTimer = nil
            self?.kick()
        }
    }

    private func schedule(_ delay: TimeInterval) {
        nextTimer?.cancel()
        nextTimer = nil
        guard inFront, enabled else { return }
        nextTimer = timer(delay) { [weak self] in
            self?.nextTimer = nil
            self?.kick()
        }
    }

    private func cancelTimers() {
        changeTimer?.cancel()
        nextTimer?.cancel()
        (changeTimer, nextTimer) = (nil, nil)
    }

    private func watchSession() {
        withObservationTracking {
            _ = (session.phase, session.user?.id, session.host)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.watchSession()
                self?.sessionChanged()
            }
        }
    }

    private func sessionChanged() {
        let account = account
        defer { lastAccount = account }
        guard let account else {
            ended = nil // whoever signs in next brings a session of their own
            cancelTimers()
            return
        }
        if account != lastAccount {
            (failures, problem) = (0, nil)
            // A request still out belongs to whoever was signed in before: its
            // answer is dropped, and this account's sync follows it.
            if task != nil { again = true }
            store.chatBelongs(to: account)
        }
        // Whose day it is, at once: this account never sees the last one's
        // day, and nothing done from now on is cleared by a later sync. Only
        // where it may sync: a day that exists nowhere else isn't cleared for
        // a server that won't take it.
        if enabled, mayTry { store.own(account) }
        kick()
    }

    // MARK: - One sync

    private var sessionEnded: Bool {
        ended.map { $0.host == session.host && $0.token == session.api.token } ?? false
    }

    private var mayTry: Bool {
        guard let account else { return false }
        return !sessionEnded && !stopped.contains(account) && !unsupported.contains(AppSession.origin(session.host))
    }

    private func attempt() async {
        guard started, enabled, mayTry, let account else { return }
        nextTimer?.cancel()
        nextTimer = nil
        store.own(account)
        let revision = store.revision
        let host = session.host
        let api = session.api
        let token = api.token
        running = true
        defer { running = false }
        let result: Result<JSONValue, Error>
        do {
            result = .success(try await api.syncDay(store.day.syncBody))
        } catch {
            result = .failure(error)
        }
        // Someone else is signed in by now, or the switch went off.
        guard enabled, self.account == account, session.host == host else { return }
        switch result {
        case .success(let answer):
            guard let day = answer.objectValue, day["v"]?.intValue == 1 else { return retry(.failed) }
            guard store.revision == revision else {
                again = true // changed here meanwhile: this answer is already old
                return
            }
            store.adopt(day, now: now())
            (failures, problem) = (0, nil)
            schedule(Self.every)
        case .failure(let error):
            switch error {
            case APIError.notFound:
                unsupported.insert(AppSession.origin(host))
            case APIError.unauthorized, APIError.server(status: 401, _):
                // A late 401 for a session that was replaced meanwhile says
                // nothing about the new one.
                if session.api.token == token { ended = (host, token) } else { again = true }
            case APIError.server(status: 408, _), APIError.rateLimited, APIError.decoding:
                retry(.failed)
            case APIError.server(status: 400..<500, _), APIError.forbidden:
                stopped.insert(account)
            case APIError.server:
                retry(.failed)
            case is CancellationError:
                break
            default:
                retry(.offline)
            }
        }
    }

    private func retry(_ phase: Phase) {
        problem = phase
        schedule(Self.ladder[min(failures, Self.ladder.count - 1)])
        failures += 1
    }

    // MARK: - In words

    /// The line under the switch in Settings.
    public var status: String {
        switch phase {
        case .off: return "Your day stays on this device."
        case .signedOut: return "Sign in and your day is the same on all your devices."
        case .ended: return "Sign in again to go on syncing. Your day is safe on this device."
        case .waiting: return "Not synced yet."
        case .syncing: return "Syncing…"
        case .synced(let at):
            let time = at.formatted(date: .omitted, time: .shortened)
            return Calendar.current.isDate(at, inSameDayAs: now()) ? "Synced at \(time)."
                : "Synced on \(at.formatted(.dateTime.day().month())) at \(time)."
        case .offline: return "Can’t reach your server. Your day is saved here and syncs later."
        case .failed: return "Sync didn’t work this time. Your day is saved here and syncs later."
        case .unsupported: return "This server doesn’t sync days yet. Your day stays on this device."
        case .stopped: return "The server didn’t accept your day. It tries again the next time you open the app."
        }
    }
}

/// A timer sync runs on (tests bring their own).
@MainActor
protocol DayTimer: AnyObject {
    typealias Make = @MainActor (_ after: TimeInterval, _ then: @escaping @MainActor () -> Void) -> any DayTimer
    func cancel()
}

private final class TaskTimer: DayTimer {
    private var task: Task<Void, Never>?

    static func make(after: TimeInterval, then: @escaping @MainActor () -> Void) -> any DayTimer {
        let timer = TaskTimer()
        timer.task = Task {
            try? await Task.sleep(for: .seconds(after))
            if !Task.isCancelled { then() }
        }
        return timer
    }

    func cancel() { task?.cancel() }
}
