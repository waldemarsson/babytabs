import Foundation
import Observation

/// The Settings household screen's state (PWA `routes/settings/household/+page.svelte`): members,
/// invite code, tracking preferences and the danger zone. The Babies list reads its household too.
@Observable
final class SettingsStore {
    private(set) var household: Household?
    /// The household couldn't load at all.
    private(set) var loadError: FlowError?
    /// The last refused member, invite or danger-zone action, shown under the invite card.
    private(set) var error: FlowError?
    private(set) var preferencesFailed = false
    private(set) var savingPreferences = false
    private(set) var rotating = false
    private(set) var removingUserId: UUID?
    private(set) var leaving = false
    private(set) var deleting = false

    @ObservationIgnored let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    var isAdmin: Bool {
        household?.members.first { $0.userId == session.me?.id }?.isAdmin ?? false
    }

    var isSoleMember: Bool { household?.members.count == 1 }
    var canDelete: Bool { isAdmin && isSoleMember }

    func load() async {
        do throws(FlowError) {
            household = try await session.loadHousehold()
            loadError = nil
        } catch {
            if household == nil { loadError = error.message == nil ? nil : error }
        }
    }

    /// Optimistic, like the PWA: the switch flips at once and the previous set comes back if the
    /// save fails, with the generic message rather than the server's (spec A3).
    func setPreferences(_ next: HouseholdPreferences) async {
        guard !savingPreferences, let previous = household?.preferences, next != previous else { return }
        household?.preferences = next
        preferencesFailed = false
        savingPreferences = true
        do throws(FlowError) {
            household = try await session.savePreferences(next)
        } catch {
            household?.preferences = previous
            preferencesFailed = error.message != nil
        }
        savingPreferences = false
    }

    func rotate() async {
        guard !rotating else { return }
        rotating = true
        error = nil
        do throws(FlowError) {
            let code = try await session.rotateInviteCode()
            household?.inviteCode = code
        } catch {
            await failed(error)
        }
        rotating = false
    }

    func remove(_ userId: UUID) async {
        guard removingUserId == nil else { return }
        removingUserId = userId
        error = nil
        do throws(FlowError) {
            try await session.removeMember(userId: userId)
            await load()
        } catch {
            await failed(error)
        }
        removingUserId = nil
    }

    /// Success re-routes to onboarding's household step.
    func leave() async {
        guard !leaving else { return }
        leaving = true
        error = nil
        do throws(FlowError) {
            try await session.leaveHousehold()
        } catch {
            await failed(error)
        }
        leaving = false
    }

    /// Success re-routes to onboarding's household step.
    func delete() async {
        guard !deleting else { return }
        deleting = true
        error = nil
        do throws(FlowError) {
            try await session.deleteHousehold()
        } catch {
            await failed(error)
        }
        deleting = false
    }

    /// Shows the refusal and re-reads the household, which may have changed under us (spec edge
    /// case: someone joined before Delete).
    private func failed(_ error: FlowError) async {
        self.error = error.message == nil ? nil : error
        await load()
    }
}
