import Foundation
import Observation

/// The Settings household screen's state: tracking preferences and deleting the local household.
/// The Babies list reads its household here too.
@Observable
final class SettingsStore {
    private(set) var household: Household?
    /// The household couldn't load at all.
    private(set) var loadError: FlowError?
    /// The last failed household action.
    private(set) var error: FlowError?
    private(set) var preferencesFailed = false
    private(set) var savingPreferences = false
    private(set) var deleting = false

    @ObservationIgnored let session: AppSession

    init(session: AppSession) {
        self.session = session
    }

    func load() async {
        do throws(FlowError) {
            household = try await session.loadHousehold()
            loadError = nil
        } catch {
            if household == nil { loadError = error.message == nil ? nil : error }
        }
    }

    /// Optimistic: the switch flips at once and reverts if saving fails.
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

    /// Wipes the local household and routes back to onboarding.
    func delete() async {
        guard !deleting else { return }
        deleting = true
        error = nil
        do throws(FlowError) {
            try await session.deleteHousehold()
        } catch {
            self.error = error.message == nil ? nil : error
            await load()
        }
        deleting = false
    }
}
