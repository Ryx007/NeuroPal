import Foundation
import NPCore

// The day's rules as pure functions on DayData. DayStore (the app) and DayFile
// (the widgets) both use them, so a check-in behaves the same wherever it is
// made. Every change carries the stamps docs/DAY-SYNC.md §8 asks for.

public extension DayData {
    /// History entries kept (the newest).
    static let checkinCap = 200
    /// A check-in within a minute of the last one refines it: one check-in is
    /// one settled feeling, not every step of the slider.
    static let checkinMergeWindow: TimeInterval = 60
    /// The minimum day holds 3 to 5 things; adding stops at 5.
    static let taskCap = 5
    /// Brain-dump lines kept (the newest), like the server.
    static let dumpCap = 1000
    /// Deleted items remembered per section (the newest), like the server: a
    /// device that keeps fewer than it can delete between two syncs brings
    /// the rest back.
    static let goneCap = 3000
    /// Sit notes kept.
    static let sitNotesCap = 30
    /// An unanswered "Want to note what you did?" goes away after this.
    static let sitForgetAfter: TimeInterval = 30 * 60

    // MARK: Check-ins

    /// Where the slider rests (nil before the first check-in).
    var sliderLevel: Double? { NervousState.sliderLevel(state: state, level: level) }

    /// A check-in: the state, its exact level and a history entry together.
    /// - Older than the newest one (a widget tap the app hears about later):
    ///   it joins the history in time order and the current state stays.
    /// - Within a minute of the newest one it replaces it.
    /// - Never in the future.
    @discardableResult
    mutating func recordCheckIn(_ mood: NervousState, level: Double? = nil, at: Date = Date(), now: Date = Date()) -> CheckIn {
        let entry = CheckIn(at: min(at, now), state: mood, level: level)
        record(entry)
        return entry
    }

    internal mutating func record(_ entry: CheckIn) {
        if let last = checkins.last, entry.stamp < last.stamp {
            checkins.removeAll { $0.stamp == entry.stamp }
            checkins.insert(entry, at: checkins.firstIndex { $0.stamp > entry.stamp } ?? checkins.count)
        } else {
            state = entry.state
            level = entry.level
            if let last = checkins.last, entry.at.timeIntervalSince(last.at) < DayData.checkinMergeWindow { checkins.removeLast() }
            checkins.append(entry)
        }
        capCheckins()
    }

    /// Check-ins in `other` (day.json as a widget left it) that this copy has
    /// never seen: not here, and not among `known`, the ones it read or wrote
    /// before (so one it refined away stays gone). Returns how many joined.
    @discardableResult
    internal mutating func mergeCheckins(from other: DayData, known: Set<Stamp>) -> Int {
        let mine = Set(checkins.map(\.stamp))
        let theirs = other.checkins.filter { !known.contains($0.stamp) && !mine.contains($0.stamp) }
        theirs.sorted { $0.stamp < $1.stamp }.forEach { record($0) }
        return theirs.count
    }

    internal mutating func setCheckins(_ list: [CheckIn]) {
        var seen = Set<Stamp>()
        checkins = list.sorted { $0.stamp < $1.stamp }.filter { seen.insert($0.stamp).inserted }
        capCheckins()
    }

    private mutating func capCheckins() {
        if checkins.count > DayData.checkinCap { checkins.removeFirst(checkins.count - DayData.checkinCap) }
    }

    /// How the person is, as far as anyone knows: the last check-in, while it
    /// still says something (from today, or a few hours old). Home asks again
    /// after that, and yesterday evening doesn't colour this morning.
    func currentCheckIn(now: Date = Date(), calendar: Calendar = .current) -> CheckIn? {
        checkins.last.flatMap { calendar.isDate($0.at, inSameDayAs: now) || now.timeIntervalSince($0.at) < 6 * 3600 ? $0 : nil }
    }

    /// Since when it has been like that: the first check-in of the same state in a row.
    func stateSince(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let last = currentCheckIn(now: now, calendar: calendar) else { return nil }
        return checkins.reversed().prefix { $0.state == last.state && now.timeIntervalSince($0.at) < 24 * 3600 }.last?.at ?? last.at
    }

    /// One day's check-ins, oldest first.
    func checkins(on date: Date, calendar: Calendar = .current) -> [CheckIn] {
        checkins.filter { calendar.isDate($0.at, inSameDayAs: date) }
    }

    // MARK: The minimum day

    func isDone(_ task: DayTask, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        task.doneOn == DayName.of(now, zone: calendar.timeZone)
    }

    /// Today's things still open, in order.
    func openTasks(now: Date = Date(), calendar: Calendar = .current) -> [DayTask] {
        let today = DayName.of(now, zone: calendar.timeZone)
        return tasks.filter { $0.doneOn != today }
    }

    var canAddTask: Bool { tasks.count < DayData.taskCap }

    /// Adds a task at the end. nil when it is empty or the day has five.
    @discardableResult
    mutating func addTask(_ title: String, now: Date = Date()) -> DayTask? {
        let t = DayText.clean(title, max: DayTask.titleMax)
        guard !t.isEmpty, canAddTask else { return nil }
        // Tasks are in the order they were made: a new one goes last even
        // when this phone's clock is behind the one another was made on.
        let made = tasks.reduce(Stamp(now)) { Stamp.later($0.date, than: $1.createdAt) }
        let task = DayTask(title: t, createdAt: made)
        tasks.append(task)
        return task
    }

    mutating func renameTask(_ id: String, to title: String, now: Date = Date()) {
        let t = DayText.clean(title, max: DayTask.titleMax)
        guard !t.isEmpty, let i = tasks.firstIndex(where: { $0.id == id }), tasks[i].title != t else { return }
        tasks[i].title = t
        tasks[i].updatedAt = .later(now, than: tasks[i].updatedAt)
    }

    /// Ticks for today, or takes the tick back.
    mutating func setTask(_ id: String, done: Bool, now: Date = Date(), calendar: Calendar = .current) {
        guard let i = tasks.firstIndex(where: { $0.id == id }), isDone(tasks[i], now: now, calendar: calendar) != done else { return }
        tasks[i].doneOn = done ? DayName.of(now, zone: calendar.timeZone) : nil
        tasks[i].tickAt = .later(now, than: tasks[i].tickAt)
    }

    mutating func toggleTask(_ id: String, now: Date = Date(), calendar: Calendar = .current) {
        guard let t = tasks.first(where: { $0.id == id }) else { return }
        setTask(id, done: !isDone(t, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    /// Deletes a task and returns it as it was, for Undo.
    @discardableResult
    mutating func removeTask(_ id: String, now: Date = Date()) -> DayTask? {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return nil }
        let t = tasks.remove(at: i)
        gone.tasks.append(Tombstone(id: id, createdAt: t.createdAt, updatedAt: t.updatedAt, deletedAt: .later(now, than: t.updatedAt)))
        DayData.cap(&gone.tasks)
        return t
    }

    /// Undo: the task comes back as an edit made now, so it wins over its own
    /// deletion on every device (§5).
    mutating func restoreTask(_ task: DayTask, now: Date = Date()) {
        guard !tasks.contains(where: { $0.id == task.id }) else { return }
        var t = task
        let tomb = gone.tasks.first { $0.id == t.id }
        t.updatedAt = .later(now, than: t.updatedAt, tomb?.updatedAt, tomb?.deletedAt)
        gone.tasks.removeAll { $0.id == t.id }
        tasks.append(t)
        sortTasks()
    }

    // MARK: Anchors

    /// How an anchor stands today. (Skipping stays on this device: the
    /// contract has no field for it.)
    func status(of a: DayAnchor, now: Date = Date(), calendar: Calendar = .current) -> DayAnchor.Status {
        let today = DayName.of(now, zone: calendar.timeZone)
        return a.doneOn == today ? .done : skips[a.id] == today ? .skipped : .upcoming
    }

    /// Adds an anchor (`id` nil) or changes one. nil when the title is empty.
    /// A tick stays as it is; fields this app doesn't use stay too.
    @discardableResult
    mutating func saveAnchor(_ draft: AnchorDraft, id: String? = nil, now: Date = Date()) -> DayAnchor? {
        let title = DayText.clean(draft.title, max: DayAnchor.titleMax)
        guard !title.isEmpty else { return nil }
        let i = id.flatMap { id in anchors.firstIndex { $0.id == id } }
        if id != nil && i == nil { return nil } // deleted on another device meanwhile
        var a = i.map { anchors[$0] } ?? DayAnchor(title: title, hour: 0, minute: 0, createdAt: Stamp(now))
        let before = a
        a.title = title
        a.subtitle = DayText.clean(draft.subtitle, max: DayAnchor.subtitleMax)
        a.hour = min(23, max(0, draft.hour))
        a.minute = min(59, max(0, draft.minute))
        a.flexMinutes = min(DayAnchor.flexMax, max(0, draft.flexMinutes))
        if i == nil || draft.category != before.kind.id {
            let kind = AnchorCategory.of(draft.category, icon: nil)
            a.category = kind.id
            a.extra["icon"] = .string(kind.icon)
        }
        guard let i else {
            anchors.append(a)
            sortAnchors()
            return a
        }
        guard a != before else { return a }
        a.updatedAt = .later(now, than: before.updatedAt)
        anchors[i] = a
        sortAnchors()
        return a
    }

    mutating func setAnchor(_ id: String, status: DayAnchor.Status, now: Date = Date(), calendar: Calendar = .current) {
        guard let i = anchors.firstIndex(where: { $0.id == id }) else { return }
        let today = DayName.of(now, zone: calendar.timeZone)
        skips = skips.filter { $0.value == today && $0.key != id }
        if status == .skipped { skips[id] = today }
        guard (anchors[i].doneOn == today) != (status == .done) else { return }
        anchors[i].doneOn = status == .done ? today : nil
        anchors[i].tickAt = .later(now, than: anchors[i].tickAt)
    }

    @discardableResult
    mutating func removeAnchor(_ id: String, now: Date = Date()) -> DayAnchor? {
        guard let i = anchors.firstIndex(where: { $0.id == id }) else { return nil }
        let a = anchors.remove(at: i)
        gone.anchors.append(Tombstone(id: id, createdAt: a.createdAt, updatedAt: a.updatedAt, deletedAt: .later(now, than: a.updatedAt)))
        DayData.cap(&gone.anchors)
        return a
    }

    mutating func restoreAnchor(_ anchor: DayAnchor, now: Date = Date()) {
        guard !anchors.contains(where: { $0.id == anchor.id }) else { return }
        var a = anchor
        let tomb = gone.anchors.first { $0.id == a.id }
        a.updatedAt = .later(now, than: a.updatedAt, tomb?.updatedAt, tomb?.deletedAt)
        gone.anchors.removeAll { $0.id == a.id }
        anchors.append(a)
        sortAnchors()
    }

    /// Whether an anchor rings on this device.
    func rings(_ id: String) -> Bool { !silent.contains(id) }

    mutating func setRings(_ id: String, _ on: Bool) {
        if on { silent.remove(id) } else { silent.insert(id) }
    }

    /// The next anchor still to come: not done, not skipped, and its window
    /// hasn't closed. A missed one just drops out: no "overdue", no shame.
    func nextAnchor(now: Date = Date(), calendar: Calendar = .current) -> DayAnchor? {
        let minute = DayData.minuteOfDay(now, calendar: calendar)
        return anchors.first { status(of: $0, now: now, calendar: calendar) == .upcoming && $0.minuteOfDay + $0.flex >= minute }
    }

    /// The ones after it (the widget's medium size).
    func anchorsAfterNext(now: Date = Date(), calendar: Calendar = .current, limit: Int = 2) -> [DayAnchor] {
        guard let next = nextAnchor(now: now, calendar: calendar) else { return [] }
        return Array(anchors.filter { status(of: $0, now: now, calendar: calendar) == .upcoming && $0.minuteOfDay > next.minuteOfDay }
            .prefix(limit))
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Minutes from `now` to the anchor's time today (negative once it has started).
    static func minutesUntil(_ anchor: DayAnchor, now: Date = Date(), calendar: Calendar = .current) -> Int {
        anchor.minuteOfDay - minuteOfDay(now, calendar: calendar)
    }

    /// The anchor's time today as a Date.
    static func date(of anchor: DayAnchor, on day: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: anchor.hour, minute: anchor.minute, second: 0, of: day) ?? day
    }

    // MARK: Brain dump

    /// Adds a line at the top. nil when it is empty.
    @discardableResult
    mutating func addDump(_ text: String, now: Date = Date()) -> DumpItem? {
        let t = DayText.clean(text, max: DumpItem.textMax)
        guard !t.isEmpty else { return nil }
        let item = DumpItem(text: t, at: now)
        dump.append(item)
        sortDump()
        return item
    }

    @discardableResult
    mutating func removeDump(_ id: String, now: Date = Date()) -> DumpItem? {
        guard let i = dump.firstIndex(where: { $0.id == id }) else { return nil }
        let item = dump.remove(at: i)
        let t = Stamp(now)
        gone.dump.append(Tombstone(id: id, createdAt: t, updatedAt: t, deletedAt: t))
        DayData.cap(&gone.dump)
        return item
    }

    /// Undo: the text comes back where it was, under a new id (a dump line's
    /// deletion is final, §5).
    mutating func restoreDump(_ item: DumpItem) {
        dump.append(DumpItem(id: DayText.freshID("d"), text: item.text, stamp: item.stamp))
        sortDump()
    }

    enum DumpMove: Equatable, Sendable {
        /// The line is a task now.
        case moved
        /// The start of it is a task; the line was too long to fit and stays.
        case kept
        /// The minimum day already holds five things.
        case full
    }

    /// Moves a dump line to the minimum day. A line longer than a title
    /// allows keeps its place in the dump, so its end is never lost.
    mutating func moveDumpToTasks(_ id: String, now: Date = Date()) -> DumpMove {
        guard let item = dump.first(where: { $0.id == id }) else { return .moved }
        guard addTask(DayText.shortTitle(item.text, max: DayTask.titleMax), now: now) != nil else { return .full }
        guard item.text.utf16.count <= DayTask.titleMax else { return .kept }
        removeDump(id, now: now)
        return .moved
    }

    // MARK: Order and caps (the server's, §5 and §6)

    internal mutating func sortAnchors() {
        anchors.sort { ($0.minuteOfDay, $0.id) < ($1.minuteOfDay, $1.id) }
    }

    internal mutating func sortTasks() {
        tasks.sort { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    internal mutating func sortDump() {
        dump.sort { $0.stamp != $1.stamp ? $0.stamp > $1.stamp : $0.id < $1.id }
        if dump.count > DayData.dumpCap { dump.removeLast(dump.count - DayData.dumpCap) }
    }

    internal static func cap(_ gone: inout [Tombstone]) {
        guard gone.count > goneCap else { return }
        gone = Array(gone.sorted { ($0.deletedAt, $0.id) > ($1.deletedAt, $1.id) }.prefix(goneCap))
    }

    // MARK: Sit with me

    /// Starts a new block (any running one is replaced).
    @discardableResult
    mutating func startSit(minutes: Int, label: String = "", taskID: String? = nil, anchorID: String? = nil,
                           now: Date = Date()) -> SitSession {
        let m = max(1, min(240, minutes))
        let s = SitSession(minutes: m, label: DayText.clean(label, max: 120), taskID: taskID, anchorID: anchorID,
                           startedAt: now, endsAt: now.addingTimeInterval(TimeInterval(m * 60)))
        sit = s
        return s
    }

    /// "Still going" / "Not really, keep going" (yes/no) to the current check-in.
    mutating func answerSitCheckIn(_ answer: SitSession.CheckIn) {
        guard sit?.isRunning == true else { return }
        sit?.checkIn = answer
    }

    /// Ends the block: the user said they're done or stopped (`.done`), or
    /// the time ran out (`.time`, ending at `endsAt`).
    mutating func endSit(_ reason: SitSession.EndReason, now: Date = Date()) {
        guard var s = sit, s.isRunning else { return }
        s.endReason = reason
        s.endedAt = reason == .time ? s.endsAt : min(now, s.endsAt)
        s.checkIn = s.checkIn == .asked ? nil : s.checkIn
        sit = s
    }

    /// The block is over without a note.
    mutating func clearSit() { sit = nil }

    /// Saves a note about the finished block (an empty note just clears it).
    mutating func saveSitNote(_ note: String, now: Date = Date()) {
        guard let s = sit else { return }
        let n = DayText.clean(note, max: 500)
        if !n.isEmpty {
            sitNotes.insert(SitNote(minutes: s.minutesSpent, label: s.label, note: n, at: now), at: 0)
            if sitNotes.count > DayData.sitNotesCap { sitNotes.removeLast(sitNotes.count - DayData.sitNotesCap) }
        }
        sit = nil
    }

    /// One tick of the block's clock: asks a check-in when one is due, ends
    /// the block when the time is up, and forgets an end prompt nobody
    /// answered for half an hour. Returns what happened, if anything.
    mutating func tickSit(now: Date = Date()) -> SitEvent? {
        guard var s = sit else { return nil }
        if let ended = s.endedAt {
            if now.timeIntervalSince(ended) > DayData.sitForgetAfter {
                sit = nil
                return .forgotten
            }
            return nil
        }
        if now >= s.endsAt {
            endSit(.time, now: now)
            return .ended
        }
        let due = s.checkInTimes.filter { $0 <= now }.count
        if due > s.checkInsAsked {
            s.checkInsAsked = due
            s.checkIn = .asked
            sit = s
            return .checkInAsked
        }
        return nil
    }
}

/// What a tick of the "Sit with me" clock did.
public enum SitEvent: Sendable, Equatable {
    case checkInAsked
    case ended
    case forgotten
}
