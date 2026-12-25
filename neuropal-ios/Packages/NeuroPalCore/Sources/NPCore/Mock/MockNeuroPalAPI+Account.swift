import Foundation

extension MockNeuroPalAPI {
    public func authConfig() async throws -> AuthConfig {
        await pause()
        try requireNetwork()
        try onAuthConfig?()
        return AuthConfig(localMode: false, signup: "invite")
    }

    /// Any email works; the password "wrong-password" is refused like the
    /// server would, and "slow-down" answers like its rate limit.
    public func login(email: String, password: String) async throws -> AuthResult {
        await pause()
        try requireNetwork()
        if password == "wrong-password" { throw APIError.server(status: 401, message: "invalid email or password") }
        if password == "slow-down" { throw APIError.rateLimited(retryAfter: 42) }
        return signedIn(email: email, name: MockFixtures.user.name)
    }

    /// The invite code is "np-mock".
    public func register(email: String, password: String, name: String?, inviteCode: String?) async throws -> AuthResult {
        await pause()
        try requireNetwork()
        if inviteCode != "np-mock" { throw APIError.forbidden("That invite code is not right") }
        return signedIn(email: email, name: name)
    }

    /// A session of its own each time, and an account of its own per address
    /// (the sample one for Ryx's).
    private func signedIn(email: String, name: String?) -> AuthResult {
        let result = lock.withLock {
            logins += 1
            let fixture = MockFixtures.user
            userStore = NPUser(id: email.lowercased() == fixture.email ? fixture.id : "mock-\(email.lowercased())", email: email,
                               name: name)
            return AuthResult(token: "mock-token-\(logins)", user: userStore)
        }
        token = result.token
        return result
    }

    public func me() async throws -> MeResult {
        await pause()
        try requireNetwork()
        try requireSession()
        var user = lock.withLock { userStore }
        user.appearance = lock.withLock { appearanceStore }
        return MeResult(user: user)
    }

    public func logoutEverywhere() async throws {
        await pause()
        try requireSession()
        token = nil
    }

    public func changePassword(current: String, new: String) async throws -> String {
        await pause()
        try requireSession()
        if current == "wrong-password" { throw APIError.server(status: 401, message: "the current password is not right") }
        token = "mock-token-new"
        return "mock-token-new"
    }

    public func deleteAccount(password: String) async throws {
        await pause()
        try requireNetwork()
        try requireSession()
        if password == "wrong-password" { throw APIError.forbidden("the password is not right") }
        token = nil
    }

    public func appearance() async throws -> JSONValue? {
        await pause()
        try requireSession()
        return lock.withLock { appearanceStore }
    }

    public func putAppearance(_ appearance: JSONValue) async throws -> JSONValue {
        await pause()
        try requireSession()
        lock.withLock { appearanceStore = appearance }
        return appearance
    }
}
