import CloudKit
import Foundation
import OSLog

/// Who a household is shared with, from its zone-wide `CKShare`.
nonisolated struct SharingSummary: Equatable, Sendable {
    var ownerName: String?
    var caregiverNames: [String]

    init(ownerName: String? = nil, caregiverNames: [String] = []) {
        self.ownerName = ownerName
        self.caregiverNames = caregiverNames
    }

    init(share: CKShare) {
        ownerName = Self.name(of: share.owner)
        caregiverNames = share.participants
            .filter { $0.role != .owner && $0.acceptanceStatus != .removed }
            .compactMap(Self.name(of:))
    }

    private static func name(of participant: CKShare.Participant) -> String? {
        let identity = participant.userIdentity
        if let components = identity.nameComponents {
            let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
            if !name.isEmpty { return name }
        }
        return identity.lookupInfo?.emailAddress ?? identity.lookupInfo?.phoneNumber
    }
}

extension CloudSyncManager {
    private static let shareLog = Logger(subsystem: "com.narvallabs.babytabs", category: "CloudSharing")

    /// Sync is off for UI tests and CI (`-babytabs-disable-sync`) and inside unit tests, which have
    /// no iCloud account or provisioning.
    static var isDisabled: Bool {
        let process = ProcessInfo.processInfo
        return process.arguments.contains("-babytabs-disable-sync")
            || process.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Sync for this app run. Debug UI tests can fix the iCloud account status with
    /// `-babytabs-sync-status noAccount`, because a test simulator's iCloud daemon may never answer.
    static func make(store: LocalStore) -> CloudSyncManager {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "babytabs-sync-status") == "noAccount" {
            return CloudSyncManager(store: store, transports: [:], accountStatus: { .noAccount })
        }
        #endif
        return live(store: store)
    }

    /// A tapped invite link: joins the share, then switches to it (`handleAcceptedShare`).
    func acceptShare(_ metadata: CKShare.Metadata) async {
        guard let container else { return }
        do {
            _ = try await container.accept(metadata)
        } catch {
            Self.shareLog.error("Accepting share failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        await handleAcceptedShare(zoneID: metadata.share.recordID.zoneID)
    }

    /// The active household's share, or an empty summary when it isn't shared.
    func sharingSummary() async -> SharingSummary? {
        guard let container, status == .available,
              let household = try? store.activeHousehold(),
              let scope = CloudScope(rawValue: household.zoneScope)
        else { return nil }
        let database = scope == .private ? container.privateCloudDatabase : container.sharedCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: CloudRecordMapper.zoneID(for: household))
        guard let share = try? await database.record(for: shareID) as? CKShare else { return SharingSummary() }
        return SharingSummary(share: share)
    }

    /// The zone-wide share for the owner's household, created on first invite. Sharing the zone
    /// shares every baby, event and leap mark in it, now and later.
    func shareForInvite(title: String) async throws -> (CKShare, CKContainer) {
        guard let container,
              let household = try store.activeHousehold(),
              household.zoneScope == CloudScope.private.rawValue
        else { throw CKError(.notAuthenticated) }
        // The zone has to exist on the server before it can be shared.
        try await syncPrivateNow()
        let database = container.privateCloudDatabase
        let zoneID = CloudRecordMapper.zoneID(for: household)
        if let existing = try? await database.record(for: CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)) as? CKShare {
            return (existing, container)
        }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = title
        share.publicPermission = .none
        // UICloudSharingController needs the saved copy: it carries the URL and change tag.
        let (results, _) = try await database.modifyRecords(saving: [share], deleting: [])
        guard let result = results[share.recordID] else { throw CKError(.internalError) }
        guard let saved = try result.get() as? CKShare else { throw CKError(.internalError) }
        return (saved, container)
    }
}
