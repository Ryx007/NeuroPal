import Foundation
import NPTokens
import Testing
@testable import NPDay

// How a day is written and read back (DaySave.swift), and the move from a
// day.json made before day sync.

private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

private func at(_ h: Int, _ m: Int, day: Int = 29) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 10, day: day, hour: h, minute: m))!
}

private func read(_ json: String, now: Date = at(12, 0)) throws -> DayData {
    let o = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)).objectValue
    return DayData(save: try #require(o), now: now, calendar: utc)
}

// MARK: - Stamps

@Test func stampsAreTheContractsText() {
    let t = Stamp(at(17, 20))
    #expect(t.iso == "2026-10-29T17:20:00.000Z")
    #expect(Stamp(iso: t.iso) == t)
    #expect(Stamp(iso: "2026-10-29T18:20:00.123+01:00") == Stamp(ms: t.ms + 123))
    #expect(Stamp(iso: "2026-10-29T17:20Z") == t)
    #expect(Stamp(iso: "2026-10-29T17:20:00.123456789Z") == Stamp(ms: t.ms + 123))
    #expect(Stamp.epoch.iso == "1970-01-01T00:00:00.000Z")
    #expect(Stamp(iso: "1969-12-31T23:59:59.999Z") == Stamp(ms: -1) && Stamp(ms: -1).iso == "1969-12-31T23:59:59.999Z")
    #expect(Stamp(iso: "2028-02-29T00:00:00.000Z") != nil, "a leap day")
    for bad in ["", "2026-10-29", "2026-10-29T17:20:00.000", "2026-02-30T00:00:00Z", "2026-13-01T00:00:00Z",
                "2026-10-29T24:00:00Z", "2026-10-29T17:20:00.Z", "2026-10-29T17:20:00Zx", "yesterday"] {
        #expect(Stamp(iso: bad) == nil, "\(bad)")
    }
    // Every day for 400 years and a bit, against Foundation's own calendar.
    for day in stride(from: -40_000, to: 110_000, by: 37) {
        let date = Date(timeIntervalSince1970: Double(day) * 86_400)
        let c = utc.dateComponents([.year, .month, .day], from: date)
        let (y, m, d) = Stamp.civil(Int64(day))
        #expect(y == c.year && m == c.month && d == c.day && Stamp.days(y, m, d) == Int64(day))
    }
}

// MARK: - There and back

@Test func aDayRoundTrips() throws {
    var d = DayData.sample
    d.recordCheckIn(.yellow, level: 0.42, at: at(9, 0), now: at(9, 0))
    d.addDump("thought", now: at(9, 1))
    d.startSit(minutes: 25, label: "Paper", now: at(9, 2))
    d.setTask("mvd-1", done: true, now: at(9, 3), calendar: utc)
    d.setAnchor("a1", status: .done, now: at(9, 3), calendar: utc)
    d.setAnchor("a2", status: .skipped, now: at(9, 3), calendar: utc)
    d.removeTask("mvd-3", now: at(9, 4))
    d.removeAnchor("a4", now: at(9, 4))
    d.removeDump(d.addDump("gone", now: at(9, 4))!.id, now: at(9, 5))
    d.setRings("a3", false)
    d.tasks[0].extra = ["next-year": ["a": 1]]
    d.sync = DayData.SyncMark(owner: "k", gen: 3, at: Stamp(at(9, 6)))
    let back = try JSONDecoder().decode(DayData.self, from: JSONEncoder().encode(d))
    #expect(back == d)
}

@Test func malformedPartsAreDroppedTheRestStays() throws {
    let d = try read(#"""
    {"v":2,"state":"purple","level":7,"dump":"what","sit":5,"skips":{"a":"x"},
     "checkins":[{"at":"2026-10-29T09:00:00.000Z","state":"yellow","level":1.7},{"state":"yellow","at":"nope"},3],
     "tasks":[{"id":"t","title":"Mine","createdAt":"2026-10-29T09:00:00.000Z","updatedAt":"2026-10-29T09:00:00.000Z"},
              {"id":"no title","createdAt":"2026-10-29T09:00:00.000Z"},{"title":"no id"}],
     "anchors":[{"id":"x","title":"No time","createdAt":"2026-10-29T09:00:00.000Z","flexMinutes":900,"category":"later"}]}
    """#)
    #expect(d.state == nil && d.level == nil)
    #expect(d.checkins.map(\.level) == [1])
    #expect(d.tasks.map(\.id) == ["t"])
    #expect(d.anchors.map(\.hour) == [9] && d.anchors[0].flexMinutes == 120)
    #expect(d.anchors[0].kind.id == "other" && d.anchors[0].category == "later", "a kind from a newer app stays what it is")
    #expect(d.dump.isEmpty && d.sit == nil && d.skips.isEmpty)
}

// MARK: - From before day sync

/// A day.json as the app wrote it until now: ids like UUIDs, eight kinds,
/// ticks as `done` and `status`, everything on "2026-10-29".
private let lived = #"""
{"state":"yellow","level":0.42,"dayStamp":"2026-10-29",
 "checkins":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","state":"green","level":0.1,"at":"2026-10-28T09:00:00.000Z"},
             {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","state":"yellow","level":0.42,"at":"2026-10-29T09:00:00.000Z"}],
 "tasks":[{"id":"t1","title":"Take 30 mg with breakfast","done":true},
          {"id":"t2","title":"Read one section of the CPI paper","done":false},
          {"id":"0E9619FF-8B86-D011-B42D-00C04FC964FF","title":"Call the landlord","done":false}],
 "anchors":[{"id":"a1","title":"Morning meds","subtitle":"With water","hour":8,"minute":30,"flexMinutes":15,"category":"medication","status":"done"},
            {"id":"a3","title":"Lunch + walk","hour":12,"minute":15,"flexMinutes":30,"category":"meal","status":"skipped"},
            {"id":"1E9619FF-8B86-D011-B42D-00C04FC964FF","title":"Call mum","subtitle":"","hour":18,"minute":0,"flexMinutes":240,"category":"social","status":"upcoming"},
            {"id":"a4","title":"Wind down","hour":21,"minute":30,"flexMinutes":30,"category":"wind-down","status":"upcoming"}],
 "dump":[{"id":"2E9619FF-8B86-D011-B42D-00C04FC964FF","text":"newer","at":"2026-10-29T08:00:00.000Z"},
         {"id":"3E9619FF-8B86-D011-B42D-00C04FC964FF","text":"older","at":"2026-10-28T08:00:00.000Z"}],
 "sit":{"id":"s","minutes":25,"label":"Paper","startedAt":"2026-10-29T11:50:00.000Z","endsAt":"2026-10-29T12:15:00.000Z","checkInsAsked":0},
 "sitNotes":[{"id":"n","minutes":10,"label":"Email","note":"Sent it","at":"2026-10-28T10:00:00.000Z"}]}
"""#

@Test func anOldDayLosesNothing() throws {
    let d = try read(lived)
    let now = Stamp(at(12, 0))
    #expect(d.state == .yellow && d.level == 0.42)
    #expect(d.checkins.map(\.state) == [.green, .yellow])

    #expect(d.tasks.map(\.title) == ["Take 30 mg with breakfast", "Read one section of the CPI paper", "Call the landlord"], "in their order")
    #expect(d.tasks.map(\.createdAt.ms) == [now.ms, now.ms + 1, now.ms + 2])
    #expect(d.isDone(d.tasks[0], now: at(12, 0), calendar: utc) && d.tasks[0].tickAt == now)
    #expect(d.tasks[0].id != "t1", "their own words under the app's example id: another device's t1 is something else")
    #expect(d.tasks[1].id == "t2" && d.tasks[2].id == "0E9619FF-8B86-D011-B42D-00C04FC964FF")

    #expect(d.anchors.map(\.title) == ["Morning meds", "Lunch + walk", "Call mum", "Wind down"])
    #expect(d.anchors.map { d.status(of: $0, now: at(12, 0), calendar: utc) } == [.done, .skipped, .upcoming, .upcoming])
    #expect(d.anchors.map(\.category) == ["medication", "break", "other", "other"], "only kinds the server knows")
    #expect(d.anchors.map(\.kind.symbol) == ["pills.fill", "fork.knife", "person.2.fill", "moon.stars.fill"], "and still their picture")
    #expect(d.anchors.map(\.flexMinutes) == [15, 30, 120, 30])
    #expect(d.anchors[0].subtitle == "With water")

    #expect(d.dump.map(\.text) == ["newer", "older"] && d.dump[1].at == at(8, 0, day: 28))
    #expect(d.sit?.label == "Paper" && d.sit?.endsAt == at(12, 15))
    #expect(d.sitNotes.map(\.note) == ["Sent it"])
    #expect(d.gone == DayData.Gone() && d.sync == DayData.SyncMark(), "no deletions made up, and nobody's yet")
}

@Test func theSameOldDayGivesTheSameIdsTwice() throws {
    // The widget and the app may each read the old file before one of them writes it.
    let (a, b) = (try read(lived), try read(lived, now: at(12, 1)))
    #expect(a.tasks.map(\.id) == b.tasks.map(\.id) && a.anchors.map(\.id) == b.anchors.map(\.id))
}

@Test func yesterdaysTicksDontMoveOver() throws {
    let d = try read(lived.replacingOccurrences(of: #""dayStamp":"2026-10-29""#, with: #""dayStamp":"2026-10-28""#))
    #expect(d.tasks.allSatisfy { $0.doneOn == nil } && d.anchors.allSatisfy { $0.doneOn == nil } && d.skips.isEmpty)
    #expect(d.tasks.count == 3 && d.anchors.count == 4)
    // The old name of the day followed the phone's calendar: 2569 is today on a Buddhist one.
    var buddhist = Calendar(identifier: .buddhist)
    buddhist.timeZone = utc.timeZone
    let text = lived.replacingOccurrences(of: #""dayStamp":"2026-10-29""#, with: #""dayStamp":"2569-10-29""#)
    let o = try #require(try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)).objectValue)
    #expect(DayData(save: o, now: at(12, 0), calendar: buddhist).tasks[0].doneOn == "2026-10-29")
}

@Test func examplesNobodyTouchedBecomeTheSharedOnes() throws {
    let tasks = #""tasks":[{"id":"t1","title":"Take meds with breakfast","done":false},{"id":"t2","title":"Read one section of the CPI paper","done":false},{"id":"t3","title":"Reply to one email","done":false}]"#
    let anchors = #""anchors":[{"id":"a1","title":"Morning meds","subtitle":"With water","hour":8,"minute":30,"flexMinutes":15,"category":"medication","status":"upcoming"},{"id":"a2","title":"Deep work block","subtitle":"Phone in the other room","hour":10,"minute":0,"flexMinutes":30,"category":"focus","status":"upcoming"},{"id":"a3","title":"Lunch + walk","hour":13,"minute":0,"flexMinutes":30,"category":"meal","status":"upcoming"},{"id":"a4","title":"Wind down","hour":21,"minute":30,"flexMinutes":30,"category":"wind-down","status":"upcoming"}]"#
    let fresh = try read("{\(tasks),\(anchors),\"dump\":[]}")
    #expect(fresh.tasks == DayData.starter.tasks, "so an account doesn't get two sets of examples")
    #expect(fresh.anchors.isEmpty)
    // One tick, one change of time, one deletion: then the whole list is theirs and stays.
    let ticked = try read("{\(tasks.replacingOccurrences(of: #"email","done":false"#, with: #"email","done":true"#)),\(anchors)}")
    #expect(ticked.tasks.map(\.id) == ["t1", "t2", "t3"] && ticked.anchors.isEmpty)
    let moved = try read("{\(tasks),\(anchors.replacingOccurrences(of: #""hour":10"#, with: #""hour":11"#))}")
    #expect(moved.anchors.count == 4 && moved.anchors.map(\.hour) == [8, 11, 13, 21])
    #expect(Set(moved.anchors.map(\.id)).isSuperset(of: ["a1", "a3", "a4"]) && !moved.anchors.contains { $0.id == "a2" })
}

@Test func oldLinesAndLongTasksKeepAllTheirWords() throws {
    let long = String(repeating: "very long ", count: 19) + "end" // 193 characters; a title now holds 120
    let d = try read(#"{"tasks":[{"id":"x","title":"\#(long)"}],"dump":["first line","second line"]}"#)
    #expect(d.tasks[0].title.hasSuffix("…") && d.tasks[0].title.utf16.count <= DayTask.titleMax)
    #expect(d.dump.map(\.text).contains(long), "the whole text stays in the dump")
    #expect(d.dump.filter { $0.text != long }.map(\.text) == ["first line", "second line"])
}
