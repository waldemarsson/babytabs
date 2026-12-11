import BabyTabsCore
import CloudKit
import Foundation
import OSLog
import Observation

/// The Settings household screen's state: iCloud sync and sharing, tracking preferences, and
/// deleting or leaving the household. The Babies list reads its household here too.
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
    /// Who the household is shared with; `nil` until loaded or without iCloud.
    private(set) var sharing: SharingSummary?
    private(set) var preparingInvite = false
    private(set) var inviteFailed = false
    /// The share to present in `UICloudSharingController`.
    var invite: (share: CKShare, container: CKContainer)?

    @ObservationIgnored let session: AppSession

    /// iCloud can't move a household to another owner, so deleting it cuts every caregiver off.
    static let ownerDeleteWarning: LocalizedStringResource =
        "Delete this household? This removes all babies for everyone and cannot be undone. iCloud can’t pass the household to another caregiver, so everyone you shared it with loses access immediately."
    static let leaveWarning: LocalizedStringResource =
        "Leave this shared household? It disappears from this iPhone. The babies and everything logged stay with the other caregivers."

    var syncStatus: CloudSyncManager.Status? { session.sync?.status }
    /// Shared with this user by another caregiver, so they can leave it but not delete it.
    var isParticipant: Bool { session.isSharedHousehold }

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

    func loadSharing() async {
        sharing = await session.sync?.sharingSummary()
    }

    func prepareInvite(title: String) async {
        guard let sync = session.sync, !preparingInvite else { return }
        preparingInvite = true
        inviteFailed = false
        do {
            invite = try await sync.shareForInvite(title: title)
        } catch {
            CloudSyncManager.shareLog.error(
                "Invite failed: \(CloudSyncManager.diagnostics(for: error), privacy: .public)")
            inviteFailed = true
        }
        preparingInvite = false
    }

    /// Leaves a household another caregiver shared and routes back to onboarding.
    func leave() {
        session.leaveSharedHousehold()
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
