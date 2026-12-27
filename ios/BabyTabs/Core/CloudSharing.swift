import CloudKit
import Foundation
import OSLog
import SwiftData

/// Everyone but this user in a household, from its zone-wide `CKShare`.
nonisolated struct SharingSummary: Equatable, Sendable {
    struct Person: Equatable, Sendable {
        enum Role: Sendable { case owner, member, invited }

        /// nil when iCloud knows no name, email or phone number.
        var name: String?
        var role: Role
    }

    var others: [Person] = []

    init(others: [Person] = []) {
        self.others = others
    }

    init(share: CKShare, isOwner: Bool) {
        let me = share.currentUserParticipant ?? (isOwner ? share.owner : nil)
        self.init(
            others: share.participants
                // CloudKit's `==` is "the same person", whatever their role.
                .filter { $0 != me }
                .compactMap { participant in
                    Self.role(participant.role, participant.acceptanceStatus).map {
                        Person(name: Self.name(of: participant), role: $0)
                    }
                })
    }

    /// nil for someone who was removed or left.
    static func role(_ role: CKShare.ParticipantRole, _ acceptance: CKShare.ParticipantAcceptanceStatus)
        -> Person.Role?
    {
        if role == .owner { return .owner }
        return switch acceptance {
        case .accepted: .member
        case .removed: nil
        default: .invited
        }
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

/// One row of Settings › Caregivers (SWF-183).
nonisolated struct Caregiver: Equatable, Sendable {
    enum Role: Sendable { case you, owner, member, invited }

    var name: String
    var role: Role

    /// You first, then the owner, then the rest. Without `sharing` (no iCloud, or still loading) only you.
    static func list(you: String?, sharing: SharingSummary?) -> [Caregiver] {
        let others = (sharing?.others ?? []).compactMap { person in
            person.name.map { name in
                let role: Role =
                    switch person.role {
                    case .owner: .owner
                    case .member: .member
                    case .invited: .invited
                    }
                return Caregiver(name: name, role: role)
            }
        }
        return [Caregiver(name: you ?? "", role: .you)] + others.filter { $0.role == .owner }
            + others.filter { $0.role != .owner }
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
    /// `-babytabs-sync-status noAccount`, because a test simulator's iCloud daemon may never answer, and
    /// captures can show a made-up shared household, as its `owner`, as someone who `joined`, or as an
    /// `otherHousehold` beside the one on Today. With that or `available`, `-babytabs-join` makes up how
    /// joining goes: `joining`, `failsSoon`, `question`, or a `JoinFailure`. `checking` never answers.
    static func make(store: LocalStore) -> CloudSyncManager {
        #if DEBUG
        let status = UserDefaults.standard.string(forKey: "babytabs-sync-status")
        switch status {
        case "noAccount":
            return CloudSyncManager(store: store, transports: [:], accountStatus: { .noAccount })
        case "owner":
            let manager = CloudSyncManager(store: store, transports: [:], accountStatus: { .available })
            manager.demoSharing = SharingSummary(others: [
                .init(name: "Mika", role: .member), .init(name: "sam@example.com", role: .invited),
            ])
            return manager
        case "joined":
            let manager = CloudSyncManager(store: store, transports: [:], accountStatus: { .available })
            manager.demoSharing = SharingSummary(others: [.init(name: "Mika", role: .owner)])
            try? store.activeHousehold()?.zoneScope = CloudScope.shared.rawValue
            return manager
        case "checking":
            // Never answers, so setup waits for as long as it ever does.
            return CloudSyncManager(
                store: store, transports: [:],
                accountStatus: {
                    try await Task.sleep(for: .seconds(3600))
                    return .couldNotDetermine
                })
        case "available", "otherHousehold":
            let manager = CloudSyncManager(store: store, transports: [:], accountStatus: { .available })
            if status == "otherHousehold" { manager.addDemoHousehold() }
            manager.showDemoJoin(UserDefaults.standard.string(forKey: "babytabs-join"))
            return manager
        default: break
        }
        #endif
        return live(store: store)
    }

    #if DEBUG
    private func addDemoHousehold() {
        guard (try? store.otherHouseholds())?.isEmpty == true else { return }
        let household = StoredHousehold(zoneScope: CloudScope.shared.rawValue, zoneName: "household-demo")
        store.context.insert(household)
        store.context.insert(
            StoredBaby(householdId: household.id, name: "Elsa", birthDate: "2026-05-01", avatarColor: "peach"))
        try? store.context.save()
    }

    private func showDemoJoin(_ state: String?) {
        switch state {
        case nil: break
        case "joining":
            joinAttempts = 1
            join = .joining
        case "failsSoon":
            showDemoJoin("joining")
            Task {
                try? await Task.sleep(for: .seconds(6))
                join = .failed(.connection)
            }
        case "question": pendingShareSwitch = (try? store.otherHouseholds())?.first?.id
        default: join = JoinFailure.allCases.first { "\($0)" == state }.map(JoinState.failed)
        }
    }
    #endif

    /// A tapped invite link.
    func acceptShare(_ metadata: CKShare.Metadata) async {
        guard let container else { return }
        await join(HouseholdInvite(metadata, container: container))
    }

    /// The active household's share, or an empty summary when it isn't shared; nil without iCloud. Throws
    /// when iCloud can't be asked right now.
    func sharingSummary() async throws -> SharingSummary? {
        #if DEBUG
        if let demoSharing { return demoSharing }
        #endif
        guard let container, isActive,
            let household = try? store.activeHousehold(),
            let scope = CloudScope(rawValue: household.zoneScope)
        else { return nil }
        let database = scope == .private ? container.privateCloudDatabase : container.sharedCloudDatabase
        let shareID = CKRecord.ID(
            recordName: CKRecordNameZoneWideShare, zoneID: CloudRecordMapper.zoneID(for: household))
        guard let share = try await database.fetchShare(shareID) else { return SharingSummary() }
        return SharingSummary(share: share, isOwner: scope == .private)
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
    /// records, zones and shared links in there; IDs are cut, because the household's is the monitor's key (SWF-155).
    nonisolated static func diagnostics(for error: any Error) -> String {
        describe(error).replacing(
            /[0-9A-F]{8}-(?:[0-9A-F]{4}-){3}[0-9A-F]{12}/.ignoresCase(), with: "<id>"
        )
        // An invite link lets whoever it was sent to in (SWF-198).
        .replacing(/https?:\/\/[^\s"']+/, with: "<link>")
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
