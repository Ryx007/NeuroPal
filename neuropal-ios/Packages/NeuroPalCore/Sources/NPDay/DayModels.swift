import Foundation
import NPCore

/// The nervous-system check-in: green "Okay", yellow "Bit off", red "Overwhelmed".
/// Never shown by colour alone: every state has a word and a shape
/// (circle / triangle / square), as in the Expo app (stateScale.js).
public enum NervousState: String, Codable, CaseIterable, Hashable, Sendable {
    case green, yellow, red

    /// The state's word, the same everywhere.
    public var label: String {
        switch self {
        case .green: return "Okay"
        case .yellow: return "A bit off"
        case .red: return "Overwhelmed"
        }
    }

    /// The shape cue that goes with the colour.
    public var shape: StateShape {
        switch self {
        case .green: return .circle
        case .yellow: return .triangle
        case .red: return .square
        }
    }

    /// Pal's face mirrors the state.
    public var mood: PalMood {
        switch self {
        case .green: return .okay
        case .yellow: return .off
        case .red: return .over
        }
    }

    /// Region edges on the 0…1 slider (REGION_EDGES in stateScale.js): the
    /// 0–100 number always agrees with the region — 0–33 okay, 34–66 bit
    /// off, 67–100 overwhelmed.
    public static let lowerEdge = 0.335
    public static let upperEdge = 0.665

    /// The slider region a level 0…1 falls in (0 = calm end).
    public static func forLevel(_ level: Double) -> NervousState {
        let l = level.isFinite ? min(1, max(0, level)) : 0
        return l < lowerEdge ? .green : (l < upperEdge ? .yellow : .red)
    }

    /// The middle of this state's slider region (STATE_REGIONS[].middle).
    public var middleLevel: Double {
        switch self {
        case .green: return 0.17
        case .yellow: return 0.5
        case .red: return 0.83
        }
    }

    /// One step towards overwhelmed (VoiceOver "increment").
    public var next: NervousState? {
        switch self {
        case .green: return .yellow
        case .yellow: return .red
        case .red: return nil
        }
    }

    /// One step towards okay (VoiceOver "decrement").
    public var previous: NervousState? {
        switch self {
        case .green: return nil
        case .yellow: return .green
        case .red: return .yellow
        }
    }

    /// Where the slider knob rests for a stored check-in (levelFor): the
    /// exact level when it agrees with the state, otherwise the middle of the
    /// state's region; nil before the first check-in.
    public static func sliderLevel(state: NervousState?, level: Double?) -> Double? {
        guard let state else { return nil }
        if let level, level.isFinite, forLevel(level) == state { return min(1, max(0, level)) }
        return state.middleLevel
    }

    /// 0–1 → the 0–100 number people see.
    public static func value(_ level: Double) -> Int {
        Int((min(1, max(0, level.isFinite ? level : 0)) * 100).rounded())
    }
}

/// The shape that goes with a state (StateGlyph).
public enum StateShape: String, Sendable, Hashable { case circle, triangle, square }

/// Pal's face: mirrors the check-in (narrower, dimmer visor when overwhelmed).
public enum PalMood: String, Sendable, Hashable {
    case okay, off, over

    public init(_ state: NervousState?) { self = state?.mood ?? .okay }
}

/// "Sit with me": body doubling. Pal keeps you company for a block of time,
/// checks in now and then, and offers to note what you did at the end.
/// The Home Focus tile shows the same block.
public struct SitSession: Codable, Hashable, Sendable, Identifiable {
    public enum CheckIn: String, Codable, Sendable { case asked, yes, no }
    public enum EndReason: String, Codable, Sendable {
        /// The time ran out.
        case time
        /// The user said they were done, or stopped.
        case done
    }

    public var id: String
    public var minutes: Int
    /// What the user is working on ("" = just company).
    public var label: String
    public var taskID: String?
    public var anchorID: String?
    public var startedAt: Date
    public var endsAt: Date
    /// The check-in being asked now, or the answer to the last one.
    public var checkIn: CheckIn?
    /// Check-ins asked so far (see `checkInTimes`).
    public var checkInsAsked: Int
    public var endedAt: Date?
    public var endReason: EndReason?

    public init(id: String = UUID().uuidString, minutes: Int, label: String = "", taskID: String? = nil,
                anchorID: String? = nil, startedAt: Date, endsAt: Date) {
        self.id = id
        self.minutes = minutes
        self.label = label
        self.taskID = taskID
        self.anchorID = anchorID
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.checkIn = nil
        self.checkInsAsked = 0
        self.endedAt = nil
        self.endReason = nil
    }

    public var isRunning: Bool { endedAt == nil }

    /// When Pal checks in: halfway for blocks up to 25 minutes, every 15
    /// minutes for longer ones — never in the last minute.
    public var checkInTimes: [Date] {
        let length = endsAt.timeIntervalSince(startedAt)
        guard length > 0 else { return [] }
        let points: [TimeInterval] = length <= 25 * 60
            ? [length / 2]
            : Array(stride(from: 15 * 60.0, to: length - 5 * 60, by: 15 * 60))
        return points.map { startedAt.addingTimeInterval($0) }.filter { endsAt.timeIntervalSince($0) > 60 }
    }

    /// 0…1 of the block done at `now`.
    public func fractionDone(at now: Date) -> Double {
        let total = max(1, endsAt.timeIntervalSince(startedAt))
        return min(1, max(0, now.timeIntervalSince(startedAt) / total))
    }

    /// Whole minutes the user actually spent (≥ 1).
    public var minutesSpent: Int {
        max(1, Int(((endedAt ?? endsAt).timeIntervalSince(startedAt) / 60).rounded()))
    }

    /// "12 min left" | "under a minute left" | "time’s up" (leftLabel in sitControl.js).
    public func leftLabel(at now: Date) -> String {
        let s = endsAt.timeIntervalSince(now)
        if s <= 0 { return "time’s up" }
        if s < 60 { return "under a minute left" }
        return "\(Int((s / 60).rounded(.up))) min left"
    }

    /// Whole minutes left, rounded up (0 when over).
    public func minutesLeft(at now: Date) -> Int {
        max(0, Int((endsAt.timeIntervalSince(now) / 60).rounded(.up)))
    }
}

/// A finished sit the user wrote a note about ("Last time: 25 min · intro").
public struct SitNote: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var minutes: Int
    public var label: String
    public var note: String
    public var at: Date

    public init(id: String = UUID().uuidString, minutes: Int, label: String, note: String, at: Date = Date()) {
        self.id = id
        self.minutes = minutes
        self.label = label
        self.note = note
        self.at = at
    }
}

/// Everything about today, saved as day.json in the shared container (the
/// widgets read it, and the check-in widget writes check-ins into it). How it
/// is written and read: DaySave.swift. What changes it: DayRules.swift. How it
/// travels to the person's other devices: DayWire.swift, DaySync.swift.
public struct DayData: Hashable, Sendable {
    public internal(set) var state: NervousState?
    /// The slider level of the current state (nil = a button or a widget;
    /// the knob then rests in the middle of the region).
    public internal(set) var level: Double?
    /// Oldest first, the newest 200.
    public internal(set) var checkins: [CheckIn]
    /// The minimum day, in the order the things were made.
    public internal(set) var tasks: [DayTask]
    /// By time of day.
    public internal(set) var anchors: [DayAnchor]
    /// Newest first.
    public internal(set) var dump: [DumpItem]
    /// What stays of deleted items, per section.
    var gone: Gone

    // This device only; day sync leaves these alone.

    /// Anchors skipped, and on which day (id → "2026-11-19").
    var skips: [String: String]
    /// Anchors that don't ring on this device.
    var silent: Set<String>
    /// The running (or just finished) "Sit with me" block.
    public internal(set) var sit: SitSession?
    /// Notes about finished sits, newest first.
    public internal(set) var sitNotes: [SitNote]
    /// Whose day this is, and where sync stands.
    public internal(set) var sync: SyncMark

    struct Gone: Hashable, Sendable {
        var anchors: [Tombstone] = []
        var tasks: [Tombstone] = []
        var dump: [Tombstone] = []
    }

    public struct SyncMark: Hashable, Sendable {
        /// The account this day last synced as (`DaySync.key`); nil: never.
        public internal(set) var owner: String?
        /// The server's generation from the last answer (§7).
        public internal(set) var gen: Int?
        /// When the last answer arrived.
        public internal(set) var at: Stamp?
    }

    init(state: NervousState? = nil, level: Double? = nil, checkins: [CheckIn] = [], tasks: [DayTask] = [],
         anchors: [DayAnchor] = [], dump: [DumpItem] = []) {
        self.state = state
        self.level = level
        self.checkins = checkins
        self.tasks = tasks
        self.anchors = anchors
        self.dump = dump
        gone = Gone()
        skips = [:]
        silent = []
        sit = nil
        sitNotes = []
        sync = SyncMark()
    }

    /// A first day: the starter minimum day, the same ids and words on every
    /// client, stamped 1970 so that all copies merge into one (§8).
    public static let starter = DayData(tasks: [
        DayTask(id: "mvd-1", title: "Stay hydrated", subtitle: "2 glasses left", createdAt: .epoch),
        DayTask(id: "mvd-2", title: "Take meds", subtitle: "Morning dosage", createdAt: .epoch),
        DayTask(id: "mvd-3", title: "Walk", subtitle: "10 minutes outside", createdAt: .epoch),
    ])

    /// A day with something in it, for previews, the widget gallery and screenshots.
    public static let sample: DayData = {
        var day = DayData.starter
        day.anchors = [
            DayAnchor(id: "a1", title: "Morning meds", subtitle: "With water", hour: 8, minute: 30, flexMinutes: 15,
                      category: "medication", createdAt: .epoch),
            DayAnchor(id: "a2", title: "Deep work", subtitle: "Phone in the other room", hour: 10, minute: 0,
                      category: "study", createdAt: .epoch),
            DayAnchor(id: "a3", title: "Lunch and a walk", hour: 13, minute: 0, category: "break", createdAt: .epoch,
                      extra: ["icon": "restaurant"]),
            DayAnchor(id: "a4", title: "Wind down", hour: 21, minute: 30, category: "other", createdAt: .epoch,
                      extra: ["icon": "bedtime"]),
        ]
        return day
    }()
}

/// One element of an array, or nil if that element is malformed.
struct Lenient<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
