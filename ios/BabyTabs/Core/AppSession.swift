import Foundation
import Observation

/// The signed-in user and the screen the app shows, mirroring the PWA's `post-login.ts` and
/// `guard.ts`. Screens call its actions; every action that fails throws the `FlowError` to show,
/// and any 401 from an authenticated call signs out locally before it is thrown.
@Observable
final class AppSession {
    private(set) var screen = Screen.launching
    private(set) var me: Me?
    @ObservationIgnored private let client: APIClient
    /// The device's network, for the offline banner and the controls it disables.
    @ObservationIgnored let connectivity: Connectivity
    /// Bounds the unreachable screen's automatic recoveries for the life of the process.
    @ObservationIgnored let recoveryGuard = AutoRecoverGuard()
    @ObservationIgnored private let language: LanguageSetting
    /// The invite screen follows the first baby only on the create path, not on resume or join.
    @ObservationIgnored private var createdHousehold = false

    /// HTTPCookieStorage writes to disk lazily, so an app killed right after signing out can find
    /// the deleted cookie again, and the server would still accept it. UserDefaults hands the
    /// marker to cfprefsd at once; until the next sign-in, every launch drops the cookies again.
    @ObservationIgnored private let defaults: UserDefaults
    private static let signedOutKey = "babytabs-signed-out"

    init(client: APIClient, language: LanguageSetting, defaults: UserDefaults = .standard, connectivity: Connectivity = Connectivity()) {
        self.client = client
        self.connectivity = connectivity
        self.language = language
        self.defaults = defaults
    }

    /// The launch check, and "Try again" on the unreachable screen: cookies are kept either way.
    func start() async {
        screen = .launching
        if defaults.bool(forKey: Self.signedOutKey) {
            await client.clearSession()
        }
        do {
            adopt(try await client.me())
        } catch APIError.signedOut {
            screen = .signIn
        } catch let error as APIError {
            screen = .unreachable(error)
        } catch {
            screen = .unreachable(.decoding)
        }
    }

    /// One `/health/live` check: true only when the API answered 2xx.
    func probe() async -> Bool {
        await client.probe()
    }

    /// A read failed with no response. Mid-session, that moves to the unreachable screen only once
    /// a probe confirms it (PWA `guard.ts`), and never while the device is offline: the screen
    /// then keeps what it shows, under the offline banner. Returns whether it moved.
    func escalateIfUnreachable(_ error: FlowError) async -> Bool {
        guard error == .unreachable, connectivity.isOnline, await !probe() else { return false }
        // Signed out meanwhile (a 401 elsewhere): stay on sign-in.
        guard screen != .signIn else { return false }
        // The code is a stand-in: `FlowError` doesn't keep it, and the screen only reads the case.
        screen = .unreachable(.unreachable(.cannotConnectToHost))
        return true
    }

    func requestCode(email: String) async throws(FlowError) {
        do {
            try await client.requestLoginCode(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            throw FlowError.requestCode(error)
        }
    }

    func verify(email: String, code: String) async throws(FlowError) {
        do {
            let me = try await client.verifyLoginCode(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                code: OnboardingRules.normalizeLoginCode(code)
            )
            defaults.removeObject(forKey: Self.signedOutKey)
            adopt(me)
        } catch {
            throw FlowError.verify(error)
        }
    }

    func saveProfile(name: String, language code: String) async throws(FlowError) {
        adopt(try await authenticated(FlowError.general) { try await $0.updateMe(name: name, language: code) })
    }

    func createHousehold() async throws(FlowError) {
        _ = try await authenticated(FlowError.general) { try await $0.createHousehold() }
        createdHousehold = true
        screen = .addBaby
    }

    func showJoin() {
        screen = .join
    }

    func showHousehold() {
        screen = .household
    }

    func join(code: String) async throws(FlowError) {
        let household = try await authenticated(FlowError.join) { try await $0.joinHousehold(code: code) }
        screen = OnboardingRules.route(afterJoining: household)
    }

    func addBaby(_ baby: NewBaby) async throws(FlowError) {
        try await authenticated(FlowError.addBaby) { try await $0.addBaby(baby) }
        screen = createdHousehold ? .invite : .home
        createdHousehold = false
    }

    /// The household for the invite and home screens. A 404 means it is gone (left or deleted
    /// elsewhere): re-route from `/auth/me` like the PWA's guards.
    func loadHousehold() async throws(FlowError) -> Household {
        do throws(FlowError) {
            return try await authenticated(FlowError.general) { try await $0.currentHousehold() }
        } catch .failed(status: 404) {
            try await reroute()
            throw .conflict
        }
    }

    /// One day of Today: `/today` and `/events` for the same Stockholm `date`, together. A 401 signs
    /// out like every authenticated call.
    func loadDay(babyId: UUID, date: String) async throws(FlowError) -> (TodayResponse, [EventResponse]) {
        try await authenticated(FlowError.general) { client in
            async let today = client.today(babyId: babyId, date: date)
            async let events = client.events(babyId: babyId, date: date)
            return try await (today, events)
        }
    }

    func finishInvite() {
        screen = .home
    }

    /// Always ends signed out on this device, even when the server can't be told.
    func signOut() async {
        try? await client.logout()
        await clearLocalSession()
    }

    func adopt(_ me: Me) {
        self.me = me
        language.setLanguage(me.language)
        screen = OnboardingRules.route(me)
    }

    func reroute() async throws(FlowError) {
        adopt(try await authenticated(FlowError.general) { try await $0.me() })
    }

    /// Runs an authenticated call: a lost session signs out, a 409 re-routes from a fresh
    /// `/auth/me`; everything else is mapped for the screen by `map`.
    func authenticated<T>(_ map: (any Error) -> FlowError, _ call: (APIClient) async throws -> T) async throws(FlowError) -> T {
        do {
            return try await call(client)
        } catch {
            let flowError = map(error)
            switch flowError {
            case .signedOut:
                await clearLocalSession()
            case .conflict:
                try await reroute()
            default:
                break
            }
            throw flowError
        }
    }

    private func clearLocalSession() async {
        defaults.set(true, forKey: Self.signedOutKey)
        await client.clearSession()
        me = nil
        createdHousehold = false
        screen = .signIn
    }
}
