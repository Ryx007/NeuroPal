import Foundation
@_exported import NPCore
import NPTokens

// The things a day is made of, in the shape docs/DAY-SYNC.md §4 gives them:
// check-ins, timed anchors, the minimum day's tasks, brain-dump lines, and
// what stays of a deleted one.
//
// "Done" is never stored: it is `doneOn == today`, so tomorrow a tick simply
// stops counting and nothing has to be reset at midnight. Fields this app has
// no use for (an Expo anchor's place, a field added next year) are kept in
// `extra` and sent back unchanged, so an edit here never erases another
// client's data.

// MARK: - Check-in

/// One check-in: how someone was, and when. `at` is its identity.
public struct CheckIn: Hashable, Sendable, Identifiable {
    public let stamp: Stamp
    public let state: NervousState
    /// 0…1 on the slider (nil for a check-in from a button or a widget).
    public let level: Double?

    public init(at: Date, state: NervousState, level: Double? = nil) {
        self.init(stamp: Stamp(at), state: state, level: level)
    }

    init(stamp: Stamp, state: NervousState, level: Double?) {
        self.stamp = stamp
        self.state = state
        self.level = DayText.level(level)
    }

    public var id: Int64 { stamp.ms }
    public var at: Date { stamp.date }

    init?(json: JSONValue) {
        guard let state = json["state"]?.stringValue.flatMap(NervousState.init(rawValue:)),
              let stamp = json["at"]?.stringValue.flatMap(Stamp.init(iso:)) else { return nil }
        self.init(stamp: stamp, state: state, level: json["level"]?.doubleValue)
    }

    var json: JSONValue {
        ["at": .string(stamp.iso), "state": .string(state.rawValue), "level": level.map { .number($0) } ?? .null]
    }
}

// MARK: - Anchor

/// A timed anchor in the day (medication, a break, an appointment).
public struct DayAnchor: Hashable, Sendable, Identifiable {
    /// How an anchor stands today.
    public enum Status: String, Sendable { case upcoming, done, skipped }

    public let id: String
    public var title: String
    /// "" when there is none.
    public var subtitle: String
    public var hour: Int
    public var minute: Int
    /// The window either side of the time, in minutes. nil: whoever made it has no windows.
    public var flexMinutes: Int?
    /// One of `AnchorCategory.all`. nil: whoever made it has no kinds (see `kind`).
    public var category: String?
    public var createdAt: Stamp
    public var updatedAt: Stamp
    /// The day it was ticked on.
    public var doneOn: String?
    public var tickAt: Stamp?
    public var extra: [String: JSONValue]

    public init(id: String = DayText.freshID("a"), title: String, subtitle: String = "", hour: Int, minute: Int,
                flexMinutes: Int? = DayAnchor.defaultFlex, category: String? = nil, createdAt: Stamp = Stamp(Date()),
                updatedAt: Stamp? = nil, doneOn: String? = nil, tickAt: Stamp? = nil, extra: [String: JSONValue] = [:]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.hour = hour
        self.minute = minute
        self.flexMinutes = flexMinutes
        self.category = category
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.doneOn = doneOn
        self.tickAt = tickAt
        self.extra = extra
    }

    public static let titleMax = 120
    public static let subtitleMax = 200
    public static let defaultFlex = 30
    public static let flexMax = 120
    /// Windows the form offers, in minutes (0 = exactly on time).
    public static let flexChoices = [0, 10, 15, 30, 45, 60, 90, 120]

    /// Minutes after midnight.
    public var minuteOfDay: Int { hour * 60 + minute }
    /// The window that counts (the usual one when none was set).
    public var flex: Int { flexMinutes ?? Self.defaultFlex }
    /// "08:30"
    public var clock: String { String(format: "%02d:%02d", hour, minute) }
    public var kind: AnchorCategory { AnchorCategory.of(category, icon: extra["icon"]?.stringValue) }

    static let fields: Set<String> = ["id", "title", "subtitle", "time", "flexMinutes", "category", "createdAt",
                                      "updatedAt", "deletedAt", "doneOn", "tickAt"]

    init?(live o: [String: JSONValue], id: String, createdAt: Stamp, updatedAt: Stamp) {
        let title = DayText.clean(o["title"]?.stringValue ?? "", max: Self.titleMax)
        guard !title.isEmpty else { return nil }
        self.init(id: id, title: title, subtitle: DayText.clean(o["subtitle"]?.stringValue ?? "", max: Self.subtitleMax),
                  hour: DayText.whole(o["time"]?["hour"], 0...23) ?? 9, minute: DayText.whole(o["time"]?["minute"], 0...59) ?? 0,
                  flexMinutes: DayText.whole(o["flexMinutes"], 0...Self.flexMax), category: o["category"]?.stringValue,
                  createdAt: createdAt, updatedAt: updatedAt, doneOn: DayName.checked(o["doneOn"]?.stringValue),
                  tickAt: o["tickAt"]?.stringValue.flatMap(Stamp.init(iso:)), extra: o.filter { !Self.fields.contains($0.key) })
    }

    var json: JSONValue {
        var o = extra
        o["id"] = .string(id)
        o["title"] = .string(title)
        o["subtitle"] = .string(subtitle)
        o["time"] = ["hour": .number(Double(hour)), "minute": .number(Double(minute))]
        // An optional field without a value is left out, never null.
        if let flexMinutes { o["flexMinutes"] = .number(Double(flexMinutes)) }
        if let category { o["category"] = .string(category) }
        DayText.stamps(&o, createdAt, updatedAt, doneOn: doneOn, tickAt: tickAt)
        return .object(o)
    }
}

/// What the anchor form hands the day.
public struct AnchorDraft: Hashable, Sendable {
    public var title: String
    public var subtitle: String
    public var hour: Int
    public var minute: Int
    public var flexMinutes: Int
    public var category: String

    public init(title: String = "", subtitle: String = "", hour: Int = 9, minute: Int = 0,
                flexMinutes: Int = DayAnchor.defaultFlex, category: String = "other") {
        self.title = title
        self.subtitle = subtitle
        self.hour = hour
        self.minute = minute
        self.flexMinutes = flexMinutes
        self.category = category
    }

    public init(_ a: DayAnchor) {
        self.init(title: a.title, subtitle: a.subtitle, hour: a.hour, minute: a.minute, flexMinutes: a.flex, category: a.kind.id)
    }
}

/// An anchor's kind: the contract's category, a word and an SF Symbol.
public struct AnchorCategory: Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let symbol: String
    /// The Android app draws an anchor by its icon's name, and rings
    /// medication louder by it.
    let icon: String

    public static let all: [AnchorCategory] = [
        AnchorCategory(id: "medication", label: "Meds", symbol: "pills.fill", icon: "medication"),
        AnchorCategory(id: "break", label: "Break", symbol: "cup.and.saucer.fill", icon: "free-breakfast"),
        AnchorCategory(id: "study", label: "Study", symbol: "book.fill", icon: "school"),
        AnchorCategory(id: "move", label: "Move", symbol: "figure.walk", icon: "directions-walk"),
        AnchorCategory(id: "other", label: "Other", symbol: "flag.fill", icon: "flag"),
    ]

    /// Finer pictures inside a kind: an icon's name, its kind, its symbol.
    private static let finer: [String: (kind: String, symbol: String)] = [
        "restaurant": ("break", "fork.knife"),
        "work-history": ("study", "laptopcomputer"),
        "bedtime": ("other", "moon.stars.fill"),
        "groups": ("other", "person.2.fill"),
    ]

    /// The kind to show: the category, else what the icon stands for, else Other.
    static func of(_ category: String?, icon: String?) -> AnchorCategory {
        let fine = icon.flatMap { finer[$0] }
        let named = all.first { $0.id == category }
        let drawn = all.first { $0.icon == icon || $0.id == fine?.kind }
        let kind = named ?? drawn ?? all[all.count - 1]
        guard let fine, fine.kind == kind.id else { return kind }
        return AnchorCategory(id: kind.id, label: kind.label, symbol: fine.symbol, icon: kind.icon)
    }
}

// MARK: - Task

/// One thing of the minimum day.
public struct DayTask: Hashable, Sendable, Identifiable {
    public let id: String
    public var title: String
    public var subtitle: String
    public var createdAt: Stamp
    public var updatedAt: Stamp
    public var doneOn: String?
    public var tickAt: Stamp?
    public var extra: [String: JSONValue]

    public init(id: String = DayText.freshID("t"), title: String, subtitle: String = "", createdAt: Stamp = Stamp(Date()),
                updatedAt: Stamp? = nil, doneOn: String? = nil, tickAt: Stamp? = nil, extra: [String: JSONValue] = [:]) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.doneOn = doneOn
        self.tickAt = tickAt
        self.extra = extra
    }

    public static let titleMax = 120
    static let subtitleMax = 120
    static let fields: Set<String> = ["id", "title", "subtitle", "createdAt", "updatedAt", "deletedAt", "doneOn", "tickAt"]

    init?(live o: [String: JSONValue], id: String, createdAt: Stamp, updatedAt: Stamp) {
        let title = DayText.clean(o["title"]?.stringValue ?? "", max: Self.titleMax)
        guard !title.isEmpty else { return nil }
        self.init(id: id, title: title, subtitle: DayText.clean(o["subtitle"]?.stringValue ?? "", max: Self.subtitleMax),
                  createdAt: createdAt, updatedAt: updatedAt, doneOn: DayName.checked(o["doneOn"]?.stringValue),
                  tickAt: o["tickAt"]?.stringValue.flatMap(Stamp.init(iso:)), extra: o.filter { !Self.fields.contains($0.key) })
    }

    var json: JSONValue {
        var o = extra
        o["id"] = .string(id)
        o["title"] = .string(title)
        o["subtitle"] = .string(subtitle)
        DayText.stamps(&o, createdAt, updatedAt, doneOn: doneOn, tickAt: tickAt)
        return .object(o)
    }
}

// MARK: - Brain dump

/// One brain-dump line. It is never edited, and deleting it is final: Undo
/// writes the text again under a new id (§5).
public struct DumpItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let text: String
    public let stamp: Stamp

    public init(id: String = DayText.freshID("d"), text: String, at: Date = Date()) {
        self.init(id: id, text: text, stamp: Stamp(at))
    }

    init(id: String, text: String, stamp: Stamp) {
        self.id = id
        self.text = text
        self.stamp = stamp
    }

    public static let textMax = 2000
    public var at: Date { stamp.date }

    var json: JSONValue { ["id": .string(id), "text": .string(text), "at": .string(stamp.iso), "deletedAt": .null] }
}

// MARK: - What stays of a deleted item

/// The id and the stamps, no content: it keeps a deleted item deleted on
/// every device (§5).
struct Tombstone: Hashable, Sendable {
    let id: String
    var createdAt: Stamp
    var updatedAt: Stamp
    var deletedAt: Stamp

    var json: JSONValue {
        ["id": .string(id), "createdAt": .string(createdAt.iso), "updatedAt": .string(updatedAt.iso),
         "deletedAt": .string(deletedAt.iso)]
    }

    /// A dump line's has no other stamps.
    var dumpJSON: JSONValue { ["id": .string(id), "deletedAt": .string(deletedAt.iso)] }
}

/// An anchor or a task as it arrives: live, or what is left of a deleted one.
enum Arrived<Item> {
    case live(Item)
    case gone(Tombstone)

    /// nil: nothing usable (a bad id, no stamps, no title).
    init?(_ json: JSONValue, _ make: ([String: JSONValue], String, Stamp, Stamp) -> Item?) {
        guard let o = json.objectValue, let id = DayText.id(o["id"]),
              let created = o["createdAt"]?.stringValue.flatMap(Stamp.init(iso:)) else { return nil }
        let updated = o["updatedAt"]?.stringValue.flatMap(Stamp.init(iso:)) ?? created
        let item = make(o, id, created, updated)
        // Deleted when deletedAt >= updatedAt; an earlier one means an Undo
        // won, unless there is no content to come back with.
        if let deleted = o["deletedAt"]?.stringValue.flatMap(Stamp.init(iso:)), deleted >= updated || item == nil {
            self = .gone(Tombstone(id: id, createdAt: created, updatedAt: updated, deletedAt: max(deleted, updated)))
        } else if let item {
            self = .live(item)
        } else {
            return nil
        }
    }
}

// MARK: - Text and ids

public enum DayText {
    /// Spaces made single, trimmed, at most `max` UTF-16 units: how the
    /// server cleans and counts, so nothing is cut silently on a sync.
    public static func clean(_ text: String, max: Int) -> String {
        var s = PalLogic.capUTF16(PalLogic.collapseWhitespace(text), max)
        while s.hasSuffix(" ") { s.removeLast() }
        return s
    }

    /// A title made from a longer text (a dump line that moves to the minimum
    /// day): all of it when it fits, else cut at a word and marked "…", the
    /// same copy the other apps make.
    static func shortTitle(_ text: String, max: Int) -> String {
        let full = PalLogic.collapseWhitespace(text)
        guard full.utf16.count > max else { return full }
        var s = clean(full, max: max - 1)
        let atWordEnd = full.dropFirst(s.count).first == " "
        if !atWordEnd, let space = s.lastIndex(of: " "), Double(s[..<space].utf16.count) >= Double(max) * 0.6 {
            s = String(s[..<space])
        }
        while let last = s.last, " ,;:.-–—".contains(last) { s.removeLast() }
        return s + "…"
    }

    static func level(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    static func whole(_ value: JSONValue?, _ range: ClosedRange<Int>) -> Int? {
        guard let n = value?.doubleValue, n.isFinite else { return nil }
        return Int(min(Double(range.upperBound), max(Double(range.lowerBound), n.rounded())))
    }

    /// 1–64 characters from A–Z a–z 0–9 . _ : -
    static func id(_ value: JSONValue?) -> String? {
        guard let s = value?.stringValue, (1...64).contains(s.utf8.count) else { return nil }
        return s.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x3A) || ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A)
            || $0 == 0x2E || $0 == 0x5F || $0 == 0x2D } ? s : nil
    }

    public static func freshID(_ prefix: String) -> String { "\(prefix)-\(UUID().uuidString.lowercased())" }

    static func stamps(_ o: inout [String: JSONValue], _ created: Stamp, _ updated: Stamp, doneOn: String?, tickAt: Stamp?) {
        o["createdAt"] = .string(created.iso)
        o["updatedAt"] = .string(updated.iso)
        o["deletedAt"] = .null
        o["doneOn"] = doneOn.map { .string($0) } ?? .null
        o["tickAt"] = tickAt.map { .string($0.iso) } ?? .null
    }
}
