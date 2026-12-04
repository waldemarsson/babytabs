import Foundation

/// The sign-in, profile and onboarding endpoints (`frontend/src/lib/auth.ts`, `households.ts`,
/// `babies.ts`). Errors are `APIError`s as thrown; `FlowError` turns them into what a screen shows.
extension APIClient {
    private struct EmailBody: Encodable, Sendable { let email: String }
    private struct VerifyBody: Encodable, Sendable { let email: String; let code: String }
    private struct ProfileBody: Encodable, Sendable { let name: String; let language: String }
    private struct JoinBody: Encodable, Sendable { let code: String }
    private struct EmptyBody: Encodable, Sendable {}

    /// Emails a login code; creates the account on first use.
    func requestLoginCode(email: String) async throws {
        try await send(.post, "/auth/request-code", body: EmailBody(email: email))
    }

    /// Exchanges the code for the session cookie. Here a 401 (`.signedOut`) means a wrong, expired
    /// or used-up code, not a lost session.
    func verifyLoginCode(email: String, code: String) async throws -> Me {
        let me: Me = try await request(.post, "/auth/verify", body: VerifyBody(email: email, code: code))
        // The antiforgery token is bound to the user; the anonymous one is useless from here on.
        invalidateCSRFToken()
        return me
    }

    func me() async throws -> Me {
        try await request(.get, "/auth/me")
    }

    /// A whole-profile replace: both fields on every call.
    func updateMe(name: String, language: String) async throws -> Me {
        try await request(.patch, "/auth/me", body: ProfileBody(name: name, language: language))
    }

    func logout() async throws {
        try await send(.post, "/auth/logout")
    }

    func createHousehold() async throws -> Household {
        try await request(.post, "/households", body: EmptyBody())
    }

    func joinHousehold(code: String) async throws -> Household {
        try await request(.post, "/households/join", body: JoinBody(code: code))
    }

    func currentHousehold() async throws -> Household {
        try await request(.get, "/households/current")
    }

    func addBaby(_ baby: NewBaby) async throws {
        try await send(.post, "/babies", body: baby)
    }
}
