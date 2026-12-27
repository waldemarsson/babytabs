import BabyTabsCore
import CloudKit
import Foundation
import Testing

@testable import BabyTabs

/// Records the private database calls an invite makes, in order.
@MainActor
final class StubShareDatabase: CloudShareDatabase {
    var calls: [String] = []
    var existing: CKShare?
    var zoneError: (any Error)?
    var saveError: (any Error)?

    func saveZone(_ id: CKRecordZone.ID) async throws {
        calls.append("saveZone \(id.zoneName)")
        if let zoneError { throw zoneError }
    }

    func fetchShare(_ id: CKRecord.ID) async throws -> CKShare? {
        calls.append("fetchShare \(id.recordName)")
        return existing
    }

    func saveShare(_ share: CKShare) async throws -> CKShare {
        calls.append("saveShare")
        if let saveError { throw saveError }
        return share
    }
}

/// Creating the invite share (SWF-47): the zone is saved first, an existing share is reused, and
/// failures are logged with CloudKit's per-item cause before they reach Settings.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CloudInviteTests {
    private let database = StubShareDatabase()

    /// An owner with one baby, synced to an in-memory cloud, inviting through `database`.
    private func owner() async throws -> (env: LocalTestEnv, manager: CloudSyncManager, zoneID: CKRecordZone.ID) {
        let env = try LocalTestEnv()
        try env.seedBaby(name: "Invite Baby")
        let manager = CloudSyncManager(
            store: env.store,
            transports: [.private: InMemoryCloudTransport(cloud: InMemoryCloud(), peer: "Alex", scope: .private)],
            shareDatabase: database,
            accountStatus: { .available }
        )
        await manager.start()
        let household = try #require(try env.store.activeHousehold())
        return (env, manager, CloudRecordMapper.zoneID(for: household))
    }

    /// `cloudkit.share` missing from the Production schema: the save fails per record.
    private func productionSchemaError(for zoneID: CKRecordZone.ID) -> CKError {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let cause = CKError(
            .invalidArguments,
            userInfo: [NSLocalizedDescriptionKey: "Cannot create new type cloudkit.share in production schema"])
        return CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [shareID: cause]])
    }

    @Test func newShareIsCreatedAfterTheZoneIsSaved() async throws {
        let (_, manager, zoneID) = try await owner()

        let share = try await manager.inviteShare(title: "Our household")

        #expect(
            database.calls == ["saveZone \(zoneID.zoneName)", "fetchShare \(CKRecordNameZoneWideShare)", "saveShare"])
        #expect(share.recordID.zoneID == zoneID)
        #expect(share[CKShare.SystemFieldKey.title] as? String == "Our household")
        #expect(share.publicPermission == .none)
    }

    @Test func existingShareIsReused() async throws {
        let (_, manager, zoneID) = try await owner()
        let existing = CKShare(recordZoneID: zoneID)
        database.existing = existing

        let share = try await manager.inviteShare(title: "Our household")

        #expect(share === existing)
        #expect(database.calls == ["saveZone \(zoneID.zoneName)", "fetchShare \(CKRecordNameZoneWideShare)"])
    }

    @Test func zoneSaveFailureStopsBeforeTheShare() async throws {
        let (_, manager, _) = try await owner()
        database.zoneError = CKError(.networkFailure)

        await #expect(throws: CKError(.networkFailure)) { try await manager.inviteShare(title: "Our household") }
        #expect(database.calls.count == 1)
    }

    @Test func shareSaveFailureIsRethrown() async throws {
        let (_, manager, zoneID) = try await owner()
        database.saveError = productionSchemaError(for: zoneID)

        let error = await #expect(throws: CKError.self) { try await manager.inviteShare(title: "Our household") }
        #expect(error?.code == .partialFailure)
    }

    @Test func participantCannotInviteAndTouchesNothing() async throws {
        let (env, manager, _) = try await owner()
        try #require(try env.store.activeHousehold()).zoneScope = CloudScope.shared.rawValue

        await #expect(throws: CKError(.notAuthenticated)) { try await manager.inviteShare(title: "Our household") }
        #expect(database.calls.isEmpty)
    }

    @Test func diagnosticsUnwrapPartialFailures() throws {
        let zoneID = CKRecordZone.ID(zoneName: "household-test", ownerName: CKCurrentUserDefaultName)

        let line = CloudSyncManager.diagnostics(for: productionSchemaError(for: zoneID))

        #expect(line.contains("CKError \(CKError.Code.partialFailure.rawValue)"))
        #expect(line.contains(CKRecordNameZoneWideShare))
        #expect(line.contains("CKError \(CKError.Code.invalidArguments.rawValue)"))
        #expect(line.contains("Cannot create new type cloudkit.share in production schema"))
    }

    /// The household ID is the baby monitor's key material, so it stays out of public log lines (SWF-155).
    @Test func diagnosticsCutHouseholdAndRecordIds() {
        let household = "FD1D0F6C-5A0B-4B43-9E7E-0B7F5D0A1C2E"
        let zoneID = CKRecordZone.ID(zoneName: "household-\(household)", ownerName: CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: household.lowercased(), zoneID: zoneID)
        let item = CKError(
            .unknownItem, userInfo: [NSLocalizedDescriptionKey: "Error saving record \(recordID) to server"])
        let line = CloudSyncManager.diagnostics(
            for: CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [recordID: item]]))
        #expect(line.contains("household-<id>"))
        #expect(!line.lowercased().contains(household.lowercased()))
    }

    /// Reading a pasted link's invite fails per link (SWF-198).
    @Test func diagnosticsCutInviteLinks() throws {
        let url = try #require(URL(string: "https://www.icloud.com/share/0abcDEF#BabyTabs"))
        let item = CKError(.unknownItem, userInfo: [NSLocalizedDescriptionKey: "No share at \(url)"])
        let line = CloudSyncManager.diagnostics(
            for: CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [url: item]]))
        #expect(line.contains("<link>"))
        #expect(!line.contains("0abcDEF"))
    }

    @Test func diagnosticsDescribePlainErrors() {
        let line = CloudSyncManager.diagnostics(
            for: CKError(
                .networkFailure, userInfo: [NSLocalizedDescriptionKey: "The Internet connection appears to be offline."]
            ))
        #expect(line.contains("CKError \(CKError.Code.networkFailure.rawValue)"))
        #expect(line.contains("The Internet connection appears to be offline."))

        let other = CloudSyncManager.diagnostics(for: CocoaError(.fileNoSuchFile))
        #expect(!other.isEmpty)
    }

    @Test func settingsInviteFailureResetsState() async throws {
        let (env, manager, zoneID) = try await owner()
        database.saveError = productionSchemaError(for: zoneID)
        let settings = SettingsStore(session: AppSession(store: env.store, profile: env.profile, sync: manager))

        await settings.prepareInvite(title: "Our household")

        #expect(settings.inviteFailed)
        #expect(!settings.preparingInvite)
        #expect(settings.invite == nil)
        #expect(database.calls.last == "saveShare")
    }

    @Test(arguments: [
        CKError.Code.networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited,
        .zoneBusy, .notAuthenticated, .accountTemporarilyUnavailable, .quotaExceeded,
    ])
    func transientZoneSaveFailuresAreRetried(_ code: CKError.Code) {
        #expect(CKSyncEngineTransport.retriesZoneSave(after: CKError(code)))
    }

    @Test(arguments: [CKError.Code.invalidArguments, .permissionFailure, .badContainer, .internalError])
    func permanentZoneSaveFailuresAreDropped(_ code: CKError.Code) {
        #expect(!CKSyncEngineTransport.retriesZoneSave(after: CKError(code)))
    }
}
