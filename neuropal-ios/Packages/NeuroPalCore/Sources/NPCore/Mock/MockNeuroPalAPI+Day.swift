import Foundation

extension MockNeuroPalAPI {
    /// What answers `syncDay` (tests put a server here). Without one the day
    /// comes back as it was sent, as from a server that has nothing else.
    public var onSyncDay: (@Sendable (JSONValue) async throws -> JSONValue)? {
        get { lock.withLock { dayHook } }
        set { lock.withLock { dayHook = newValue } }
    }

    public func syncDay(_ day: JSONValue) async throws -> JSONValue {
        await pause()
        try requireNetwork()
        if token == nil { throw APIError.server(status: 401, message: "") }
        if let onSyncDay { return try await onSyncDay(day) }
        var answer = day.objectValue ?? [:]
        answer["gen"] = 1
        answer["erased"] = false
        return .object(answer)
    }
}
