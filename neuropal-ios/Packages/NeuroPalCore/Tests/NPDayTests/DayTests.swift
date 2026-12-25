import Foundation
import Testing
@testable import NPDay

// The day's rules (DayRules.swift) and the store and the file around them.
// How a day is saved and migrated: DaySaveTests. Day sync: DaySyncTests.

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// 2026-10-29 at hh:mm UTC.
private func at(_ h: Int, _ m: Int, day: Int = 29) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 10, day: day, hour: h, minute: m))!
}

private func tempURL(_ name: String = "day.json") -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "npday-\(UUID().uuidString)", directoryHint: .isDirectory)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appending(path: name)
}

// MARK: - The slider scale

@Test func sliderRegions() {
    #expect(NervousState.forLevel(0) == .green)
    #expect(NervousState.forLevel(0.5) == .yellow)
    #expect(NervousState.forLevel(1) == .red)
    for s in NervousState.allCases { #expect(NervousState.forLevel(s.middleLevel) == s) }
}

@Test func regionEdgesAgreeWithTheNumberShown() {
    // 0–33 okay, 34–66 bit off, 67–100 overwhelmed (REGION_EDGES 0.335 / 0.665)
    #expect(NervousState.forLevel(0.33) == .green)
    #expect(NervousState.forLevel(0.34) == .yellow)
    #expect(NervousState.forLevel(0.66) == .yellow)
    #expect(NervousState.forLevel(0.67) == .red)
    #expect(NervousState.forLevel(-3) == .green)
    #expect(NervousState.forLevel(7) == .red)
    #expect(NervousState.forLevel(.nan) == .green)
    #expect(NervousState.value(0.336) == 34)
}

@Test func sliderLevelFollowsTheStoredCheckIn() {
    #expect(NervousState.sliderLevel(state: nil, level: 0.4) == nil)
    #expect(NervousState.sliderLevel(state: .yellow, level: 0.42) == 0.42)
    // a level that disagrees with the state → the middle of the state's region
    #expect(NervousState.sliderLevel(state: .red, level: 0.1) == 0.83)
    #expect(NervousState.sliderLevel(state: .green, level: nil) == 0.17)
}

// MARK: - Check-ins

@Test func checkInsWithinAMinuteRefineTheLastOne() {
    var d = DayData()
    let t = at(9, 0)
    d.recordCheckIn(.green, level: 0.1, at: t, now: t)
    d.recordCheckIn(.yellow, level: 0.4, at: t.addingTimeInterval(30), now: t.addingTimeInterval(30))
    #expect(d.checkins.count == 1)
    #expect(d.state == .yellow)
    #expect(d.level == 0.4)
    d.recordCheckIn(.red, at: t.addingTimeInterval(95), now: t.addingTimeInterval(95))
    #expect(d.checkins.count == 2)
    #expect(d.state == .red)
    #expect(d.level == nil) // a button check-in: the knob rests mid-region
    #expect(d.sliderLevel == 0.83)
}

@Test func anOlderCheckInJoinsTheHistoryInTimeOrder() {
    var d = DayData()
    let t = at(12, 0)
    d.recordCheckIn(.green, at: at(8, 0), now: t)
    d.recordCheckIn(.red, at: at(11, 0), now: t)
    // a widget tap from 10:00 that the app hears about later
    d.recordCheckIn(.yellow, at: at(10, 0), now: t)
    #expect(d.checkins.map(\.state) == [.green, .yellow, .red])
    #expect(d.state == .red, "the newer state stays")
}

@Test func aCheckInIsNeverInTheFuture() {
    var d = DayData()
    let now = at(9, 0)
    let c = d.recordCheckIn(.green, at: now.addingTimeInterval(3600), now: now)
    #expect(c.at == now)
}

@Test func checkInHistoryIsCapped() {
    var d = DayData()
    let start = at(0, 0, day: 1)
    for i in 0..<(DayData.checkinCap + 5) {
        let t = start.addingTimeInterval(TimeInterval(i * 120))
        d.recordCheckIn(i.isMultiple(of: 2) ? .green : .yellow, at: t, now: t)
    }
    #expect(d.checkins.count == DayData.checkinCap)
    #expect(d.checkins.first?.at == start.addingTimeInterval(5 * 120))
}

@Test func levelsAreCleaned() {
    var d = DayData()
    d.recordCheckIn(.red, level: 1.7, at: at(9, 0), now: at(9, 0))
    #expect(d.level == 1)
    d.recordCheckIn(.green, level: .nan, at: at(9, 5), now: at(9, 5))
    #expect(d.level == nil)
}

@Test func checkInsOfOneDay() {
    var d = DayData()
    d.recordCheckIn(.green, at: at(23, 0, day: 28), now: at(9, 0))
    d.recordCheckIn(.yellow, at: at(8, 0), now: at(9, 0))
    #expect(d.checkins(on: at(12, 0), calendar: utc).map(\.state) == [.yellow])
}

@Test func howSomeoneIsCountsForAWhile() {
    var d = DayData()
    #expect(d.currentCheckIn(now: at(9, 0), calendar: utc) == nil && d.stateSince(now: at(9, 0), calendar: utc) == nil)
    d.recordCheckIn(.green, at: at(20, 0, day: 28), now: at(20, 0, day: 28))
    d.recordCheckIn(.red, at: at(22, 30, day: 28), now: at(22, 30, day: 28))
    d.recordCheckIn(.red, at: at(23, 30, day: 28), now: at(23, 30, day: 28))
    #expect(d.currentCheckIn(now: at(0, 30), calendar: utc)?.state == .red, "midnight changes nothing")
    #expect(d.stateSince(now: at(0, 30), calendar: utc) == at(22, 30, day: 28), "since the first of them in a row")
    #expect(d.currentCheckIn(now: at(8, 0), calendar: utc) == nil, "a new morning asks again")
}

// MARK: - A new day

@Test func yesterdaysTicksDontCountToday() {
    var d = DayData.sample
    d.setTask("mvd-1", done: true, now: at(21, 0, day: 28), calendar: utc)
    d.setAnchor("a1", status: .done, now: at(9, 0, day: 28), calendar: utc)
    d.setAnchor("a2", status: .skipped, now: at(9, 0, day: 28), calendar: utc)
    #expect(d.isDone(d.tasks[0], now: at(23, 59, day: 28), calendar: utc))
    #expect(d.openTasks(now: at(23, 59, day: 28), calendar: utc).map(\.id) == ["mvd-2", "mvd-3"])
    #expect(d.status(of: d.anchors[0], now: at(23, 0, day: 28), calendar: utc) == .done)
    #expect(d.status(of: d.anchors[1], now: at(23, 0, day: 28), calendar: utc) == .skipped)
    // Midnight: nothing has to happen for the marks to be gone.
    #expect(!d.isDone(d.tasks[0], now: at(0, 1), calendar: utc))
    #expect(d.openTasks(now: at(0, 1), calendar: utc).count == 3)
    #expect(d.anchors.allSatisfy { d.status(of: $0, now: at(0, 1), calendar: utc) == .upcoming })
}

@Test func theDayHasTheSameNameOnEveryCalendar() {
    let noon = at(12, 0)
    #expect(DayName.of(noon, zone: utc.timeZone) == "2026-10-29")
    #expect(DayName.of(at(23, 30), zone: TimeZone(identifier: "Asia/Kolkata")!) == "2026-10-30", "the local date counts")
    #expect(DayName.of(at(1, 0), zone: TimeZone(identifier: "America/New_York")!) == "2026-10-28")
    // A phone set to the Buddhist calendar ticks the same day (there it's 2569).
    var buddhist = Calendar(identifier: .buddhist)
    buddhist.timeZone = utc.timeZone
    var d = DayData.starter
    d.setTask("mvd-1", done: true, now: noon, calendar: buddhist)
    #expect(d.tasks[0].doneOn == "2026-10-29")
}

// MARK: - The minimum day

@Test func theMinimumDayHoldsUpToFiveThings() {
    var d = DayData.starter
    #expect(d.tasks.map(\.id) == ["mvd-1", "mvd-2", "mvd-3"], "the starters every client shares")
    let t = at(9, 0)
    let added = d.addTask("  Walk   the dog ", now: t)
    #expect(added?.title == "Walk the dog")
    let empty = d.addTask("   ", now: t)
    #expect(empty == nil)
    let fifth = d.addTask("Eat lunch", now: t)
    #expect(fifth != nil && !d.canAddTask)
    #expect(fifth!.createdAt > added!.createdAt, "the order they were made in, also within one millisecond")
    let sixth = d.addTask("A sixth thing", now: t)
    #expect(sixth == nil)
    #expect(d.tasks.count == DayData.taskCap)
}

@Test func ticksAndEditsCarryTheirOwnStamps() {
    var d = DayData.starter
    d.toggleTask("mvd-1", now: at(9, 0), calendar: utc)
    #expect(d.tasks[0].doneOn == "2026-10-29" && d.tasks[0].tickAt == Stamp(at(9, 0)))
    #expect(d.tasks[0].updatedAt == .epoch, "a tick is not an edit")
    d.toggleTask("mvd-1", now: at(9, 5), calendar: utc)
    #expect(d.tasks[0].doneOn == nil && d.tasks[0].tickAt == Stamp(at(9, 5)), "taking a tick back is a tick too")
    d.renameTask("mvd-1", to: "  Two   glasses ", now: at(9, 6))
    #expect(d.tasks[0].title == "Two glasses" && d.tasks[0].updatedAt == Stamp(at(9, 6)))
    d.renameTask("mvd-1", to: "  ", now: at(9, 7))
    d.renameTask("mvd-1", to: "Two glasses", now: at(9, 7))
    #expect(d.tasks[0].updatedAt == Stamp(at(9, 6)), "an empty or unchanged name is no edit")
}

@Test func whatIsMadeHereWinsOverAClockThatRanAhead() {
    var d = DayData.starter
    d.tasks[0].updatedAt = Stamp(at(9, 1)) // another phone, a minute ahead
    d.tasks[0].tickAt = Stamp(at(9, 1))
    d.renameTask("mvd-1", to: "Water", now: at(9, 0))
    #expect(d.tasks[0].updatedAt == Stamp(ms: Stamp(at(9, 1)).ms + 1))
    d.setTask("mvd-1", done: true, now: at(9, 0), calendar: utc)
    #expect(d.tasks[0].tickAt == Stamp(ms: Stamp(at(9, 1)).ms + 1))
    d.removeTask("mvd-1", now: at(9, 0))
    #expect(d.gone.tasks[0].deletedAt.ms == Stamp(at(9, 1)).ms + 2)
}

@Test func aDeletedTaskComesBackWithUndo() {
    var d = DayData.starter
    d.setTask("mvd-2", done: true, now: at(9, 0), calendar: utc)
    let gone = d.removeTask("mvd-2", now: at(10, 0))!
    #expect(d.tasks.map(\.id) == ["mvd-1", "mvd-3"])
    #expect(d.gone.tasks == [Tombstone(id: "mvd-2", createdAt: .epoch, updatedAt: .epoch, deletedAt: Stamp(at(10, 0)))])
    d.restoreTask(gone, now: at(10, 0))
    #expect(d.tasks.map(\.id) == ["mvd-1", "mvd-2", "mvd-3"], "where it was")
    #expect(d.gone.tasks.isEmpty)
    #expect(d.tasks[1].updatedAt > Stamp(at(10, 0)), "an edit after its own deletion")
    #expect(d.tasks[1].doneOn == "2026-10-29", "with its tick")
    d.restoreTask(gone, now: at(10, 1))
    #expect(d.tasks.count == 3, "once")
}

// MARK: - Anchors

@Test func anchorsAreCleanedAndKeptInTimeOrder() {
    var d = DayData.sample
    let made = d.saveAnchor(AnchorDraft(title: "  Evening   meds ", subtitle: " blue  ones ", hour: 25, minute: 70,
                                        flexMinutes: 999, category: "medication"), now: at(9, 0))!
    #expect(made.title == "Evening meds" && made.subtitle == "blue ones")
    #expect(made.hour == 23 && made.minute == 59 && made.flexMinutes == 120)
    #expect(made.extra["icon"] == "medication", "the Android app rings medication by its icon")
    #expect(d.anchors.map(\.minuteOfDay) == d.anchors.map(\.minuteOfDay).sorted())
    let untitled = d.saveAnchor(AnchorDraft(title: "   "), now: at(9, 0))
    #expect(untitled == nil)

    // An edit keeps today's tick and the fields this app has no use for.
    d.setAnchor("a1", status: .done, now: at(9, 0), calendar: utc)
    d.anchors[0].extra["location"] = ["lat": 41.1]
    var draft = AnchorDraft(d.anchors[0])
    draft.hour = 22
    d.saveAnchor(draft, id: "a1", now: at(9, 5))
    let a1 = d.anchors.first { $0.id == "a1" }!
    #expect(d.status(of: a1, now: at(9, 6), calendar: utc) == .done)
    #expect(a1.hour == 22 && a1.updatedAt == Stamp(at(9, 5)) && a1.extra["location"] == ["lat": 41.1])
    #expect(d.anchors.map(\.id) == ["a2", "a3", "a4", "a1", made.id])
    d.saveAnchor(AnchorDraft(a1), id: "a1", now: at(9, 9))
    #expect(d.anchors.first { $0.id == "a1" }?.updatedAt == Stamp(at(9, 5)), "saving without a change is no edit")

    let gone = d.removeAnchor("a1", now: at(9, 10))!
    #expect(d.gone.anchors.map(\.id) == ["a1"])
    d.restoreAnchor(gone, now: at(9, 11))
    #expect(d.anchors.contains { $0.id == "a1" } && d.gone.anchors.isEmpty)
    let elsewhere = d.saveAnchor(AnchorDraft(title: "Late"), id: "deleted-on-the-ipad", now: at(9, 12))
    #expect(elsewhere == nil, "an edit of something that is gone makes nothing new")
}

@Test func theNextAnchorStaysUntilItsWindowCloses() {
    var d = DayData.sample // 08:30 (±15), 10:00 (±30), 13:00, 21:30
    func next(_ h: Int, _ m: Int) -> String? { d.nextAnchor(now: at(h, m), calendar: utc)?.id }
    #expect(next(7, 0) == "a1")
    #expect(next(8, 44) == "a1")
    #expect(next(8, 46) == "a2")
    d.setAnchor("a2", status: .done, now: at(10, 25), calendar: utc)
    #expect(next(10, 25) == "a3")
    d.setAnchor("a3", status: .skipped, now: at(10, 25), calendar: utc)
    #expect(next(10, 25) == "a4")
    #expect(d.anchorsAfterNext(now: at(7, 0), calendar: utc).map(\.id) == ["a4"])
    #expect(next(23, 0) == nil)
    d.setAnchor("a3", status: .upcoming, now: at(10, 26), calendar: utc)
    #expect(next(10, 26) == "a3", "a skip can be taken back")
    #expect(DayData.minutesUntil(d.anchors[0], now: at(8, 0), calendar: utc) == 30)
}

@Test func kindsAreTheContractsAndKeepTheirPicture() {
    #expect(AnchorCategory.all.map(\.id) == ["medication", "break", "study", "move", "other"])
    #expect(AnchorCategory.of("medication", icon: nil).label == "Meds")
    #expect(AnchorCategory.of("break", icon: "restaurant").symbol == "fork.knife")
    #expect(AnchorCategory.of(nil, icon: "school").id == "study", "an Android anchor has only an icon")
    #expect(AnchorCategory.of("study", icon: "restaurant").symbol == "book.fill", "the kind counts when they disagree")
    #expect(AnchorCategory.of("nonsense", icon: nil).id == "other")
}

// MARK: - Brain dump

@Test func theBrainDumpKeepsNewestFirst() {
    var d = DayData()
    let first = d.addDump("  first   thought ", now: at(9, 0))!
    let blank = d.addDump("\n ", now: at(9, 0))
    #expect(blank == nil)
    d.addDump("second", now: at(9, 1))
    d.addDump("third", now: at(9, 2))
    #expect(d.dump.map(\.text) == ["third", "second", "first thought"])
    let removed = d.removeDump(first.id, now: at(9, 3))
    #expect(removed == first && d.gone.dump.map(\.id) == [first.id])
    d.restoreDump(first)
    #expect(d.dump.map(\.text) == ["third", "second", "first thought"], "back where it was")
    #expect(d.dump.last!.id != first.id, "under a new id: a dump line's deletion is final")
    for i in 0..<(DayData.dumpCap + 3) { d.addDump("line \(i)", now: at(10, 0).addingTimeInterval(Double(i))) }
    #expect(d.dump.count == DayData.dumpCap)
    #expect(d.dump.first?.text == "line \(DayData.dumpCap + 2)")
}

@Test func movingALongLineToTheMinimumDayLosesNothing() {
    var d = DayData()
    let short = d.addDump("Email the lab", now: at(9, 0))!
    let long = String(repeating: "a long thought about the interferometer and its mirrors ", count: 11)
    let line = d.addDump(long, now: at(9, 1))!
    #expect(line.text.utf16.count > 600)
    #expect(d.moveDumpToTasks(short.id, now: at(9, 2)) == .moved)
    #expect(d.moveDumpToTasks(line.id, now: at(9, 2)) == .kept)
    #expect(d.dump == [line], "the short one moved, the long one is still whole")
    #expect(d.tasks[0].title == "Email the lab")
    #expect(d.tasks[1].title.hasSuffix("interferometer…") || d.tasks[1].title.hasSuffix("…"))
    #expect(d.tasks[1].title.utf16.count <= DayTask.titleMax)
    for t in ["three", "four", "five"] { d.addTask(t, now: at(9, 3)) }
    #expect(d.moveDumpToTasks(line.id, now: at(9, 4)) == .full)
    #expect(d.dump == [line])
}

@Test func shortTitlesAreCutAtAWordLikeInTheOtherApps() {
    #expect(DayText.shortTitle("one two three", max: 20) == "one two three")
    #expect(DayText.shortTitle("one two three four five", max: 15) == "one two three…")
    #expect(DayText.shortTitle("one two, three four", max: 10) == "one two…")
    #expect(DayText.shortTitle("abcdefghijklmnopqrstuvwxyz", max: 10) == "abcdefghi…", "one long word is cut inside")
    #expect(DayText.clean(" a \u{A0} b ", max: 3) == "a b")
    #expect(DayText.clean("ab 😀", max: 4) == "ab", "never half a character, never a space at the end")
}

// MARK: - Sit with me

@Test func aSitChecksInHalfwayAndEndsKindly() {
    var d = DayData()
    let t0 = at(14, 0)
    let s = d.startSit(minutes: 25, label: "  Intro  ", now: t0)
    #expect(s.label == "Intro")
    #expect(s.endsAt == t0.addingTimeInterval(25 * 60))
    #expect(s.checkInTimes == [t0.addingTimeInterval(12.5 * 60)])
    let early = d.tickSit(now: t0.addingTimeInterval(5 * 60))
    #expect(early == nil)
    let half = d.tickSit(now: t0.addingTimeInterval(13 * 60))
    #expect(half == .checkInAsked)
    #expect(d.sit?.checkIn == .asked)
    let once = d.tickSit(now: t0.addingTimeInterval(13 * 60 + 1))
    #expect(once == nil, "asked once")
    d.answerSitCheckIn(.yes)
    #expect(d.sit?.checkIn == .yes)
    let end = d.tickSit(now: t0.addingTimeInterval(26 * 60))
    #expect(end == .ended)
    #expect(d.sit?.endReason == .time)
    #expect(d.sit?.endedAt == s.endsAt)
    #expect(d.sit?.minutesSpent == 25)
    // nobody answered "note it?" for half an hour → it goes quietly
    let waiting = d.tickSit(now: s.endsAt.addingTimeInterval(29 * 60))
    #expect(waiting == nil)
    let forgot = d.tickSit(now: s.endsAt.addingTimeInterval(31 * 60))
    #expect(forgot == .forgotten)
    #expect(d.sit == nil)
}

@Test func longSitsCheckInEveryFifteenMinutes() {
    var d = DayData()
    let t0 = at(9, 0)
    let s = d.startSit(minutes: 45, now: t0)
    #expect(s.checkInTimes == [t0.addingTimeInterval(15 * 60), t0.addingTimeInterval(30 * 60)])
    let short = d.startSit(minutes: 1, now: t0)
    #expect(short.checkInTimes.isEmpty, "never in the last minute")
}

@Test func stoppingASitCountsTheTimeSpent() {
    var d = DayData()
    let t0 = at(9, 0)
    d.startSit(minutes: 25, now: t0)
    d.endSit(.done, now: t0.addingTimeInterval(10 * 60))
    #expect(d.sit?.endReason == .done)
    #expect(d.sit?.minutesSpent == 10)
    #expect(d.sit?.leftLabel(at: t0.addingTimeInterval(10 * 60)) == "15 min left")
    d.saveSitNote("  Wrote the outline ", now: t0.addingTimeInterval(11 * 60))
    #expect(d.sit == nil)
    #expect(d.sitNotes.first?.note == "Wrote the outline")
    #expect(d.sitNotes.first?.minutes == 10)
    d.startSit(minutes: 10, now: t0)
    d.saveSitNote("   ")
    #expect(d.sit == nil)
    #expect(d.sitNotes.count == 1, "an empty note just clears")
}

@Test func sitLabels() {
    let t0 = at(9, 0)
    let s = SitSession(minutes: 25, startedAt: t0, endsAt: t0.addingTimeInterval(25 * 60))
    #expect(s.leftLabel(at: t0) == "25 min left")
    #expect(s.leftLabel(at: t0.addingTimeInterval(24 * 60 + 30)) == "under a minute left")
    #expect(s.leftLabel(at: t0.addingTimeInterval(26 * 60)) == "time’s up")
    #expect(s.fractionDone(at: t0.addingTimeInterval(12.5 * 60)) == 0.5)
}

// MARK: - The file

@Test func aWidgetCheckInGoesIntoTheFile() {
    let url = tempURL()
    let now = Date()
    DayFile.recordCheckIn(.green, at: now.addingTimeInterval(-90), url: url)
    let day = DayFile.recordCheckIn(.yellow, at: now.addingTimeInterval(-60), url: url)
    #expect(day?.state == .yellow)
    #expect(day?.checkins.count == 1, "within a minute: refined, like on Home")
    #expect(DayFile.load(from: url)?.state == .yellow)
    #expect(DayFile.load(from: url)?.tasks == DayData.starter.tasks, "a first check-in from the widget starts a starter day")
}

@Test func aDamagedDayIsPutAsideNotWrittenOver() throws {
    let url = tempURL()
    let broken = Data(#"{"v":2,"anchors":[{"id":"mine","title":"Morn"#.utf8)
    try broken.write(to: url)
    DayFile.recordCheckIn(.green, url: url)
    #expect(DayFile.load(from: url)?.state == .green)
    #expect(try Data(contentsOf: DayFile.asideURL(url)) == broken, "what was in it can still be looked at")
}

@MainActor
@Test func theAppPutsADamagedDayAsideToo() throws {
    let url = tempURL()
    try Data("not a day".utf8).write(to: url)
    let store = DayStore(day: nil, fileURL: url, chatURL: nil)
    #expect(store.day == .starter)
    store.addTask("Water the plant")
    #expect(DayFile.load(from: url)?.tasks.last?.title == "Water the plant")
    #expect(try String(contentsOf: DayFile.asideURL(url), encoding: .utf8) == "not a day")
}

@MainActor
@Test func aDayThatCantBeReadYetIsNeverReplacedByAnEmptyOne() throws {
    // iOS warms the app up before the first unlock: day.json is there, but closed.
    let url = tempURL()
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) // can't be read as a file
    let store = DayStore(day: nil, fileURL: url, chatURL: nil)
    store.checkIn(.green)
    #expect(DayFile.recordCheckIn(.green, url: url) == nil)
    var isFolder: ObjCBool = false
    #expect(FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue, "nothing was written")
    // Unlocked: the real day is there, and only now does anything save.
    try FileManager.default.removeItem(at: url)
    var real = DayData.starter
    real.addTask("Mine")
    DayFile.save(real, to: url)
    store.reloadFromDisk()
    #expect(store.day.tasks.last?.title == "Mine")
    store.addDump("a thought")
    #expect(DayFile.load(from: url)?.tasks.last?.title == "Mine")
}

// MARK: - The store

@MainActor
@Test func checkInUpdatesState() {
    let store = DayStore(persist: false)
    store.checkIn(.yellow, level: 0.55)
    #expect(store.day.state == .yellow)
    #expect(store.day.checkins.last?.level == 0.55)
    #expect(!store.isPersistent)
}

@MainActor
@Test func theStoreNeverOverwritesAWidgetsCheckIn() {
    let url = tempURL()
    let store = DayStore(day: .starter, fileURL: url, chatURL: nil)
    store.checkIn(.green, level: 0.1, at: Date().addingTimeInterval(-600))
    #expect(DayFile.load(from: url)?.checkins.count == 1)
    // the widget writes while the app is in the background…
    DayFile.recordCheckIn(.yellow, at: Date().addingTimeInterval(-300), url: url)
    // …and the app saves something else before it comes back
    store.addTask("Water the plant")
    #expect(store.day.checkins.map(\.state) == [.green, .yellow])
    #expect(store.day.state == .yellow)
    let disk = DayFile.load(from: url)
    #expect(disk?.checkins.count == 2)
    #expect(disk?.tasks.last?.title == "Water the plant")
}

@MainActor
@Test func theStoreReloadsWhenTheAppReturns() {
    let url = tempURL()
    let store = DayStore(day: .starter, fileURL: url, chatURL: nil)
    store.addTask("Something")
    DayFile.recordCheckIn(.red, at: Date().addingTimeInterval(-30), url: url)
    #expect(store.day.state == nil)
    store.reloadFromDisk()
    #expect(store.day.state == .red)
    #expect(store.day.tasks.contains { $0.title == "Something" })
}

@MainActor
@Test func reloadJoinsCheckInsAndMendsTheFile() {
    let url = tempURL()
    let store = DayStore(day: .starter, fileURL: url, chatURL: nil)
    store.checkIn(.green, level: 0.1, at: Date().addingTimeInterval(-900))
    // Another writer left a copy that lost the app's check-in but has one of
    // its own (a lost update): replacing wholesale would drop the green one.
    var other = DayData.starter
    other.recordCheckIn(.yellow, at: Date().addingTimeInterval(-300))
    DayFile.save(other, to: url)
    store.reloadFromDisk()
    #expect(store.day.checkins.map(\.state) == [.green, .yellow], "both kept, joined")
    #expect(store.day.state == .yellow, "the newer one is the state")
    #expect(DayFile.load(from: url)?.checkins.map(\.state) == [.green, .yellow], "and the file holds both again")
}

@MainActor
@Test func aCheckInTheAppRefinedNeverComesBack() {
    let url = tempURL()
    let store = DayStore(day: .starter, fileURL: url, chatURL: nil)
    let t = Date().addingTimeInterval(-600)
    store.checkIn(.green, level: 0.1, at: t)
    let old = DayFile.load(from: url)!
    store.checkIn(.yellow, level: 0.4, at: t.addingTimeInterval(30)) // within a minute: refines the green one
    #expect(store.day.checkins.map(\.state) == [.yellow])
    DayFile.save(old, to: url) // an old copy of the file turns up
    store.reloadFromDisk()
    #expect(store.day.checkins.map(\.state) == [.yellow])
    store.addTask("Water the plant")
    #expect(store.day.checkins.map(\.state) == [.yellow], "nor on the next save")
    #expect(DayFile.load(from: url)?.checkins.map(\.state) == [.yellow])
}

@Test func coordinatedWritesLoseNothing() {
    // Many writers at once (as the app and a widget can be): every check-in
    // lands, because each read-modify-write runs under the file coordinator.
    let url = tempURL()
    let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 24 * 3600).rounded(.down)) // the file keeps ms
    let n = 24
    DispatchQueue.concurrentPerform(iterations: n) { i in
        DayFile.recordCheckIn(i.isMultiple(of: 2) ? .green : .yellow, at: start.addingTimeInterval(TimeInterval(i * 120)),
                              url: url)
    }
    let day = DayFile.load(from: url)
    #expect(day?.checkins.count == n)
    #expect(day?.checkins.map(\.at) == (0..<n).map { start.addingTimeInterval(TimeInterval($0 * 120)) }, "in time order")
}

// MARK: - The end-of-sit notification

/// Records what the store asks of the notifications.
@MainActor
private final class FakeReminders: SitReminderScheduling {
    var answer: SitReminderState = .scheduled
    var scheduled: [(id: String, title: String, body: String)] = []
    var refreshed: [String] = []
    var cancels = 0
    /// Hold `schedule` (the permission question still open) until released.
    var hold = false
    private var waiting: CheckedContinuation<Void, Never>?

    func schedule(_ sit: SitSession, title: String, body: String,
                  stillWanted: @escaping @MainActor () -> Bool) async -> SitReminderState {
        scheduled.append((sit.id, title, body))
        if hold { await withCheckedContinuation { waiting = $0 } }
        return stillWanted() ? answer : .unknown
    }

    func refresh(_ sit: SitSession, title: String, body: String) async -> SitReminderState {
        refreshed.append(sit.id)
        return answer
    }

    func cancel() { cancels += 1 }

    var isWaiting: Bool { waiting != nil }
    func release() {
        waiting?.resume()
        waiting = nil
    }
}

@MainActor
@Test func aSitSetsItsEndNoticeAndTakesItBack() async {
    let fake = FakeReminders()
    let store = DayStore(day: .starter, fileURL: nil, chatURL: nil, reminders: fake)
    var pal = Appearance.Pal()
    pal.name = "Quark"
    store.pal = pal
    let s = store.startSit(minutes: 25, label: "Thesis intro")
    await store.reminderTask?.value
    #expect(fake.scheduled.map(\.id) == [s.id])
    #expect(fake.scheduled.first?.title == "Quark: nice.")
    #expect(fake.scheduled.first?.body.contains("Thesis") == false, "no task words on a locked screen")
    #expect(store.sitReminder == .scheduled)
    // Stopping early takes it back; so does putting the finished block away.
    store.endSit()
    #expect(fake.cancels == 2, "one for the block it replaced (none), one for the stop")
    #expect(store.sitReminder == .unknown)
    store.clearSit()
    #expect(fake.cancels == 3)
    store.startSit(minutes: 10)
    await store.reminderTask?.value
    store.endSit()
    store.saveSitNote("Wrote the outline")
    #expect(fake.cancels == 6)
}

@MainActor
@Test func withNotificationsOffTheSitSaysSo() async {
    let fake = FakeReminders()
    fake.answer = .off
    let store = DayStore(day: .starter, fileURL: nil, chatURL: nil, reminders: fake)
    store.startSit(minutes: 10)
    await store.reminderTask?.value
    #expect(store.sitReminder == .off)
    // The sit screen checks again (never asking): still off.
    store.refreshSitReminder()
    await store.reminderTask?.value
    #expect(fake.refreshed.count == 1)
    #expect(store.sitReminder == .off)
}

@MainActor
@Test func aSitStoppedWhilePalWasAskingGetsNoNotice() async {
    let fake = FakeReminders()
    fake.hold = true
    let store = DayStore(day: .starter, fileURL: nil, chatURL: nil, reminders: fake)
    store.startSit(minutes: 25)
    while !fake.isWaiting { await Task.yield() }
    store.refreshSitReminder()
    #expect(fake.refreshed.isEmpty, "no second request while the first is still asking")
    store.endSit()
    fake.release()
    await store.reminderTask?.value
    #expect(store.sitReminder == .unknown)
    #expect(fake.cancels == 2)
}

@MainActor
@Test func thePersistentStoreStartsFromTheFile() {
    let url = tempURL()
    var saved = DayData.starter
    saved.recordCheckIn(.green, at: Date().addingTimeInterval(-60))
    DayFile.save(saved, to: url)
    let store = DayStore(day: nil, fileURL: url, chatURL: nil)
    #expect(store.day.state == .green)
    #expect(store.isPersistent)
}

// MARK: - Pal's chat

@MainActor
@Test func theChatKeepsTheLastThirtyLines() {
    let chatURL = tempURL("pal-chat.json")
    let store = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    for i in 0..<35 { store.appendChat(PalChatLine(role: i.isMultiple(of: 2) ? .user : .pal, text: "line \(i)")) }
    #expect(store.chat.count == DayStore.chatKeep)
    #expect(store.chat.first?.text == "line 5")
    let again = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    #expect(again.chat.count == DayStore.chatKeep)
    again.clearChat()
    #expect(DayStore(day: .starter, fileURL: nil, chatURL: chatURL).chat.isEmpty)
}

/// Signing out with the real session: what the app does in `onSessionEnd`.
@MainActor
@Test func signingOutLeavesNothingOfTheChat() async throws {
    let chatURL = tempURL("pal-chat.json")
    let host = URL(string: "https://mock.neuropal.invalid")!
    let store = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    let session = AppSession(host: host, store: MemorySessionStore(StoredSession(host: AppSession.origin(host), token: "mock-token")),
                             makeAPI: { MockNeuroPalAPI(host: $0, latency: .zero) })
    session.onSessionEnd = { how in if how == .left { store.clearChat() } }
    await session.boot()
    store.chatBelongs(to: "ryx")
    store.appendChat(PalChatLine(role: .user, text: "I don’t want to be here anymore"))
    #expect(FileManager.default.fileExists(atPath: chatURL.path))
    let asked = store.chatPlace

    session.signOut()

    #expect(store.chat.isEmpty, "not in memory")
    #expect(!FileManager.default.fileExists(atPath: chatURL.path), "not on disk")
    #expect(DayStore(day: .starter, fileURL: nil, chatURL: chatURL).chat.isEmpty, "not after a fresh start")
    // Pal's answer was still on its way: it doesn't land in the next person's chat.
    let landed = store.appendChat(PalChatLine(role: .pal, text: "That sounds heavy."), at: asked)
    #expect(!landed && store.chat.isEmpty)
    let next = store.appendChat(PalChatLine(role: .user, text: "Hello"), at: store.chatPlace)
    #expect(next)
}

@MainActor
@Test func anotherAccountNeverSeesTheChat() {
    let chatURL = tempURL("pal-chat.json")
    let store = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    store.appendChat(PalChatLine(role: .user, text: "before signing in"))
    store.chatBelongs(to: "ryx")
    #expect(store.chat.count == 1, "a chat from before the first sign-in is theirs")
    // The app moved to another server with another account, without a sign-out.
    let again = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    again.chatBelongs(to: "ryx")
    #expect(again.chat.count == 1)
    again.chatDraft = "not sent yet"
    again.chatBelongs(to: "someone else")
    #expect(again.chat.isEmpty && again.chatDraft.isEmpty && !FileManager.default.fileExists(atPath: chatURL.path))
}

/// The server ended the session (it ran out, the password was changed
/// elsewhere): the talk is only on this device, so it waits for its person.
@MainActor
@Test func theChatWaitsWhenTheServerEndsTheSession() async {
    let chatURL = tempURL("pal-chat.json")
    let store = DayStore(day: .starter, fileURL: nil, chatURL: chatURL)
    store.opens(for: "ryx")
    store.appendChat(PalChatLine(role: .user, text: "Hello"))
    let again = DayStore(day: .starter, fileURL: nil, chatURL: chatURL) // (the app was closed meanwhile)
    again.opens(for: "ryx")
    #expect(again.chat.map(\.text) == ["Hello"])
    again.opens(for: "mina")
    #expect(again.chat.isEmpty && !FileManager.default.fileExists(atPath: chatURL.path))
}

/// Deleting the account with the real session: what the app does in
/// `onSessionEnd` and `onAccountDeleted`.
@MainActor
@Test func deletingTheAccountLeavesNothingOfTheDay() async throws {
    let (dayURL, chatURL) = (tempURL(), tempURL("pal-chat.json"))
    let host = URL(string: "https://mock.neuropal.invalid")!
    let store = DayStore(day: .starter, fileURL: dayURL, chatURL: chatURL)
    let keys = MemorySessionStore(StoredSession(host: AppSession.origin(host), token: "mock-token"))
    let session = AppSession(host: host, store: keys, makeAPI: { MockNeuroPalAPI(host: $0, latency: .zero) })
    var ends: [String] = []
    session.onSessionEnd = { how in ends.append(how == .left ? "session" : "refused"); store.clearChat() }
    session.onAccountDeleted = { ends.append("account"); store.startOver() }
    await session.boot()
    store.checkIn(.red)
    store.addDump("Something private")
    store.appendChat(PalChatLine(role: .user, text: "Hello"))
    try Data("{".utf8).write(to: DayFile.asideURL(dayURL))
    let asked = store.chatPlace

    await #expect(throws: APIError.forbidden("the password is not right")) { try await session.deleteAccount(password: "wrong-password") }
    #expect(session.phase == .signedIn && ends.isEmpty && store.day.dump.count == 1, "nothing has changed")

    try await session.deleteAccount(password: "right")

    #expect(session.phase == .signedOut && ends == ["session", "account"])
    #expect(keys.load(host: host) == nil)
    #expect(store.day == .starter && DayFile.load(from: dayURL) == .starter)
    #expect(!FileManager.default.fileExists(atPath: DayFile.asideURL(dayURL).path))
    #expect(!FileManager.default.fileExists(atPath: chatURL.path))
    #expect(!store.appendChat(PalChatLine(role: .pal, text: "late"), at: asked))
}

#if !os(Linux)
@MainActor
@Test func theChatStaysOutOfBackupsTheDayDoesNot() throws {
    let (dayURL, chatURL) = (tempURL(), tempURL("pal-chat.json"))
    let store = DayStore(day: .starter, fileURL: dayURL, chatURL: chatURL)
    for i in 0..<2 { // the second write makes a new file
        store.appendChat(PalChatLine(role: .user, text: "line \(i)"))
        store.addTask("task \(i)")
        func excluded(_ url: URL) throws -> Bool? {
            try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        #expect(try excluded(chatURL) == true)
        #expect(try excluded(dayURL) != true, "the day's second copy")
    }
}
#endif

@MainActor
@Test func theStoreRunsTheMinimumDayAnchorsAndDump() throws {
    let store = DayStore(persist: false)
    #expect(store.addTask("Four"))
    #expect(store.addTask("Five"))
    #expect(!store.addTask("Six"))
    let call = try #require(store.saveAnchor(AnchorDraft(title: "Call mum", hour: 18), rings: false))
    #expect(!store.day.rings(call.id) && store.day.rings("a1"))
    store.setAnchor(call.id, status: .skipped)
    #expect(store.day.status(of: call) == .skipped)
    let item = try #require(store.addDump("idea"))
    #expect(store.removeDump(item.id) == item)
    let sit = store.startSit(minutes: 10, label: "Email")
    #expect(store.day.sit?.id == sit.id)
    store.endSit()
    #expect(store.day.sit?.endReason == .done)
    store.clearSit()
    #expect(store.day.sit == nil)
}
