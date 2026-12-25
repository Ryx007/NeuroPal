import Foundation
import NPCore
import NPTokens

// day.json: how the day is written, and read back. Reading never throws the
// day away: a malformed part is dropped, the rest stays, and only a file that
// isn't a JSON object at all counts as damaged (DayFile puts it aside).
//
// Version 2 is the shape of docs/DAY-SYNC.md, plus what belongs to this
// device. Version 1 (no "v") is from before day sync; `migrate` below turns it
// into 2 and loses nothing of the person's.
extension DayData: Codable {
    static let saveVersion = 2

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let json = try c.decode(JSONValue.self)
        guard let o = json.objectValue else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "not a day")
        }
        self.init(save: o, now: Date(), calendar: .current)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(save)
    }

    var save: JSONValue {
        var o: [String: JSONValue] = [
            "v": .number(Double(Self.saveVersion)),
            "checkins": .array(checkins.map(\.json)),
            "anchors": .array(anchors.map(\.json) + gone.anchors.map(\.json)),
            "tasks": .array(tasks.map(\.json) + gone.tasks.map(\.json)),
            "dump": .array(dump.map(\.json) + gone.dump.map(\.dumpJSON)),
            "skips": .object(skips.mapValues { .string($0) }),
            "silent": .array(silent.sorted().map { .string($0) }),
        ]
        if let state { o["state"] = .string(state.rawValue) }
        if let level { o["level"] = .number(level) }
        if let sit { o["sit"] = Self.json(sit) }
        if !sitNotes.isEmpty { o["sitNotes"] = Self.json(sitNotes) }
        if let owner = sync.owner { o["owner"] = .string(owner) }
        if let gen = sync.gen { o["gen"] = .number(Double(gen)) }
        if let at = sync.at { o["syncedAt"] = .string(at.iso) }
        return .object(o)
    }

    init(save o: [String: JSONValue], now: Date, calendar: Calendar) {
        self.init()
        state = o["state"]?.stringValue.flatMap(NervousState.init(rawValue:))
        level = state == nil ? nil : DayText.level(o["level"]?.doubleValue)
        setCheckins((o["checkins"]?.arrayValue ?? []).compactMap(CheckIn.init(json:)))
        sit = o["sit"].flatMap { Self.value(SitSession.self, $0) }
        sitNotes = Array((o["sitNotes"]?.arrayValue ?? []).compactMap { Self.value(SitNote.self, $0) }.prefix(Self.sitNotesCap))
        guard let v = o["v"]?.doubleValue, v >= 2 else {
            migrate(o, now: now, calendar: calendar)
            return
        }
        setAnchors((o["anchors"]?.arrayValue ?? []).compactMap { Arrived($0, DayAnchor.init(live:id:createdAt:updatedAt:)) })
        if let list = o["tasks"]?.arrayValue {
            setTasks(list.compactMap { Arrived($0, DayTask.init(live:id:createdAt:updatedAt:)) })
        } else {
            tasks = Self.starter.tasks
        }
        setDump(o["dump"]?.arrayValue ?? [])
        skips = (o["skips"]?.objectValue ?? [:]).compactMapValues { DayName.checked($0.stringValue) }
        silent = Set((o["silent"]?.arrayValue ?? []).compactMap(\.stringValue))
        sync = SyncMark(owner: o["owner"]?.stringValue, gen: o["gen"]?.intValue,
                        at: o["syncedAt"]?.stringValue.flatMap(Stamp.init(iso:)))
    }

    private static func json<T: Encodable>(_ value: T) -> JSONValue {
        (try? JSONEncoder.neuropal.encode(value)).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } ?? .null
    }

    private static func value<T: Decodable>(_ type: T.Type, _ json: JSONValue) -> T? {
        (try? JSONEncoder().encode(json)).flatMap { try? JSONDecoder.neuropal.decode(T.self, from: $0) }
    }

    // MARK: - From before day sync

    /// Items had no stamps, tasks were `{id, title, done}`, anchors
    /// `{id, title, subtitle, hour, minute, flexMinutes, category, status}`
    /// with eight kinds, ticks belonged to the file's `dayStamp`, and the
    /// first builds kept the dump as plain strings.
    ///
    /// - A list nobody ever touched is still the app's own example: it
    ///   becomes today's (the starters every client shares; no anchors), so
    ///   an account doesn't get two sets of examples.
    /// - Any other list is the person's and stays whole and in order, the
    ///   examples they kept included. An example they rewrote gets an id of
    ///   its own, made from its words: "t1" means something else on their iPad.
    private mutating func migrate(_ o: [String: JSONValue], now: Date, calendar: Calendar) {
        let today = DayName.of(now, zone: calendar.timeZone)
        // The old name of the day followed the phone's own calendar.
        let own = calendar.dateComponents([.year, .month, .day], from: now)
        let named = String(format: "%04d-%02d-%02d", own.year ?? 0, own.month ?? 0, own.day ?? 0)
        let stamp = o["dayStamp"]?.stringValue
        let ticksCount = stamp == nil || stamp == today || stamp == named
        let tick = Stamp(now)
        var next = tick.ms
        func following() -> Stamp {
            defer { next += 1 }
            return Stamp(ms: next)
        }
        func itsID(_ item: JSONValue, _ prefix: String, _ words: String, examples: [String: JSONValue]) -> String {
            guard let id = DayText.id(item["id"]) else { return "\(prefix)-\(Tokens.titleHash(words))" }
            guard let example = examples[id], !Self.untouched(item, example) else { return id }
            return "\(id)-\(Tokens.titleHash(words))"
        }
        var longTitles: [String] = []

        if let list = o["tasks"]?.arrayValue, !Self.isExample(list, Self.oldTasks) {
            tasks = list.compactMap { item in
                let words = PalLogic.collapseWhitespace(item["title"]?.stringValue ?? "")
                guard !words.isEmpty else { return nil }
                if words.utf16.count > DayTask.titleMax { longTitles.append(words) }
                let done = item["done"]?.boolValue == true && ticksCount
                return DayTask(id: itsID(item, "t", words, examples: Self.oldTasks),
                               title: DayText.shortTitle(words, max: DayTask.titleMax), createdAt: following(),
                               doneOn: done ? today : nil, tickAt: done ? tick : nil)
            }
        } else {
            tasks = Self.starter.tasks
        }

        if let list = o["anchors"]?.arrayValue, !Self.isExample(list, Self.oldAnchors) {
            anchors = list.compactMap { item in
                let title = DayText.clean(item["title"]?.stringValue ?? "", max: DayAnchor.titleMax)
                guard !title.isEmpty else { return nil }
                let id = itsID(item, "a", title, examples: Self.oldAnchors)
                let (category, icon) = Self.oldKinds[item["category"]?.stringValue ?? ""] ?? ("other", "flag")
                let status = ticksCount ? item["status"]?.stringValue : nil
                if status == "skipped" { skips[id] = today }
                return DayAnchor(id: id, title: title,
                                 subtitle: DayText.clean(item["subtitle"]?.stringValue ?? "", max: DayAnchor.subtitleMax),
                                 hour: DayText.whole(item["hour"], 0...23) ?? 9, minute: DayText.whole(item["minute"], 0...59) ?? 0,
                                 flexMinutes: DayText.whole(item["flexMinutes"], 0...DayAnchor.flexMax) ?? DayAnchor.defaultFlex,
                                 category: category, createdAt: following(), doneOn: status == "done" ? today : nil,
                                 tickAt: status == "done" ? tick : nil, extra: ["icon": .string(icon)])
            }
            sortAnchors()
        }

        dump = (o["dump"]?.arrayValue ?? []).enumerated().compactMap { i, item in
            let text = DayText.clean(item.stringValue ?? item["text"]?.stringValue ?? "", max: DumpItem.textMax)
            guard !text.isEmpty else { return nil }
            return DumpItem(id: DayText.id(item["id"]) ?? "d-\(i)-\(Tokens.titleHash(text))", text: text,
                            stamp: item["at"]?.stringValue.flatMap(Stamp.init(iso:)) ?? Stamp(ms: tick.ms - Int64(i)))
        }
        // A task could be longer than the contract's title: its whole text
        // stays in the brain dump.
        for words in longTitles { dump.append(DumpItem(id: "d-\(Tokens.titleHash(words))", text: words, stamp: tick)) }
        sortDump()
    }

    private static let oldTasks: [String: JSONValue] = [
        "t1": ["title": "Take meds with breakfast"],
        "t2": ["title": "Read one section of the CPI paper"],
        "t3": ["title": "Reply to one email"],
    ]
    private static let oldAnchors: [String: JSONValue] = [
        "a1": ["title": "Morning meds", "subtitle": "With water", "hour": 8, "minute": 30, "flexMinutes": 15, "category": "medication"],
        "a2": ["title": "Deep work block", "subtitle": "Phone in the other room", "hour": 10, "minute": 0, "flexMinutes": 30, "category": "focus"],
        "a3": ["title": "Lunch + walk", "hour": 13, "minute": 0, "flexMinutes": 30, "category": "meal"],
        "a4": ["title": "Wind down", "hour": 21, "minute": 30, "flexMinutes": 30, "category": "wind-down"],
    ]
    /// The old kinds → the contract's, with the icon that keeps what they meant.
    private static let oldKinds: [String: (String, String)] = [
        "medication": ("medication", "medication"), "meal": ("break", "restaurant"), "rest": ("break", "free-breakfast"),
        "focus": ("study", "school"), "movement": ("move", "directions-walk"), "social": ("other", "groups"),
        "wind-down": ("other", "bedtime"),
    ]

    private static func untouched(_ item: JSONValue, _ example: JSONValue) -> Bool {
        (example.objectValue ?? [:]).allSatisfy { item[$0.key] == $0.value }
            && (example["subtitle"] != nil || (item["subtitle"]?.stringValue ?? "").isEmpty)
    }

    /// All the examples, as they came, and none of them ticked or skipped.
    private static func isExample(_ list: [JSONValue], _ examples: [String: JSONValue]) -> Bool {
        list.count == examples.count && list.allSatisfy { item in
            guard let example = item["id"]?.stringValue.flatMap({ examples[$0] }) else { return false }
            return untouched(item, example) && item["done"]?.boolValue != true
                && ["upcoming", nil].contains(item["status"]?.stringValue)
        }
    }
}
