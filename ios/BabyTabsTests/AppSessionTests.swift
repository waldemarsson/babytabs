import Foundation
import Synchronization
import Testing
@testable import BabyTabs

private let authCookie = "babytabs_auth=session-abc; expires=Fri, 01 Jan 2100 00:00:00 GMT; path=/; httponly"

private func meJSON(name: String? = "Ann", language: String = "en", babies: Int? = 1) -> String {
    let nameJSON = name.map { "\"\($0)\"" } ?? "null"
    let household = babies.map { #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","memberCount":1,"babyCount":\#($0)}"# } ?? "null"
    return #"{"id":"6a1f5f0e-1c84-4d8e-9a43-1d1c1f6f2b10","email":"a@example.com","name":\#(nameJSON),"language":"\#(language)","household":\#(household)}"#
}

private func householdJSON(babies: [String]) -> String {
    let list = babies.map { #"{"id":"\#(UUID().uuidString)","name":"\#($0)","birthDate":"2026-07-01","avatarColor":"sage"}"# }
    return #"{"id":"0b5b6c0e-9f1a-4e55-8b11-2f0b1f6e7a21","inviteCode":"ABCD-EFGH","members":[],"babies":[\#(list.joined(separator: ","))]}"#
}

private final class Flag: Sendable {
    let value = Mutex(false)
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppSessionTests {
    private let defaults = UserDefaults(suiteName: "session-\(UUID().uuidString)")!
    private let language: LanguageSetting

    init() {
        language = LanguageSetting(defaults: defaults)
    }

    private func session(_ stub: Stub) -> AppSession {
        AppSession(client: stub.client(), language: language, defaults: defaults)
    }

    // Launch

    @Test func launchWithoutASessionShowsSignIn() async {
        let stub = Stub(routes: ["/api/v1/auth/me": .problem(status: 401)])
        let session = session(stub)
        await session.start()
        #expect(session.screen == .signIn)
    }

    @Test func launchWithASessionRoutesAndAdoptsTheAccountLanguage() async {
        language.setLanguage("en")
        let stub = Stub(routes: ["/api/v1/auth/me": .json(meJSON(language: "sv", babies: nil))])
        let session = session(stub)
        await session.start()
        #expect(session.screen == .household)
        #expect(session.me?.name == "Ann")
        #expect(language.code == "sv")
    }

    @Test func anUnsupportedAccountLanguageLeavesTheUIAlone() async {
        language.setLanguage("en")
        let stub = Stub(routes: ["/api/v1/auth/me": .json(meJSON(language: "de"))])
        let session = session(stub)
        await session.start()
        #expect(session.screen == .home)
        #expect(language.code == "en")
    }

    @Test func anUnreachableServerAtLaunchKeepsTheCookieAndCanRetry() async {
        let up = Flag()
        let stub = Stub { _ in
            guard up.value.withLock({ $0 }) else { throw URLError(.cannotConnectToHost) }
            return .json(meJSON())
        }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": authCookie], for: URL(string: "http://stub.test")!) {
            stub.cookies.setCookie(cookie)
        }
        let session = session(stub)
        await session.start()
        #expect(session.screen == .unreachable(.unreachable(.cannotConnectToHost)))
        #expect(stub.cookies.cookies?.isEmpty == false)

        up.value.withLock { $0 = true }
        await session.start()
        #expect(session.screen == .home)
    }

    @Test func aServerErrorAtLaunchShowsTheStatus() async {
        let stub = Stub(routes: ["/api/v1/auth/me": .problem(status: 503)])
        let session = session(stub)
        await session.start()
        #expect(session.screen == .unreachable(.server(status: 503)))
    }

    // Sign-in

    @Test func verifyRoutesANewAccountToTheNameStepInItsLanguage() async throws {
        let stub = Stub(routes: ["/api/v1/auth/verify": .json(meJSON(name: nil, babies: nil))])
        let session = session(stub)
        try await session.verify(email: "a@example.com", code: "123456")
        #expect(session.screen == .name)
        #expect(language.code == "en")
    }

    @Test func aWrongCodeStaysSignedOut() async {
        let stub = Stub(routes: ["/api/v1/auth/verify": .problem(status: 401)])
        let session = session(stub)
        await #expect(throws: FlowError.invalidCode) { try await session.verify(email: "a@example.com", code: "000000") }
        #expect(session.me == nil)
    }

    @Test func aFailedCodeRequestIsMapped() async {
        let stub = Stub(routes: ["/api/v1/auth/request-code": Reply(status: 429)])
        await #expect(throws: FlowError.tooManyRequests) { try await session(stub).requestCode(email: "a@example.com") }
    }

    @Test func theRequestedAddressIsTrimmed() async throws {
        let stub = Stub(routes: ["/api/v1/auth/request-code": Reply(status: 200)])
        try await session(stub).requestCode(email: "  a@example.com ")
        let body = try #require(stub.requests(to: "/api/v1/auth/request-code").first?.httpBody)
        #expect(String(decoding: body, as: UTF8.self) == #"{"email":"a@example.com"}"#)
    }

    // Onboarding

    @Test func savingTheProfileSendsNameAndLanguageAndRoutes() async throws {
        let stub = Stub(routes: ["/api/v1/auth/me": .json(meJSON(language: "sv", babies: nil))])
        let session = session(stub)
        try await session.saveProfile(name: "Ann", language: "sv")
        #expect(session.screen == .household)
        #expect(language.code == "sv")
    }

    @Test func createThenAddBabyShowsTheInviteScreen() async throws {
        let stub = Stub(routes: [
            "/api/v1/households": .json(householdJSON(babies: [])),
            "/api/v1/babies": .json("{}"),
        ])
        let session = session(stub)
        try await session.createHousehold()
        #expect(session.screen == .addBaby)
        try await session.addBaby(NewBaby(name: "Elsa", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        #expect(session.screen == .invite)
        session.finishInvite()
        #expect(session.screen == .home)
    }

    @Test func addingTheFirstBabyOnResumeGoesHome() async throws {
        let stub = Stub(routes: ["/api/v1/auth/me": .json(meJSON(babies: 0)), "/api/v1/babies": .json("{}")])
        let session = session(stub)
        await session.start()
        #expect(session.screen == .addBaby)
        try await session.addBaby(NewBaby(name: "Elsa", birthDate: "2026-07-01", dueDate: nil, avatarColor: .sage))
        #expect(session.screen == .home)
    }

    @Test(arguments: [(["Elsa"], Screen.home), ([], .addBaby)] as [([String], Screen)])
    func joinRoutesOnTheHouseholdsBabies(babies: [String], expected: Screen) async throws {
        let stub = Stub(routes: ["/api/v1/households/join": .json(householdJSON(babies: babies))])
        let session = session(stub)
        session.showJoin()
        #expect(session.screen == .join)
        try await session.join(code: "ABCD-EFGH")
        #expect(session.screen == expected)
        let body = try #require(stub.requests(to: "/api/v1/households/join").first?.httpBody)
        #expect(String(decoding: body, as: UTF8.self) == #"{"code":"ABCD-EFGH"}"#)
    }

    // AC7: a 409 means the account already has a household; re-fetch and route instead of failing.
    @Test func aJoinConflictReroutesFromAFreshMe() async {
        let stub = Stub(routes: ["/api/v1/households/join": .problem(status: 409), "/api/v1/auth/me": .json(meJSON(babies: 1))])
        let session = session(stub)
        session.showJoin()
        await #expect(throws: FlowError.conflict) { try await session.join(code: "ABCD-EFGH") }
        #expect(session.screen == .home)
    }

    @Test func aCreateConflictReroutesFromAFreshMe() async {
        let stub = Stub(routes: ["/api/v1/households": .problem(status: 409), "/api/v1/auth/me": .json(meJSON(babies: 0))])
        let session = session(stub)
        await #expect(throws: FlowError.conflict) { try await session.createHousehold() }
        #expect(session.screen == .addBaby)
    }

    @Test func anUnknownInviteCodeIsMapped() async {
        let stub = Stub(routes: ["/api/v1/households/join": .problem(status: 404)])
        await #expect(throws: FlowError.joinNotFound) { try await session(stub).join(code: "ABCD-EFGH") }
    }

    @Test func aMissingHouseholdReroutes() async {
        let stub = Stub(routes: ["/api/v1/households/current": .problem(status: 404), "/api/v1/auth/me": .json(meJSON(babies: nil))])
        let session = session(stub)
        await #expect(throws: FlowError.conflict) { _ = try await session.loadHousehold() }
        #expect(session.screen == .household)
    }

    // AC4

    @Test func a401AfterSignInClearsTheSessionAndShowsSignIn() async throws {
        let stub = Stub(routes: [
            "/api/v1/auth/verify": .json(meJSON(), headers: ["Set-Cookie": authCookie]),
            "/api/v1/households/current": .problem(status: 401),
        ])
        let session = session(stub)
        try await session.verify(email: "a@example.com", code: "123456")
        #expect(session.screen == .home)
        #expect(stub.cookies.cookies?.isEmpty == false)

        await #expect(throws: FlowError.signedOut) { _ = try await session.loadHousehold() }
        #expect(session.screen == .signIn)
        #expect(session.me == nil)
        #expect(stub.cookies.cookies?.isEmpty ?? true)
    }

    // HTTPCookieStorage writes to disk lazily: an app killed right after signing out can find the
    // deleted cookie again at the next launch, and the server would still accept it.
    @Test func aCookieThatSurvivesSignOutIsDroppedAtTheNextLaunch() async throws {
        let stub = Stub(routes: [
            "/api/v1/auth/verify": .json(meJSON(), headers: ["Set-Cookie": authCookie]),
            "/api/v1/auth/logout": Reply(status: 200),
            "/api/v1/auth/me": .json(meJSON()),
        ])
        try await session(stub).verify(email: "a@example.com", code: "123456")
        await session(stub).signOut()
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": authCookie], for: URL(string: "http://stub.test")!) {
            stub.cookies.setCookie(cookie)
        }

        let relaunched = session(stub)
        await relaunched.start()
        #expect(stub.requests(to: "/api/v1/auth/me").last?.value(forHTTPHeaderField: "Cookie") == nil)

        // Signing in again ends that: the next launch keeps the new session.
        try await relaunched.verify(email: "a@example.com", code: "123456")
        await session(stub).start()
        #expect(stub.requests(to: "/api/v1/auth/me").last?.value(forHTTPHeaderField: "Cookie") == "babytabs_auth=session-abc")
    }

    @Test(arguments: [Reply(status: 200), .problem(status: 500)])
    func signOutClearsTheSessionEvenWhenTheServerFails(logout: Reply) async throws {
        let stub = Stub(routes: [
            "/api/v1/auth/verify": .json(meJSON(), headers: ["Set-Cookie": authCookie]),
            "/api/v1/auth/logout": logout,
            "/api/v1/auth/me": .json(meJSON()),
        ])
        let session = session(stub)
        try await session.verify(email: "a@example.com", code: "123456")
        await session.signOut()
        #expect(session.screen == .signIn)
        #expect(stub.cookies.cookies?.isEmpty ?? true)
        #expect(stub.requests(to: "/api/v1/auth/logout").count == 1)

        // The CSRF token went with the session: the next mutation fetches a fresh one.
        let before = stub.requests(to: "/api/v1/auth/antiforgery").count
        try await session.saveProfile(name: "Ann", language: "en")
        #expect(stub.requests(to: "/api/v1/auth/antiforgery").count == before + 1)
    }
}
