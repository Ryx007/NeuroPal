import Foundation

// Day sync: /api/me/day (docs/DAY-SYNC.md, neuropal-backend/src/routes/day.js).
extension HTTPNeuroPalAPI {
    /// POST /api/me/day/sync. A background call: `sessionCheck` is off, so its
    /// 401 never signs anyone out (the next ordinary request does that), and
    /// nothing of the day reaches a log or an error message.
    public func syncDay(_ day: JSONValue) async throws -> JSONValue {
        try await json("POST", "/me/day/sync", body: day, sessionCheck: false)
    }
}
