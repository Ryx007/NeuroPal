import Foundation
import NPCore

// The day on its way to the server and back (docs/DAY-SYNC.md §3, §8). The
// server is the only merger: this device sends everything it has for the
// sections it knows, and takes the merged answer in place of its own copy.
extension DayData {
    /// The body of `POST /api/me/day/sync`: every item, the deleted ones as
    /// tombstones, and the generation this device last saw.
    var syncBody: JSONValue {
        var o: [String: JSONValue] = [
            "v": 1,
            "anchors": .array(anchors.map(\.json) + gone.anchors.map(\.json)),
            "tasks": .array(tasks.map(\.json) + gone.tasks.map(\.json)),
            "dump": .array(dump.map(\.json) + gone.dump.map(\.dumpJSON)),
            "checkins": .array(checkins.map(\.json)),
        ]
        if let gen = sync.gen { o["gen"] = .number(Double(gen)) }
        return .object(o)
    }

    /// Takes the server's answer (§8, "Receiving").
    /// - An anchor, task or dump line the answer doesn't mention at all stays
    ///   (the server refused it, or is over a limit) and goes again next
    ///   time, unless the day was erased elsewhere.
    /// - Check-ins are always replaced: the server may have moved one from a
    ///   phone with a wrong clock, and keeping ours would add another copy on
    ///   every sync. The newest one from elsewhere becomes the current state.
    /// - A section missing from the answer is left alone.
    mutating func adopt(_ answer: [String: JSONValue], now: Date) {
        let erased = answer["erased"]?.boolValue == true
        if let gen = answer["gen"]?.intValue, gen > 0 { sync.gen = gen }
        if let list = answer["anchors"]?.arrayValue {
            let theirs = list.compactMap { Arrived($0, DayAnchor.init(live:id:createdAt:updatedAt:)) }
            let named = Set(theirs.map(\.id))
            setAnchors(theirs + (erased ? [] : anchors.filter { !named.contains($0.id) }.map(Arrived.live)
                                     + gone.anchors.filter { !named.contains($0.id) }.map(Arrived.gone)))
            let here = Set(anchors.map(\.id))
            silent.formIntersection(here)
            skips = skips.filter { here.contains($0.key) }
        }
        if let list = answer["tasks"]?.arrayValue {
            let theirs = list.compactMap { Arrived($0, DayTask.init(live:id:createdAt:updatedAt:)) }
            let named = Set(theirs.map(\.id))
            setTasks(theirs + (erased ? [] : tasks.filter { !named.contains($0.id) }.map(Arrived.live)
                                   + gone.tasks.filter { !named.contains($0.id) }.map(Arrived.gone)))
        }
        if let list = answer["dump"]?.arrayValue {
            let named = Set(list.compactMap { DayText.id($0["id"]) })
            setDump(list + (erased ? [] : dump.filter { !named.contains($0.id) }.map(\.json)
                                + gone.dump.filter { !named.contains($0.id) }.map(\.dumpJSON)))
        }
        if let list = answer["checkins"]?.arrayValue ?? (erased ? [] : nil) {
            let had = checkins.last?.stamp
            setCheckins(list.compactMap(CheckIn.init(json:)))
            if let newest = checkins.last, had.map({ newest.stamp > $0 }) ?? true {
                state = newest.state
                level = newest.level
            } else if erased {
                state = nil
                level = nil
            }
        }
        sync.at = Stamp(now)
    }

    /// Another account takes this device over: nothing of the last one's day
    /// may reach it (§8, "Whose day it is"). "Sit with me" goes too: its notes
    /// say what someone worked on.
    mutating func startOver(for owner: String) {
        self = .starter
        sync.owner = owner
    }

    // MARK: Sections from the server or a save

    mutating func setAnchors(_ list: [Arrived<DayAnchor>]) {
        (anchors, gone.anchors) = Self.split(list)
        sortAnchors()
    }

    mutating func setTasks(_ list: [Arrived<DayTask>]) {
        (tasks, gone.tasks) = Self.split(list)
        sortTasks()
    }

    mutating func setDump(_ list: [JSONValue]) {
        var seen = Set<String>()
        dump = []
        gone.dump = []
        for item in list {
            guard let id = DayText.id(item["id"]), seen.insert(id).inserted else { continue }
            if let deleted = item["deletedAt"]?.stringValue.flatMap(Stamp.init(iso:)) {
                gone.dump.append(Tombstone(id: id, createdAt: deleted, updatedAt: deleted, deletedAt: deleted))
            } else if let at = item["at"]?.stringValue.flatMap(Stamp.init(iso:)) {
                let text = DayText.clean(item["text"]?.stringValue ?? "", max: DumpItem.textMax)
                if !text.isEmpty { dump.append(DumpItem(id: id, text: text, stamp: at)) }
            }
        }
        sortDump()
        Self.cap(&gone.dump)
    }

    /// The live ones and the deleted ones; an id that repeats counts once.
    private static func split<Item>(_ list: [Arrived<Item>]) -> ([Item], [Tombstone]) where Item: Identifiable, Item.ID == String {
        var seen = Set<String>()
        var live: [Item] = []
        var gone: [Tombstone] = []
        for x in list where seen.insert(x.id).inserted {
            switch x {
            case .live(let item): live.append(item)
            case .gone(let tomb): gone.append(tomb)
            }
        }
        cap(&gone)
        return (live, gone)
    }
}

extension Arrived where Item: Identifiable, Item.ID == String {
    var id: String {
        switch self {
        case .live(let item): return item.id
        case .gone(let tomb): return tomb.id
        }
    }
}
