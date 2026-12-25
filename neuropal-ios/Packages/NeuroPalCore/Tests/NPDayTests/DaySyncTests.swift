import Foundation
import NPTokens
import Testing
@testable import NPDay

// Day sync (docs/DAY-SYNC.md §8): this device against a small server that
// merges by the contract's rules. The same cases as the Flutter app's
// test/day_sync_test.dart.

/// §5, as much of it as two devices need.
private final class FakeDayServer: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: [String: [String: JSONValue]]] = [:]
    private var checkins: [String: JSONValue] = [:]
    private var waiting: CheckedContinuation<Void, Never>?
    var gen = 1
    var failure: APIError?
    /// Ids it silently refuses.
    var refuses: Set<String> = []
    /// Hold the next answer until `release()`; what it answers is already decided.
    var hold = false
    var clock: () -> Date = { Date() }
    private(set) var bodies: [JSONValue] = []

    var isHolding: Bool { lock.withLock { waiting != nil } }
    func release() {
        lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { waiting = nil }
            return waiting
        }?.resume()
    }

    func erase() {
        lock.withLock {
            items = [:]
            checkins = [:]
            gen += 1
        }
    }

    /// One item it holds, by section and id.
    func item(_ section: String, _ id: String) -> JSONValue? {
        lock.withLock { items[section]?[id].map { .object($0) } }
    }

    func sync(_ body: JSONValue) async throws -> JSONValue {
        let answer: JSONValue = try lock.withLock {
            bodies.append(body)
            if let failure { throw failure }
            if let sent = body["gen"]?.intValue, sent < gen { return state(erased: true) }
            for section in ["anchors", "tasks", "dump"] {
                for item in body[section]?.arrayValue ?? [] {
                    guard let new = item.objectValue, let id = new["id"]?.stringValue, !refuses.contains(id) else { continue }
                    items[section, default: [:]][id] = merge(items[section]?[id], new)
                }
            }
            let now = Stamp(clock())
            for c in body["checkins"]?.arrayValue ?? [] {
                guard var o = c.objectValue, let at = o["at"]?.stringValue.flatMap(Stamp.init(iso:)) else { continue }
                let kept = at.ms > now.ms + 60_000 ? now : at
                o["at"] = .string(kept.iso)
                checkins[kept.iso] = .object(o)
            }
            return state(erased: false)
        }
        if hold {
            hold = false
            await withCheckedContinuation { c in lock.withLock { waiting = c } }
        }
        return answer
    }

    private func merge(_ old: [String: JSONValue]?, _ new: [String: JSONValue]) -> [String: JSONValue] {
        func text(_ o: [String: JSONValue], _ key: String) -> String { o[key]?.stringValue ?? "" }
        guard let old else { return tombstoneIfDeleted(new) }
        var out = text(new, "updatedAt") > text(old, "updatedAt") ? new : old
        let ticked = text(new, "tickAt") > text(old, "tickAt") ? new : old
        (out["doneOn"], out["tickAt"]) = (ticked["doneOn"], ticked["tickAt"])
        out["deletedAt"] = .string(max(text(new, "deletedAt"), text(old, "deletedAt")))
        return tombstoneIfDeleted(out)
    }

    private func tombstoneIfDeleted(_ o: [String: JSONValue]) -> [String: JSONValue] {
        let deleted = o["deletedAt"]?.stringValue ?? ""
        var out = o
        if deleted.isEmpty || deleted < (o["updatedAt"]?.stringValue ?? "") {
            out["deletedAt"] = .null
            return out
        }
        return o.filter { ["id", "createdAt", "updatedAt", "deletedAt"].contains($0.key) }
    }

    private func state(erased: Bool) -> JSONValue {
        var o: [String: JSONValue] = ["v": 1, "gen": .number(Double(gen)), "erased": .bool(erased)]
        for section in ["anchors", "tasks", "dump"] { o[section] = .array((items[section] ?? [:]).values.map { .object($0) }) }
        o["todos"] = [["id": "td", "title": "not for this app"]]
        o["checkins"] = .array(checkins.sorted { $0.key < $1.key }.map(\.value))
        return .object(o)
    }
}

@MainActor
private final class FakeTimers {
    final class One: DayTimer {
        let after: TimeInterval
        let then: @MainActor () -> Void
        var alive = true
        init(_ after: TimeInterval, _ then: @escaping @MainActor () -> Void) { (self.after, self.then) = (after, then) }
        func cancel() { alive = false }
    }

    private var all: [One] = []
    func make(_ after: TimeInterval, _ then: @escaping @MainActor () -> Void) -> any DayTimer {
        all.append(One(after, then))
        return all[all.count - 1]
    }

    var pending: [TimeInterval] { all.filter(\.alive).map(\.after).sorted() }
    func fire(_ after: TimeInterval) {
        guard let t = all.last(where: { $0.alive && $0.after == after }) else { return }
        t.alive = false
        t.then()
    }
}

/// One phone: its day, its session, its sync.
@MainActor
private struct Device {
    let store: DayStore
    let session: AppSession
    let sync: DaySync
    let timers = FakeTimers()
    let defaults: UserDefaults

    init(_ server: FakeDayServer, day: DayData? = nil, fileURL: URL? = nil, signedIn: Bool = true) async {
        let host = URL(string: "https://mock.neuropal.invalid")!
        let store = DayStore(day: day, fileURL: fileURL, chatURL: nil)
        session = AppSession(
            host: host,
            store: MemorySessionStore(signedIn ? StoredSession(host: AppSession.origin(host), token: "mock-token", user: MockFixtures.user) : nil),
            makeAPI: { host in
                let api = MockNeuroPalAPI(host: host, token: nil, latency: .zero)
                api.onSyncDay = { try await server.sync($0) }
                return api
            })
        defaults = UserDefaults(suiteName: "day-sync-\(UUID().uuidString)")!
        self.store = store
        sync = DaySync(store: store, session: session, defaults: defaults, timer: timers.make, now: { Date() })
        await session.boot()
        sync.start()
        await settle()
    }

    /// Everything that is on its way has arrived.
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
        await sync.syncNow()
        for _ in 0..<20 { await Task.yield() }
    }

    func signIn(_ email: String) async throws {
        try await session.signIn(email: email, password: "pw")
        await settle()
    }

    /// The 2.5 s after a change have passed.
    func pause() async {
        timers.fire(DaySync.debounce)
        await settle()
    }
}

private func tempURL() -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "npsync-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appending(path: "day.json")
}

// MARK: - There and back

@MainActor
@Test func sendsEverythingTakesTheAnswerAndKeepsTheGeneration() async throws {
    let server = FakeDayServer()
    server.gen = 2
    var day = DayData.sample
    day.removeTask("mvd-3")
    day.removeDump(day.addDump("gone")!.id)
    day.addDump("a line")
    day.recordCheckIn(.yellow, level: 0.5)
    let phone = await Device(server, day: day)
    let body = try #require(server.bodies.first)
    #expect(body["v"] == 1 && body["gen"] == nil, "a first sync has no generation to send")
    #expect(body["anchors"]?.arrayValue?.count == 4)
    #expect(body["tasks"]?.arrayValue?.compactMap { $0["deletedAt"]?.stringValue }.count == 1)
    #expect(body["tasks"]?.arrayValue?.last?.objectValue?.keys.sorted() == ["createdAt", "deletedAt", "id", "updatedAt"], "a tombstone has no content")
    #expect(body["dump"]?.arrayValue?.count == 2 && body["checkins"]?.arrayValue?.count == 1)
    #expect(body["silent"] == nil && body["skips"] == nil && body["owner"] == nil, "what belongs to this device stays here")
    #expect(phone.store.day.sync.gen == 2)
    #expect(phone.store.day.tasks.map(\.id) == ["mvd-1", "mvd-2"] && phone.store.day.dump.map(\.text) == ["a line"])
    if case .synced = phone.sync.phase {} else { Issue.record("\(phone.sync.phase)") }
    #expect(phone.timers.pending == [DaySync.every])
    phone.timers.fire(DaySync.every)
    await phone.settle()
    #expect(server.bodies.count >= 2 && server.bodies.last?["gen"] == 2)
}

@MainActor
@Test func twoDevicesHaveOneDay() async throws {
    let server = FakeDayServer()
    let phone = await Device(server)
    let pad = await Device(server)
    // Made on the phone…
    phone.store.checkIn(.yellow, level: 0.42)
    phone.store.toggleTask("mvd-2")
    let anchor = try #require(phone.store.saveAnchor(AnchorDraft(title: "Lab meeting", hour: 11, category: "study")))
    phone.store.addDump("ask about the SPAD array")
    await phone.pause()
    // …is on the iPad when it looks.
    await pad.settle()
    #expect(pad.store.day.state == .yellow && pad.store.day.level == 0.42, "Home follows the newer check-in")
    #expect(pad.store.day.isDone(pad.store.day.tasks[1]))
    #expect(pad.store.day.anchors.map(\.title) == ["Lab meeting"])
    #expect(pad.store.day.dump.map(\.text) == ["ask about the SPAD array"])
    // The iPad moves the anchor and deletes the line; the phone ticks meanwhile.
    var later = AnchorDraft(pad.store.day.anchors[0])
    later.hour = 15
    pad.store.saveAnchor(later, id: anchor.id)
    pad.store.removeDump(pad.store.day.dump[0].id)
    phone.store.setAnchor(anchor.id, status: .done)
    await pad.pause()
    await phone.pause()
    await pad.settle()
    for d in [phone, pad] {
        #expect(d.store.day.anchors.map(\.hour) == [15])
        #expect(d.store.day.status(of: d.store.day.anchors[0]) == .done, "an edit and a tick don't undo each other")
        #expect(d.store.day.dump.isEmpty)
    }
}

@MainActor
@Test func anUndoneDeletionComesBackEverywhere() async {
    let server = FakeDayServer()
    let phone = await Device(server)
    let pad = await Device(server)
    let gone = phone.store.removeTask("mvd-1")!
    await phone.pause()
    await pad.settle()
    #expect(!pad.store.day.tasks.contains { $0.id == "mvd-1" })
    #expect(server.item("tasks", "mvd-1")?["title"] == nil, "its words are gone from the server")
    phone.store.restoreTask(gone)
    await phone.pause()
    await pad.settle()
    #expect(pad.store.day.tasks.map(\.title) == ["Stay hydrated", "Take meds", "Walk"])
}

@MainActor
@Test func whatTheServerDoesntMentionStaysHere() async {
    let server = FakeDayServer()
    server.refuses = ["too-many"]
    var day = DayData.starter
    day.tasks.append(DayTask(id: "too-many", title: "Over the limit"))
    let phone = await Device(server, day: day)
    #expect(phone.store.day.tasks.last?.title == "Over the limit")
    #expect(phone.store.day.tasks.count == 4)
}

@MainActor
@Test func aPhoneClockAheadLeavesOneCheckIn() async {
    let server = FakeDayServer()
    server.clock = { Date().addingTimeInterval(-600) }
    var day = DayData.starter
    day.recordCheckIn(.red)
    let phone = await Device(server, day: day)
    #expect(phone.store.day.checkins.count == 1, "the server's copy is the only one")
    #expect(phone.store.day.checkins[0].at < Date().addingTimeInterval(-300))
    await phone.settle()
    #expect(server.bodies.last?["checkins"]?.arrayValue?.count == 1)
    #expect(phone.store.day.state == .red)
}

@MainActor
@Test func fieldsOfOtherAppsTravelAlong() async throws {
    let server = FakeDayServer()
    let android: JSONValue = ["id": "a-1", "title": "Gym", "subtitle": "", "time": ["hour": 18, "minute": 0], "icon": "directions-walk",
                              "location": ["lat": 41.1, "lng": 16.8, "radius": 150], "createdAt": "2026-11-01T07:00:00.000Z",
                              "updatedAt": "2026-11-01T07:00:00.000Z", "deletedAt": nil, "doneOn": nil, "tickAt": nil]
    _ = try await server.sync(["v": 1, "anchors": [android]])
    let phone = await Device(server)
    let gym = try #require(phone.store.day.anchors.first)
    #expect(gym.kind.id == "move" && gym.flexMinutes == nil)
    var draft = AnchorDraft(gym)
    draft.title = "Climbing"
    phone.store.saveAnchor(draft, id: gym.id)
    await phone.pause()
    let there = server.item("anchors", "a-1")
    #expect(there?["title"] == "Climbing" && there?["location"] == android["location"] && there?["icon"] == "directions-walk")
}

// MARK: - When it changes while a request is out

@MainActor
@Test func aChangeDuringTheRequestThrowsTheAnswerAway() async {
    let server = FakeDayServer()
    let phone = await Device(server)
    let before = server.bodies.count
    server.hold = true
    phone.sync.cameToFront()
    while !server.isHolding { await Task.yield() }
    phone.store.addTask("Written while it was out")
    server.release()
    await phone.settle()
    #expect(server.bodies.count >= before + 2)
    #expect(phone.store.day.tasks.last?.title == "Written while it was out")
    #expect(server.item("tasks", phone.store.day.tasks.last!.id) != nil, "and it is on the server")
}

@MainActor
@Test func aWidgetsCheckInDuringTheRequestIsKeptAndSent() async {
    let server = FakeDayServer()
    let url = tempURL()
    let phone = await Device(server, day: .starter, fileURL: url)
    phone.store.addTask("so that there is a file")
    await phone.pause()
    server.hold = true
    phone.sync.cameToFront()
    while !server.isHolding { await Task.yield() }
    DayFile.recordCheckIn(.yellow, url: url)
    server.release()
    await phone.settle()
    await phone.pause()
    #expect(phone.store.day.state == .yellow)
    #expect(server.bodies.last?["checkins"]?.arrayValue?.count == 1)
}

@MainActor
@Test func syncsShortlyAfterTheLastChange() async {
    let server = FakeDayServer()
    let phone = await Device(server)
    let before = server.bodies.count
    phone.store.addTask("One")
    phone.store.addTask("Two")
    #expect(phone.timers.pending == [DaySync.debounce, DaySync.every], "one wait, started again by each change")
    #expect(server.bodies.count == before)
    // The app goes to the background: what was waiting goes out now.
    await phone.sync.leftFront()
    #expect(server.bodies.count == before + 1)
    #expect(server.bodies.last?["tasks"]?.arrayValue?.count == 5)
    #expect(phone.timers.pending.isEmpty, "nothing is timed while it is away")
    await phone.sync.leftFront()
    #expect(server.bodies.count == before + 1, "nothing new, nothing sent")
}

// MARK: - Trouble

@MainActor
@Test func withoutAnAnswerItTriesAgainMoreAndMoreSlowly() async {
    let server = FakeDayServer()
    server.failure = .offline
    let phone = await Device(server)
    // (Each look settles, which is a sync of its own.)
    #expect(phone.sync.phase == .offline)
    #expect(phone.sync.status == "Can’t reach your server. Your day is saved here and syncs later.")
    for error in [APIError.server(status: 503, message: ""), .server(status: 408, message: ""), .rateLimited(retryAfter: 1), .decoding("x")] {
        server.failure = error
        await phone.sync.syncNow()
        #expect(phone.sync.phase == .failed, "\(error)")
    }
    #expect(phone.timers.pending == [300])
    server.failure = nil
    phone.sync.reconnected()
    await phone.settle()
    #expect(phone.timers.pending == [DaySync.every])
    server.failure = .offline
    var waits: [TimeInterval] = []
    for _ in 0..<4 {
        await phone.sync.syncNow()
        waits += phone.timers.pending
    }
    #expect(waits == [5, 30, 300, 300])
}

@MainActor
@Test(arguments: [APIError.notFound, .server(status: 413, message: ""), .forbidden("")])
func aRefusalStopsUntilTheNextStart(_ error: APIError) async {
    let server = FakeDayServer()
    server.failure = error
    let phone = await Device(server)
    #expect(phone.sync.phase == (error == .notFound ? .unsupported : .stopped))
    let before = server.bodies.count
    #expect(before == 1)
    server.failure = nil
    phone.store.addTask("One")
    phone.sync.cameToFront()
    phone.sync.reconnected()
    await phone.pause()
    #expect(server.bodies.count == before && phone.timers.pending.isEmpty)
    #expect(phone.session.phase == .signedIn)
}

@MainActor
@Test func aRefusedSessionStopsSyncButSignsNobodyOut() async throws {
    let server = FakeDayServer()
    let phone = await Device(server)
    server.failure = .server(status: 401, message: "")
    await phone.sync.syncNow()
    #expect(phone.sync.phase == .ended)
    #expect(phone.session.phase == .signedIn, "the next ordinary request ends the session, not this one")
    let before = server.bodies.count
    phone.store.addTask("Kept")
    await phone.pause()
    #expect(server.bodies.count == before)
    // Signed in again: another token, and sync goes on by itself.
    server.failure = nil
    phone.session.signOut()
    try await phone.signIn(MockFixtures.user.email)
    #expect(server.bodies.count > before)
    #expect(phone.store.day.tasks.last?.title == "Kept", "the same person's day stayed")
}

@MainActor
@Test func aLateRefusalOfAnOldSessionDoesntStopTheNewOne() async throws {
    let server = FakeDayServer()
    let phone = await Device(server)
    // The request goes out with the old token, and its 401 arrives after a new sign-in.
    let api = try #require(phone.session.api as? MockNeuroPalAPI)
    let real = api.onSyncDay
    let token = "a newer token"
    api.onSyncDay = { _ in
        await MainActor.run {
            api.token = token
            api.onSyncDay = real
        }
        throw APIError.server(status: 401, message: "")
    }
    let before = server.bodies.count
    await phone.sync.syncNow()
    #expect(server.bodies.count == before + 1, "sent again with the new session")
    if case .synced = phone.sync.phase {} else { Issue.record("\(phone.sync.phase)") }
}

// MARK: - Erased, off, on again

@MainActor
@Test func erasedElsewhereMeansErasedHere() async {
    let server = FakeDayServer()
    var day = DayData.sample
    day.recordCheckIn(.red)
    day.addDump("private")
    let phone = await Device(server, day: day)
    server.erase()
    await phone.settle()
    #expect(phone.store.day.anchors.isEmpty && phone.store.day.tasks.isEmpty && phone.store.day.dump.isEmpty)
    #expect(phone.store.day.checkins.isEmpty && phone.store.day.state == nil && phone.store.day.level == nil)
    #expect(phone.store.day.sync.gen == 2)
}

@MainActor
@Test func switchedOffNothingIsSentAndOnAgainIsAFirstSync() async {
    let server = FakeDayServer()
    let phone = await Device(server)
    phone.sync.enabled = false
    #expect(phone.sync.phase == .off && phone.timers.pending.isEmpty)
    let before = server.bodies.count
    phone.store.addTask("Made while it was off")
    phone.sync.cameToFront()
    await phone.settle()
    #expect(server.bodies.count == before)
    server.erase() // erased elsewhere meanwhile
    #expect(DaySync(store: phone.store, session: phone.session, defaults: phone.defaults).enabled == false, "remembered")
    phone.sync.enabled = true
    await phone.settle()
    #expect(server.bodies[before]["gen"] == nil, "a first sync")
    #expect(phone.store.day.tasks.last?.title == "Made while it was off", "the day is added back, not lost")
}

// MARK: - Whose day it is

@MainActor
@Test func aDayFromBeforeSigningInJoinsTheFirstAccount() async throws {
    let server = FakeDayServer()
    let phone = await Device(server, signedIn: false)
    #expect(phone.sync.phase == .signedOut && server.bodies.isEmpty)
    phone.store.addTask("Made before there was an account")
    try await phone.signIn("ryx@example.com")
    #expect(server.bodies.last?["tasks"]?.arrayValue?.count == 4)
}

@MainActor
@Test func anotherAccountNeverGetsThisDay() async throws {
    let theirs = FakeDayServer()
    let url = tempURL()
    var day = DayData.sample
    day.addDump("Ryx's own thought")
    day.recordCheckIn(.red, at: Date().addingTimeInterval(-600))
    let phone = await Device(theirs, day: day, fileURL: url)
    phone.store.addTask("so that there is a file")
    phone.store.startSit(minutes: 25, label: "Ryx's thesis")
    await phone.pause()
    phone.session.signOut()
    await phone.settle()
    #expect(phone.store.day.dump.count == 1, "signing out keeps the day: it is the person's")
    DayFile.recordCheckIn(.yellow, url: url) // the widget still works
    phone.store.dumpDraft = "half a thou"
    // Someone else signs in on this phone.
    let before = theirs.bodies.count
    try await phone.signIn("someone@example.com")
    let sent = try #require(theirs.bodies[before...].first)
    #expect(sent["dump"] == [] && sent["anchors"] == [] && sent["checkins"] == [] && sent["gen"] == nil)
    #expect(sent["tasks"]?.arrayValue?.compactMap { $0["id"]?.stringValue } == ["mvd-1", "mvd-2", "mvd-3"])
    #expect(phone.store.day.sit == nil && phone.store.day.checkins.allSatisfy { $0.state != .yellow })
    #expect(phone.store.dumpDraft.isEmpty)

    // The first one signs in again, and everything is back, also what was never sent.
    phone.store.addDump("Someone's thought")
    await phone.pause()
    phone.session.signOut()
    await phone.settle()
    let sofar = theirs.bodies.count
    try await phone.signIn("ryx@example.com")
    let back = try #require(theirs.bodies[sofar...].first)
    #expect(back["dump"]?.arrayValue?.compactMap { $0["text"]?.stringValue } == ["Ryx's own thought"] && back["gen"]?.intValue == 1)
    #expect(back["checkins"]?.arrayValue?.contains { $0["state"]?.stringValue == "yellow" } == true, "from the widget, while signed out")
    #expect(phone.store.day.sit?.label == "Ryx's thesis")
    let waiting = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        .filter { $0.hasPrefix(url.deletingPathExtension().lastPathComponent + "-of-") }
    #expect(waiting.count == 1, "only the other one's day waits now")
}

@MainActor
@Test func aServerWithoutDaySyncClearsNobodysDay() async throws {
    let server = FakeDayServer()
    var day = DayData.starter
    day.addDump("only on this phone")
    day.sync.owner = DaySync.key("someone from before")
    server.failure = .notFound
    let phone = await Device(server, day: day)
    // The first try finds out; the owner step ran before it, as it must.
    #expect(phone.sync.phase == .unsupported)
    phone.store.addDump("kept from here on")
    phone.session.signOut()
    try await phone.signIn("third@example.com")
    #expect(phone.store.day.dump.map(\.text) == ["kept from here on"], "nothing is sent anywhere, so nothing is cleared")
}

@Test func anAccountsKeyTellsAccountsApartAndSaysNothing() {
    // The Flutter app's accountKey gives the same.
    let a = DaySync.key("000000000000000000000001")
    #expect(a != DaySync.key("000000000000000000000002") && !a.contains("0000"))
    #expect(a.split(separator: "-").count == 2)
}

// MARK: - Reminders for anchors

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// Thursday 29 October 2026.
private func at(_ h: Int, _ m: Int, day: Int = 29) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 10, day: day, hour: h, minute: m))!
}

@Test func anchorsRingEveryDayAtTheirTime() {
    var d = DayData.sample
    d.setRings("a2", false)
    let list = AnchorNotice.all(for: d, now: at(7, 0), calendar: utc)
    #expect(list.map(\.id) == ["anchor:a1", "anchor:a3", "anchor:a4"], "medication first, and not the silent one")
    #expect(list.allSatisfy { $0.repeats && $0.time.weekday == nil && $0.time.day == nil })
    #expect(list.allSatisfy { $0.time.calendar == nil && $0.time.timeZone == nil }, "at the clock where the phone is, not where it was")
    #expect(list[0].title == "Morning meds" && list[0].body == "With water" && list[0].time.hour == 8 && list[0].time.minute == 30)
    #expect(list[1].body == "13:00")
}

@Test func medsAlreadyTakenDontRingAgainToday() {
    var d = DayData.sample
    d.setAnchor("a1", status: .done, now: at(8, 0), calendar: utc) // before 8:30
    let list = AnchorNotice.all(for: d, now: at(8, 0), calendar: utc).filter { $0.id.hasPrefix("anchor:a1") }
    #expect(list.count == 7)
    #expect(list.filter(\.repeats).compactMap(\.time.weekday) == [1, 2, 3, 4, 6, 7], "not today, a Thursday")
    #expect(list.allSatisfy { !$0.repeats || $0.time.calendar == nil && $0.time.timeZone == nil })
    let once = list.first { !$0.repeats }
    #expect(once?.time.day == 5 && once?.time.month == 11 && once?.time.hour == 8, "next Thursday, once")
    // After its time, and the day after, a daily one does it again.
    #expect(AnchorNotice.all(for: d, now: at(8, 31), calendar: utc).filter { $0.id.hasPrefix("anchor:a1") }.map(\.repeats) == [true])
    #expect(AnchorNotice.all(for: d, now: at(7, 0, day: 30), calendar: utc).filter { $0.id.hasPrefix("anchor:a1") }.count == 1)
}

@Test func neverMoreThanTheSystemKeeps() {
    var d = DayData()
    for i in 0..<70 {
        d.anchors.append(DayAnchor(id: "x\(i)", title: "Anchor \(i)", hour: 12, minute: i % 60, category: i == 69 ? "medication" : "other"))
    }
    d.sortAnchors()
    for a in d.anchors { d.setAnchor(a.id, status: .done, now: at(9, 0), calendar: utc) }
    let list = AnchorNotice.all(for: d, now: at(9, 0), calendar: utc)
    #expect(list.count == AnchorNotice.most && Set(list.map(\.id)).count == list.count)
    #expect(list.contains { $0.id.hasPrefix("anchor:x69") }, "medication is never the one left out")
}

@MainActor
private final class FakeAnchorReminders: AnchorReminderScheduling {
    var state = ReminderPermission.undecided
    var answer = ReminderPermission.allowed
    var asked = 0
    var notices: [AnchorNotice] = []
    var settled: [String] = []

    func permission() async -> ReminderPermission { state }
    func ask() async -> ReminderPermission {
        if state == .undecided {
            asked += 1
            state = answer
        }
        return state
    }

    func set(_ notices: [AnchorNotice], settled: [String]) async { (self.notices, self.settled) = (notices, settled) }
}

@MainActor
@Test func theFirstAnchorThatShouldRingAsks() async throws {
    let fake = FakeAnchorReminders()
    let store = DayStore(day: .starter, fileURL: nil, chatURL: nil, anchorReminders: fake)
    store.refreshAnchorReminders()
    await store.anchorTask?.value
    #expect(fake.asked == 0 && store.anchorPermission == .undecided, "never at launch")
    store.saveAnchor(AnchorDraft(title: "Quiet one", hour: 23, minute: 58), rings: false)
    await store.anchorTask?.value
    #expect(fake.asked == 0)
    let meds = try #require(store.saveAnchor(AnchorDraft(title: "Meds", hour: 23, minute: 59, category: "medication")))
    await store.anchorTask?.value
    #expect(fake.asked == 1 && store.anchorPermission == .allowed)
    #expect(fake.notices.map(\.title) == ["Meds"])
    store.setAnchor(meds.id, status: .done)
    await store.anchorTask?.value
    #expect(fake.settled == [meds.id], "what it left in Notification Center goes")
    store.removeAnchor(meds.id)
    await store.anchorTask?.value
    #expect(fake.notices.isEmpty)
}

@MainActor
@Test func aRefusalIsKnownSoTheFormCanSayIt() async {
    let fake = FakeAnchorReminders()
    fake.answer = .refused
    let store = DayStore(day: .starter, fileURL: nil, chatURL: nil, anchorReminders: fake)
    store.saveAnchor(AnchorDraft(title: "Meds", hour: 8))
    await store.anchorTask?.value
    #expect(store.anchorPermission == .refused && fake.notices.isEmpty)
    // Switched on in the Settings app meanwhile.
    fake.state = .allowed
    store.refreshAnchorReminders()
    await store.anchorTask?.value
    #expect(store.anchorPermission == .allowed && fake.notices.count == 1)
}
