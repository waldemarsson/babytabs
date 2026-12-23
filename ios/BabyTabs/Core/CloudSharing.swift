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
    static let shareLog = Logger(subsystem: "com.narvallabs.babytabs", category: "CloudSharing")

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
            Self.shareLog.error("Accepting share failed: \(Self.diagnostics(for: error), privacy: .public)")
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
        let shareID = CKRecord.ID(
            recordName: CKRecordNameZoneWideShare, zoneID: CloudRecordMapper.zoneID(for: household))
        guard let share = try? await database.record(for: shareID) as? CKShare else { return SharingSummary() }
        return SharingSummary(share: share)
    }

    /// The zone-wide share for the owner's household, created on first invite. Sharing the zone
    /// shares every baby, event and leap mark in it, now and later.
    func shareForInvite(title: String) async throws -> (CKShare, CKContainer) {
        let share = try await inviteShare(title: title)
        guard let container else { throw CKError(.notAuthenticated) }
        return (share, container)
    }

    /// `shareForInvite` without the container, so tests can run it against a stub database.
    func inviteShare(title: String) async throws -> CKShare {
        guard let database = shareDatabase,
            let household = try store.activeHousehold(),
            household.zoneScope == CloudScope.private.rawValue
        else { throw CKError(.notAuthenticated) }
        let zoneID = CloudRecordMapper.zoneID(for: household)
        do {
            // The zone has to exist on the server before it can be shared. The sync engine's own
            // zone save may not have run or may have failed; saving an existing zone is a no-op.
            try await database.saveZone(zoneID)
            try await syncPrivateNow()
            if let existing = try await database.fetchShare(
                CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID))
            {
                return existing
            }
            let share = CKShare(recordZoneID: zoneID)
            share[CKShare.SystemFieldKey.title] = title
            share.publicPermission = .none
            return try await database.saveShare(share)
        } catch {
            Self.shareLog.error("Creating the invite share failed: \(Self.diagnostics(for: error), privacy: .public)")
            throw error
        }
    }

    /// One line for the log: the error's code and description, plus each per-item error a
    /// `partialFailure` wraps (that's where CloudKit puts the real cause of a failed save). CloudKit names
    /// records and zones in there; their IDs are cut, because the household's is the monitor's key (SWF-155).
    nonisolated static func diagnostics(for error: any Error) -> String {
        describe(error).replacing(
            /[0-9A-F]{8}-(?:[0-9A-F]{4}-){3}[0-9A-F]{12}/.ignoresCase(), with: "<id>")
    }

    private nonisolated static func describe(_ error: any Error) -> String {
        guard let error = error as? CKError else { return "\(type(of: error)): \(error.localizedDescription)" }
        var line = "CKError \(error.code.rawValue): \(error.localizedDescription)"
        if let partial = error.partialErrorsByItemID, !partial.isEmpty {
            line += " — " + partial.map { "\($0.key): \(describe($0.value))" }.sorted().joined(separator: "; ")
        }
        return line
    }
}

/// The private database calls `inviteShare` makes.
protocol CloudShareDatabase {
    func saveZone(_ id: CKRecordZone.ID) async throws
    /// `nil` when the zone has no share yet.
    func fetchShare(_ id: CKRecord.ID) async throws -> CKShare?
    /// Returns the saved copy: `UICloudSharingController` needs its URL and change tag.
    func saveShare(_ share: CKShare) async throws -> CKShare
}

extension CKDatabase: CloudShareDatabase {
    func saveZone(_ id: CKRecordZone.ID) async throws {
        _ = try await save(CKRecordZone(zoneID: id))
    }

    func fetchShare(_ id: CKRecord.ID) async throws -> CKShare? {
        do {
            return try await record(for: id) as? CKShare
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func saveShare(_ share: CKShare) async throws -> CKShare {
        let (results, _) = try await modifyRecords(saving: [share], deleting: [])
        guard let result = results[share.recordID] else { throw CKError(.internalError) }
        guard let saved = try result.get() as? CKShare else { throw CKError(.internalError) }
        return saved
    }
}
