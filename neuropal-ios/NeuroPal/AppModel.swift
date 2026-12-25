import BackgroundTasks
import Network
import NPCore
import NPDay
import NPReader
import NPTheme
import NPTokens
import Observation
import SwiftUI
import UIKit
import WidgetKit

/// The composition root: builds the session (a real server or the mock) and
/// the stores, once per launch. Each window has a navigator of its own (two
/// iPad windows can be in different places); the rest is shared.
@MainActor
@Observable
final class AppModel {
    /// Named in Info.plist too (BGTaskSchedulerPermittedIdentifiers).
    static let refreshTask = "io.neuropal.ios.daysync"

    let options: LaunchOptions
    let session: AppSession
    let themeStore: ThemeStore
    let dayStore: DayStore
    let daySync: DaySync
    let preferences: AppPreferences
    @ObservationIgnored private var bootTask: Task<Void, Never>?
    @ObservationIgnored private var connectivity: ConnectivityWatcher?
    /// Every window reports phase changes; each is acted on once.
    @ObservationIgnored private var handledPhase: AppSession.Phase?
    /// Where a tapped notification opens: the window in front.
    @ObservationIgnored private weak var frontNavigator: AppNavigator?
    @ObservationIgnored private var pendingRoute: NPRoute?
    /// A window has been there (iOS can start the app in the background, without one).
    @ObservationIgnored private var shown = false

    init(options: LaunchOptions) {
        self.options = options
        if options.mock {
            // Offline fixtures, never touching the Keychain or saved data.
            let signedIn = !options.signedOut
            let mockHost = URL(string: "https://mock.neuropal.invalid")!
            let offline = options.offline
            session = AppSession(
                host: mockHost,
                store: MemorySessionStore(signedIn
                    ? StoredSession(host: AppSession.origin(mockHost), token: "mock-token", user: MockFixtures.user)
                    : nil, wasSignedOut: !signedIn),
                makeAPI: { host in
                    let api = MockNeuroPalAPI(host: host, token: signedIn ? "mock-token" : nil)
                    api.offline = offline
                    return api
                })
            themeStore = ThemeStore(appearance: options.appearance, persist: false)
            dayStore = DayStore(persist: false)
            preferences = AppPreferences(defaults: nil)
        } else if let host = options.host {
            // A real server for this launch only: nothing read or saved.
            let seeded = options.token.map { StoredSession(host: AppSession.origin(host), token: $0) }
            session = AppSession(host: host, store: MemorySessionStore(seeded), makeAPI: { h in HTTPNeuroPalAPI(host: h) })
            themeStore = ThemeStore(persist: false)
            dayStore = DayStore(persist: false)
            preferences = AppPreferences(defaults: nil)
        } else {
            // The real thing: the address the person chose (or the default),
            // the session in the Keychain, bound to that address.
            let defaults = UserDefaults.standard
            let host = ServerAddress.saved(in: defaults) ?? AppSession.defaultHost
            session = AppSession(host: host, store: KeychainSessionStore(defaults: defaults), makeAPI: { h in HTTPNeuroPalAPI(host: h) })
            session.onHostChange = { ServerAddress.save($0, in: defaults) }
            themeStore = ThemeStore()
            dayStore = DayStore()
            preferences = AppPreferences()
        }
        daySync = DaySync(store: dayStore, session: session, defaults: dayStore.isPersistent ? .standard : nil)
        // Page images (ticket URLs) and anything else loaded through the
        // shared session stay in memory only, never on disk.
        URLCache.shared = URLCache(memoryCapacity: 24 << 20, diskCapacity: 0)
        session.onAccount = { [dayStore] server, user in
            ReaderAccount.use(server: server, user: user)
            dayStore.opens(for: user)
        }
        session.onSessionEnd = { [themeStore, dayStore] how in
            // What the account leaves on this device goes with its session. The
            // day stays: it is the person's, and joins only the account it
            // belongs to (DaySync). The talk with Pal is only here: when the
            // server ended the session it waits, for the same account (DayStore).
            AccountTraces.remove()
            ReaderAccount.forget(left: how == .left)
            if how == .left { dayStore.clearChat() }
            themeStore.forgetServer()
            WidgetCenter.shared.reloadAllTimelines()
        }
        session.onAccountDeleted = { [themeStore, dayStore] in
            dayStore.startOver()
            themeStore.startOver()
        }
        NotificationRouter.shared.onOpen = { [weak self] route in self?.openFromNotification(route) }
    }

    // MARK: - Windows

    func windowBecameActive(_ navigator: AppNavigator) { frontNavigator = navigator }

    /// A tapped notification. The place is set even before the app shows it:
    /// the first screen drawn is then the right one.
    private func openFromNotification(_ route: NPRoute) {
        if let frontNavigator { frontNavigator.open(route) } else { pendingRoute = route }
    }

    /// Every window calls this when it appears. The first one takes the place
    /// to start at, before anything is drawn there, and checks the session.
    func start(navigator: AppNavigator) async {
        frontNavigator = navigator
        guard !shown else { return await boot() }
        shown = true
        if let route = pendingRoute ?? options.route { navigator.open(route) }
        pendingRoute = nil
        daySync.start()
        watchConnectivity()
        // Pictures: the device lies down before the first screen (and may stand up after it).
        if let turn = options.turns.first { await self.turn(turn) }
        await boot()
        for turn in options.turns.dropFirst() { await self.turn(turn) }
        if let route = options.then {
            // Pictures: a place opened in the running app, like a tap.
            try? await Task.sleep(for: .seconds(1.5))
            navigator.open(route)
        }
    }

    private func turn(_ to: UIInterfaceOrientationMask) async {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.requestGeometryUpdate(.iOS(interfaceOrientations: to))
        try? await Task.sleep(for: .seconds(2))
    }

    private func boot() async {
        let task = bootTask ?? Task {
            // A fresh install starts signed out (a Keychain session can outlive
            // an uninstall). Judged now, not in App.init: iOS can build the
            // app before the first unlock, when the defaults read as empty.
            if let keychain = session.store as? KeychainSessionStore, UIApplication.shared.isProtectedDataAvailable {
                keychain.forgetSessionFromAnEarlierInstall()
            }
            await session.boot()
        }
        bootTask = task
        await task.value
    }

    /// The session changed: boot finished signed in, a sign-in, another
    /// server, back online after opening offline.
    func sessionPhaseChanged(to phase: AppSession.Phase) {
        guard phase != handledPhase else { return }
        handledPhase = phase
        guard phase == .signedIn else { return }
        // The look follows the account. Another account takes its own look
        // instead of receiving the last one's.
        let account = session.user.map { "\(AppSession.origin(session.host))#\($0.id)" }
        Task { await themeStore.syncWithServer(session.api, account: account) }
    }

    // MARK: - Front and back

    /// The session is checked again (at most every few minutes, sooner after an
    /// offline start), and the day on the other devices. (What a widget wrote
    /// meanwhile, the day store takes in by itself.)
    func cameToFront() {
        Task { await session.refresh(minimumInterval: session.phase == .offline ? 30 : 180) }
        daySync.cameToFront()
    }

    /// The last changes still go out, and iOS is asked to wake the app now and then.
    func leftFront() {
        guard !options.mock else { return }
        let app = UIApplication.shared
        var time: UIBackgroundTaskIdentifier = .invalid
        let end = { @MainActor in
            guard time != .invalid else { return }
            app.endBackgroundTask(time)
            time = .invalid
        }
        time = app.beginBackgroundTask { end() }
        Task {
            await daySync.leftFront()
            end()
        }
        askForRefresh()
    }

    private func askForRefresh() {
        guard daySync.enabled, session.isSignedIn else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// iOS woke the app without showing it: one sync, so that anchors made or
    /// ticked elsewhere ring right here, and the widgets are up to date.
    func refreshInBackground() async {
        askForRefresh()
        // Before the first unlock nothing can be read. That is no reason to
        // think the person signed out.
        guard session.store.load(host: session.host) != nil else { return }
        dayStore.reloadFromDisk()
        await boot()
        daySync.start()
        await daySync.syncNow()
    }

    /// When the network comes back, an app that opened offline checks again at once.
    private func watchConnectivity() {
        guard !options.mock, connectivity == nil else { return }
        let watcher = ConnectivityWatcher { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.session.phase == .offline { await self.session.refresh(force: true) }
                self.daySync.reconnected()
            }
        }
        watcher.start()
        connectivity = watcher
    }
}

/// Calls `onReconnect` when a network path becomes usable again.
final class ConnectivityWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "io.neuropal.ios.connectivity")
    private let onReconnect: @Sendable () -> Void
    private var wasSatisfied: Bool?

    init(onReconnect: @escaping @Sendable () -> Void) {
        self.onReconnect = onReconnect
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let satisfied = path.status == .satisfied
            // Runs on `queue` only, so the flag needs no lock.
            if satisfied, self.wasSatisfied == false { self.onReconnect() }
            self.wasSatisfied = satisfied
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}
