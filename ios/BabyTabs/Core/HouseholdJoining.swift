import BabyTabsCore
import CloudKit
import Foundation
import OSLog

/// Joining another caregiver's household as the screens show it (SWF-198).
enum JoinState: Equatable {
    case joining
    case failed(JoinFailure)
}

/// Why joining a household didn't work.
nonisolated enum JoinFailure: Error, Equatable, CaseIterable {
    /// No connection, or iCloud is unavailable for now.
    case connection
    case noAccount, restricted
    /// Withdrawn, or meant for another Apple Account.
    case inviteUnusable
    case ownInvite, notAnInvite
    case other

    var canRetry: Bool {
        switch self {
        case .connection, .noAccount, .restricted, .other: true
        case .inviteUnusable, .ownInvite, .notAnInvite: false
        }
    }

    init(_ error: any Error, status: CloudSyncManager.Status) {
        if let failure = error as? JoinFailure {
            self = failure
            return
        }
        if error is URLError {
            self = .connection
            return
        }
        self =
            switch Self.cause(of: error)?.code {
            case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy,
                .accountTemporarilyUnavailable:
                .connection
            case .notAuthenticated: status == .restricted ? .restricted : .noAccount
            case .managedAccountRestricted: .restricted
            case .unknownItem, .zoneNotFound, .userDeletedZone, .permissionFailure: .inviteUnusable
            default: .other
            }
    }

    /// The failure of the one share asked about, which CloudKit may wrap in a `partialFailure`.
    static func cause(of error: any Error) -> CKError? {
        guard let error = error as? CKError else { return nil }
        guard error.code == .partialFailure, let item = error.partialErrorsByItemID?.values.first else { return error }
        return cause(of: item)
    }
}

/// What joining needs from a `CKShare.Metadata`, which tests can't create.
struct HouseholdInvite {
    let zoneName: String
    var containerIdentifier = CloudSyncManager.containerIdentifier
    var isOwn = false
    var isAccepted = false
    var url: URL?
    let accept: () async throws -> Void
}

extension HouseholdInvite {
    init(_ metadata: CKShare.Metadata, container: CKContainer) {
        self.init(
            zoneName: metadata.share.recordID.zoneID.zoneName, containerIdentifier: metadata.containerIdentifier,
            isOwn: metadata.participantRole == .owner, isAccepted: metadata.participantStatus == .accepted,
            url: metadata.share.url, accept: { _ = try await container.accept(metadata) })
    }
}

extension CloudSyncManager {
    /// A tapped link: iOS has already read the invite.
    func join(_ invite: HouseholdInvite) async {
        await attemptJoin { [weak self] in try await self?.accept(invite) }
    }

    /// Pasted text with an invite link somewhere in it.
    func join(pasted text: String) async {
        await attemptJoin { [weak self] in
            guard let self else { return }
            guard let url = InviteLink.find(in: text) else { throw JoinFailure.notAnInvite }
            try await letSystemVerify(url) { try await self.accept(self.fetchInvite(url)) }
        }
    }

    func retryJoin() async {
        guard let lastJoin else { return }
        await attemptJoin(lastJoin)
    }

    /// Accepted before a restart, but the household hasn't arrived.
    func resumeJoin() async {
        guard let zoneName = store.pendingJoinZone else {
            join = nil
            return
        }
        await attemptJoin { [weak self] in try await self?.fetchJoinedHousehold(zoneName: zoneName) }
    }

    /// The failure has been read. An accepted household still opens when it arrives.
    func dismissJoinFailure() {
        if join != .joining { join = nil }
    }

    /// Every way in ends here, so none can fail without saying so.
    private func attemptJoin(_ steps: @escaping () async throws -> Void) async {
        joinAttempts += 1
        let attempt = joinAttempts
        lastJoin = steps
        join = .joining
        let done = backgroundTime()
        defer { done() }
        var failure: JoinFailure?
        do {
            if !isActive { await refreshAccountStatus() }
            switch status {
            case .available, .quotaExceeded: try await steps()
            case .noAccount: throw JoinFailure.noAccount
            case .restricted: throw JoinFailure.restricted
            case .starting, .temporarilyUnavailable: throw JoinFailure.connection
            }
        } catch {
            Self.shareLog.error("Joining a household failed: \(Self.diagnostics(for: error), privacy: .public)")
            failure = JoinFailure(error, status: status)
        }
        guard attempt == joinAttempts else { return }
        join = failure.map(JoinState.failed)
    }

    private func accept(_ invite: HouseholdInvite) async throws {
        guard invite.containerIdentifier == Self.containerIdentifier else { throw JoinFailure.notAnInvite }
        guard !invite.isOwn else { throw JoinFailure.ownInvite }
        let wasHere = sharedHousehold(zoneName: invite.zoneName) != nil
        if !invite.isAccepted {
            guard try await letSystemVerify(invite.url, invite.accept) else { return }
        }
        if wasHere, let household = sharedHousehold(zoneName: invite.zoneName) { return show(household) }
        store.pendingJoinZone = invite.zoneName
        try await fetchJoinedHousehold(zoneName: invite.zoneName)
    }

    /// iCloud may have to check that the invite's email or phone number is this person's. Opening the link
    /// lets iOS ask, and it then hands the app the invite like a tapped one: no failure. False when it did.
    @discardableResult
    private func letSystemVerify(_ url: URL?, _ step: () async throws -> Void) async throws -> Bool {
        do {
            try await step()
            return true
        } catch {
            guard JoinFailure.cause(of: error)?.code == .participantMayNeedVerification, let url,
                await openLink(url)
            else { throw error }
            return false
        }
    }
}
