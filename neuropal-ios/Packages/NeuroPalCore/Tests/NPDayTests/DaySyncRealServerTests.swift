import Foundation
import Testing
@testable import NPDay

/// Day sync against a real NeuroPal backend, two devices of one account, then
/// another account on the first device and the first one back, and at last
/// deleted. Off unless NP_E2E_HOST is set (see RealServerTests in NPCoreTests;
/// invite code NP_E2E_INVITE, else np-e2e).
@MainActor
@Suite("Day sync on a real server", .enabled(if: ProcessInfo.processInfo.environment["NP_E2E_HOST"] != nil))
struct DaySyncRealServerTests {
    let host = URL(string: ProcessInfo.processInfo.environment["NP_E2E_HOST"] ?? "http://localhost:4100")!
    let invite = ProcessInfo.processInfo.environment["NP_E2E_INVITE"] ?? "np-e2e"

    /// Timers that never go off: the test says when to sync.
    private final class Never: DayTimer {
        func cancel() {}
    }

    private func device(_ day: DayData = .starter, file: URL? = nil) -> (store: DayStore, session: AppSession, sync: DaySync) {
        let store = DayStore(day: day, fileURL: file, chatURL: nil)
        let session = AppSession(host: host, store: MemorySessionStore(), makeAPI: { HTTPNeuroPalAPI(host: $0) })
        return (store, session, DaySync(store: store, session: session, defaults: nil, timer: { _, _ in Never() }, now: { Date() }))
    }

    @Test func oneDayOnTwoDevicesAndNoneForSomeoneElse() async throws {
        let email = "day-\(UUID().uuidString.prefix(8).lowercased())@example.com"
        var before = DayData.sample
        before.addDump("written before there was an account")
        before.recordCheckIn(.yellow, level: 0.5, at: Date().addingTimeInterval(-600))
        let phone = device(before, file: FileManager.default.temporaryDirectory.appending(path: "day-\(UUID().uuidString).json"))
        let pad = device()
        phone.sync.start()
        pad.sync.start()
        try await phone.session.register(email: email, password: "correct horse", name: "Day", inviteCode: invite)
        await phone.sync.syncNow()
        guard case .synced = phone.sync.phase else {
            Issue.record("the phone didn't sync: \(phone.sync.phase)")
            return
        }
        #expect(phone.store.day.sync.gen == 1)
        try await pad.session.signIn(email: email, password: "correct horse")
        await pad.sync.syncNow()
        #expect(pad.store.day.anchors == phone.store.day.anchors, "the same four anchors, to the last field")
        #expect(pad.store.day.tasks == phone.store.day.tasks, "one set of starters, not two")
        #expect(pad.store.day.dump == phone.store.day.dump)
        #expect(pad.store.day.state == .yellow && pad.store.day.checkins == phone.store.day.checkins)

        // Both change it at once.
        pad.store.setAnchor("a1", status: .done)
        pad.store.removeAnchor("a4")
        var draft = AnchorDraft(phone.store.day.anchors[0])
        draft.title = "Morning meds, blue"
        phone.store.saveAnchor(draft, id: "a1")
        phone.store.checkIn(.green, level: 0.1)
        let line = try #require(phone.store.removeDump(phone.store.day.dump[0].id))
        for d in [phone, pad, phone, pad] { await d.sync.syncNow() }
        #expect(phone.store.day.anchors == pad.store.day.anchors && phone.store.day.anchors.map(\.id) == ["a1", "a2", "a3"])
        #expect(phone.store.day.anchors[0].title == "Morning meds, blue")
        #expect(phone.store.day.status(of: phone.store.day.anchors[0]) == .done)
        #expect(pad.store.day.state == .green && pad.store.day.dump.isEmpty)

        // Undo, under a new id; the same again changes nothing.
        phone.store.restoreDump(line)
        await phone.sync.syncNow()
        await pad.sync.syncNow()
        #expect(pad.store.day.dump.map(\.text) == ["written before there was an account"])
        let settled = pad.store.day.syncBody
        await pad.sync.syncNow()
        #expect(pad.store.day.syncBody == settled)

        // Someone else signs in on the phone, before its last line was sent.
        phone.store.addDump("not sent yet")
        phone.session.signOut()
        try await phone.session.register(email: "x-\(email)", password: "correct horse", name: nil, inviteCode: invite)
        await phone.sync.syncNow()
        #expect(phone.store.day.dump.isEmpty && phone.store.day.anchors.isEmpty && phone.store.day.checkins.isEmpty)
        #expect(phone.store.day.tasks.map(\.id) == ["mvd-1", "mvd-2", "mvd-3"])
        await pad.sync.syncNow()
        #expect(pad.store.day.dump.count == 1, "and nothing happened to the first account's day")

        // The first one is back: the line was only put away.
        phone.session.signOut()
        try await phone.session.signIn(email: email, password: "correct horse")
        await phone.sync.syncNow()
        await pad.sync.syncNow()
        #expect(pad.store.day.dump.map(\.text).contains("not sent yet") && pad.store.day.dump.count == 2)
        #expect(phone.store.day.syncBody == pad.store.day.syncBody)

        // The first account is deleted: the password is needed, and nothing stays.
        pad.session.onAccountDeleted = { pad.store.startOver() }
        await #expect(throws: APIError.forbidden("the password is not right")) {
            try await pad.session.deleteAccount(password: "wrong horse")
        }
        #expect(pad.session.phase == .signedIn && pad.store.day.dump.count == 2)
        try await pad.session.deleteAccount(password: "correct horse")
        #expect(pad.session.phase == .signedOut && pad.store.day == .starter)
        await #expect(throws: APIError.server(status: 401, message: "invalid email or password")) {
            try await pad.session.signIn(email: email, password: "correct horse")
        }
    }
}
