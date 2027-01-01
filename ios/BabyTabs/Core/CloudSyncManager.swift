import BabyTabsCore
import CloudKit
import Foundation
import OSLog
import Observation
import SwiftData
import UIKit

/// Moves record changes between this device and one CloudKit database. Live: `CKSyncEngineTransport`;
/// tests use an in-memory server, so everything above this line runs without iCloud.
protocol CloudSyncTransport: AnyObject {
    var delegate: (any CloudSyncTransportDelegate)? { get set }
    func enqueue(saves: [CKRecord.ID])
    func enqueue(saveZone: CKRecordZone.ID)
    func enqueue(deleteZone: CKRecordZone.ID)
    func enqueue(deletes: [CKRecord.ID])
    func isPending(_ id: CKRecord.ID) -> Bool
    var hasPendingChanges: Bool { get }
    func sendChanges() async throws
    func fetchChanges() async throws
}

/// What a transport reports back; `CloudSyncManager` is the only implementation.
protocol CloudSyncTransportDelegate: AnyObject {
    func recordToSave(_ id: CKRecord.ID, scope: CloudScope) -> CKRecord?
    func didFetch(records: [CKRecord], deletions: [CKRecord.ID], scope: CloudScope)
    func didDeleteZone(_ zoneID: CKRecordZone.ID, scope: CloudScope)
    func didSend(saved: [CKRecord], failed: [(record: CKRecord, error: CKError)], scope: CloudScope)
    func didSend(deletedZones: [CKRecordZone.ID], scope: CloudScope)
    func accountChanged() async
    /// What waits to be sent may have changed outside a send.
    func pendingChangesChanged()
    /// A fetch or send cycle's bounds: the batches between them announce one remote change. The cycle
    /// isn't over until the finish returns: after a silent push iOS may then suspend the app.
    func willFetchChanges(scope: CloudScope)
    func didFinishFetchChanges(scope: CloudScope) async
    func willSendChanges(scope: CloudScope)
    func didFinishSendChanges(scope: CloudScope) async
}

/// Syncs the local SwiftData store with CloudKit: a private database for the household this user
/// owns and a shared database for one another caregiver shared. Local reads and writes never wait
/// for it; without an account it just stays idle.
@Observable
final class CloudSyncManager: CloudSyncTransportDelegate {
    nonisolated enum Status: Equatable {
        case starting, available, noAccount, restricted, temporarilyUnavailable, quotaExceeded
    }

    private(set) var status = Status.starting
    /// Something logged or changed here hasn't reached iCloud yet (SWF-183).
    private(set) var hasUnsentChanges = false
    /// The last sync couldn't reach iCloud: `status` is about the account and stays `available` offline.
    private(set) var isUnreachable = false
    /// An accepted shared household waiting for the user to confirm switching to it.
    var pendingShareSwitch: UUID?
    /// The shared household was removed by its owner (stopped sharing or removed this caregiver).
    var sharedHouseholdRemoved = false

    /// Joining another caregiver's household, or why it didn't work (SWF-198); nil when there is nothing to say.
    var join: JoinState? {
        didSet { if join != oldValue { onJoinChange() } }
    }
    @ObservationIgnored var onJoinChange: () -> Void = {}
    /// What Try again runs (`HouseholdJoining.swift`).
    @ObservationIgnored var lastJoin: (() async throws -> Void)?
    /// Only the latest attempt reports how it went.
    @ObservationIgnored var joinAttempts = 0
    @ObservationIgnored let fetchInvite: (URL) async throws -> HouseholdInvite
    @ObservationIgnored let openLink: (URL) async -> Bool
    /// This run has seen everything in the private database, so an own household without babies really is empty.
    @ObservationIgnored private var hasFetchedPrivate = false

    #if DEBUG
    /// Captures only (`make`).
    @ObservationIgnored var demoSharing: SharingSummary?
    #endif
    @ObservationIgnored let store: LocalStore
    @ObservationIgnored let container: CKContainer?
    @ObservationIgnored private let transports: [CloudScope: any CloudSyncTransport]
    @ObservationIgnored private let accountStatus: () async throws -> CKAccountStatus
    /// The private database calls behind invites; tests pass a stub, live runs the container's.
    @ObservationIgnored let shareDatabase: (any CloudShareDatabase)?
    /// Remote data landed: the visible screen should reload. Once per fetch or send cycle, `syncNow`
    /// or accepted share, however many batches it took (SWF-113).
    @ObservationIgnored var onRemoteChange: () -> Void = {}
    /// Waits for what `onRemoteChange` started outside the app (the Lock Screen card).
    @ObservationIgnored var finishRemoteChange: () async -> Void = {}
    /// Asks iOS for time to finish in the background; returns the call that gives it back.
    @ObservationIgnored let backgroundTime: () -> () -> Void
    @ObservationIgnored private var sendTask: Task<Void, Never>?
    @ObservationIgnored private var sendAgain = false
    /// One immediate re-send per local change; a record that keeps conflicting is left to the engine's
    /// schedule, never a loop.
    @ObservationIgnored private var mayResendConflict = false
    /// Changed since the engine last took a copy to send. The engine's pending list can't tell: it holds each
    /// record once, and drops it when a save succeeds, whatever changed meanwhile (SWF-222).
    @ObservationIgnored private var changedSinceSend: Set<CKRecord.ID> = []
    @ObservationIgnored private var activeFetches: Set<CloudScope> = []
    @ObservationIgnored private var activeSends: Set<CloudScope> = []
    @ObservationIgnored private var coalesceDepth = 0
    @ObservationIgnored private var pendingRemoteChange = false

    private static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "CloudSync")

    init(
        store: LocalStore,
        transports: [CloudScope: any CloudSyncTransport],
        container: CKContainer? = nil,
        shareDatabase: (any CloudShareDatabase)? = nil,
        backgroundTime: @escaping () -> () -> Void = { {} },
        fetchInvite: @escaping (URL) async throws -> HouseholdInvite = { _ in throw JoinFailure.other },
        openLink: @escaping (URL) async -> Bool = { _ in false },
        accountStatus: @escaping () async throws -> CKAccountStatus
    ) {
        self.store = store
        self.transports = transports
        self.container = container
        self.shareDatabase = shareDatabase ?? container?.privateCloudDatabase
        self.backgroundTime = backgroundTime
        self.accountStatus = accountStatus
        self.fetchInvite = fetchInvite
        self.openLink = openLink
        // Accepted before a restart. With babies on Today it arrives quietly instead.
        if store.pendingJoinZone != nil, (try? store.household())?.babies.isEmpty != false { join = .joining }
        for transport in transports.values { transport.delegate = self }
        // From the start, not `start()`: a Stop that launched the app can land before it.
        store.observeLocalChanges { [weak self] models in self?.localChanged(models) }
    }

    var isActive: Bool { status == .available || status == .quotaExceeded }

    func start() async {
        let done = backgroundTime()
        await refreshAccountStatus()
        if join == .joining, joinAttempts == 0 { await resumeJoin() }
        done()
    }

    func refreshAccountStatus() async {
        let next: Status
        do {
            next =
                switch try await accountStatus() {
                case .available: .available
                case .noAccount: .noAccount
                case .restricted: .restricted
                default: .temporarilyUnavailable
                }
        } catch {
            Self.log.error("Account status failed: \(error.localizedDescription, privacy: .public)")
            next = .temporarilyUnavailable
        }
        let wasActive = isActive
        if !(next == .available && status == .quotaExceeded) { status = next }
        if isActive && !wasActive {
            // Also starts both engines (and their push subscriptions) and pulls what other
            // devices changed, even when nothing local is waiting to upload.
            enqueueUnsynced()
            enqueueWaiting()
            await syncNow()
            if case .failed(let failure) = join, failure.canRetry { await retryJoin() }
        }
    }

    /// Sends pending changes and fetches remote ones on both databases.
    func syncNow() async {
        guard isActive else { return }
        var unreachable = false
        await coalescingRemoteChanges {
            for scope in CloudScope.allCases {
                do {
                    try await transports[scope]?.sendChanges()
                    try await transports[scope]?.fetchChanges()
                    switch scope {
                    case .private: hasFetchedPrivate = true
                    case .shared: finishJoin(everythingFetched: true)
                    }
                } catch {
                    if Self.isConnectionError(error) { unreachable = true }
                    Self.log.error(
                        "Sync \(scope.rawValue, privacy: .public) failed: \(Self.diagnostics(for: error), privacy: .public)"
                    )
                }
            }
        }
        isUnreachable = unreachable
        pendingChangesChanged()
    }

    private static func isConnectionError(_ error: any Error) -> Bool {
        switch (error as? CKError)?.code {
        case .networkFailure, .networkUnavailable, .serviceUnavailable: true
        default: false
        }
    }

    func pendingChangesChanged() {
        // Never asks while inactive: that would create the engines without an account.
        let waiting =
            isActive
            && (transports.values.contains(where: \.hasPendingChanges)
                || !SharedStorage.pendingSync(defaults: store.defaults).isEmpty)
        if waiting != hasUnsentChanges { hasUnsentChanges = waiting }
    }

    /// Back in the foreground: re-checks the account (it may have signed in or out in Settings)
    /// and syncs. Becoming available already syncs, so that path doesn't sync twice.
    func resume() async {
        let wasActive = isActive
        await refreshAccountStatus()
        if wasActive && isActive { await syncNow() }
    }

    func syncPrivateNow() async throws {
        try await transports[.private]?.sendChanges()
    }

    // MARK: Local → CloudKit

    /// Every log, edit and delete goes out now, not when the engine's own schedule gets to it: the
    /// phone may be locked a second later (SWF-169).
    private func localChanged(_ models: [any PersistentModel]) {
        guard isActive else {
            // `enqueueUnsynced` finds what was never uploaded, but not a change to what was.
            SharedStorage.enqueuePendingSync(models.compactMap(Self.uploadedRecordName), defaults: store.defaults)
            return
        }
        enqueue(models)
        mayResendConflict = true
        sendSoon()
    }

    /// Sends what is queued without anyone waiting. Changes made in the same turn share a send, and
    /// those made during one share the next. A failed send stays queued in the engine, which retries.
    private func sendSoon() {
        guard sendTask == nil else {
            sendAgain = true
            return
        }
        let done = backgroundTime()
        sendTask = Task {
            repeat {
                sendAgain = false
                for scope in CloudScope.allCases {
                    do {
                        try await transports[scope]?.sendChanges()
                    } catch {
                        Self.log.error(
                            "Send \(scope.rawValue, privacy: .public) failed: \(Self.diagnostics(for: error), privacy: .public)"
                        )
                    }
                }
            } while sendAgain
            sendTask = nil
            pendingChangesChanged()
            done()
        }
    }

    func enqueue(_ models: [any PersistentModel]) {
        guard isActive else { return }
        var saves: [CloudScope: [CKRecord.ID]] = [:]
        // An import enqueues thousands of events of one baby: resolve each baby's zone once.
        var babyLocations: [UUID: (CloudScope, CKRecordZone.ID)?] = [:]
        func babyLocation(_ babyId: UUID) -> (CloudScope, CKRecordZone.ID)? {
            if let cached = babyLocations[babyId] { return cached }
            let resolved = location(babyId: babyId)
            babyLocations[babyId] = resolved
            return resolved
        }
        for model in models {
            switch model {
            case let household as StoredHousehold:
                let scope = CloudScope(rawValue: household.zoneScope) ?? .private
                let zoneID = CloudRecordMapper.zoneID(for: household)
                if household.deletedAt != nil {
                    removeFromCloud(zoneID: zoneID, scope: scope)
                    continue
                }
                if scope == .private, household.ckSystemFields == nil {
                    transports[.private]?.enqueue(saveZone: zoneID)
                }
                saves[scope, default: []].append(
                    CKRecord.ID(recordName: CloudRecordMapper.recordName(household: household.id), zoneID: zoneID))
            case let baby as StoredBaby:
                guard let (scope, zoneID) = location(householdId: baby.householdId) else { continue }
                saves[scope, default: []].append(
                    CKRecord.ID(recordName: CloudRecordMapper.recordName(baby: baby.id), zoneID: zoneID))
            case let event as StoredEvent:
                guard let (scope, zoneID) = babyLocation(event.babyId) else { continue }
                saves[scope, default: []].append(
                    CKRecord.ID(recordName: CloudRecordMapper.recordName(for: event), zoneID: zoneID))
            case let mark as StoredLeapMark:
                guard let (scope, zoneID) = babyLocation(mark.babyId) else { continue }
                saves[scope, default: []].append(
                    CKRecord.ID(
                        recordName: CloudRecordMapper.recordName(
                            leapMarkBaby: mark.babyId, leapNumber: mark.leapNumber), zoneID: zoneID))
            default:
                continue
            }
        }
        for (scope, ids) in saves { enqueueChanged(ids, scope: scope) }
        pendingChangesChanged()
    }

    private func enqueueChanged(_ ids: [CKRecord.ID], scope: CloudScope) {
        changedSinceSend.formUnion(ids)
        transports[scope]?.enqueue(saves: ids)
    }

    /// Sends what changed while an earlier version was on its way. Never a loop: taking the copy to send
    /// clears the mark, and only another change sets it.
    private func resendIfChanged(_ id: CKRecord.ID, scope: CloudScope) {
        guard changedSinceSend.contains(id) else { return }
        transports[scope]?.enqueue(saves: [id])
        sendSoon()
    }

    /// The record name of a model iCloud already has a version of.
    private static func uploadedRecordName(_ model: any PersistentModel) -> String? {
        switch model {
        case let household as StoredHousehold where household.ckSystemFields != nil:
            CloudRecordMapper.recordName(household: household.id)
        case let baby as StoredBaby where baby.ckSystemFields != nil:
            CloudRecordMapper.recordName(baby: baby.id)
        case let event as StoredEvent where event.ckSystemFields != nil:
            CloudRecordMapper.recordName(for: event)
        case let mark as StoredLeapMark where mark.ckSystemFields != nil:
            CloudRecordMapper.recordName(leapMarkBaby: mark.babyId, leapNumber: mark.leapNumber)
        default: nil
        }
    }

    /// Hands what changed while sync wasn't active (`localChanged`) to the engines. It stays in the queue
    /// until iCloud has it: an engine forgets what it holds when the account changes.
    private func enqueueWaiting() {
        enqueue(waitingModels())
    }

    /// The models in the queue, babies before their logs. Drops names that no longer lead anywhere: what
    /// was purged, and everything in a deleted household, which goes with its zone.
    @discardableResult
    private func waitingModels() -> [any PersistentModel] {
        let names = SharedStorage.pendingSync(defaults: store.defaults)
        guard !names.isEmpty else { return [] }
        let wanted = Set(names)
        let context = store.context
        var models: [any PersistentModel] = []
        do {
            let households = try context.fetch(FetchDescriptor<StoredHousehold>())
            models += households.filter { wanted.contains(CloudRecordMapper.recordName(household: $0.id)) }
            let live = Set(households.filter { $0.deletedAt == nil }.map(\.id))
            let babies = try context.fetch(FetchDescriptor<StoredBaby>()).filter { live.contains($0.householdId) }
            models += babies.filter { wanted.contains(CloudRecordMapper.recordName(baby: $0.id)) }
            let babyIds = Set(babies.map(\.id))
            models += try context.fetch(FetchDescriptor<StoredLeapMark>()).filter {
                babyIds.contains($0.babyId)
                    && wanted.contains(
                        CloudRecordMapper.recordName(leapMarkBaby: $0.babyId, leapNumber: $0.leapNumber))
            }
            let events = try CloudRecordMapper.EventLookup(recordNames: names, context: context)
            models += names.compactMap { events[$0] }.filter { babyIds.contains($0.babyId) }
        } catch {
            Self.log.error("Reading waiting changes failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
        SharedStorage.setPendingSync(models.compactMap(Self.uploadedRecordName), defaults: store.defaults)
        return models
    }

    /// iCloud has these, or never will. While inactive a name stays: its model may have changed again
    /// after the send began.
    private func stopWaiting(for recordNames: [String]) {
        let names = SharedStorage.pendingSync(defaults: store.defaults)
        guard isActive, !names.isEmpty else { return }
        let done = Set(recordNames)
        SharedStorage.setPendingSync(names.filter { !done.contains($0) }, defaults: store.defaults)
    }

    /// Everything never uploaded (data from before sync, or written while signed out).
    private func enqueueUnsynced() {
        let context = store.context
        var models: [any PersistentModel] = []
        models += ((try? context.fetch(FetchDescriptor<StoredHousehold>())) ?? []).filter {
            $0.ckSystemFields == nil && $0.deletedAt == nil
        }
        models += ((try? context.fetch(FetchDescriptor<StoredBaby>())) ?? []).filter {
            $0.ckSystemFields == nil && $0.deletedAt == nil
        }
        models +=
            (try? context.fetch(
                FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.ckSystemFields == nil && $0.deletedAt == nil })))
            ?? []
        models += ((try? context.fetch(FetchDescriptor<StoredLeapMark>())) ?? []).filter {
            $0.ckSystemFields == nil && $0.deletedAt == nil
        }
        enqueue(models)
    }

    func recordToSave(_ id: CKRecord.ID, scope: CloudScope) -> CKRecord? {
        changedSinceSend.remove(id)
        return localRecord(id, events: nil)
    }

    private func localRecord(_ id: CKRecord.ID, events: CloudRecordMapper.EventLookup?) -> CKRecord? {
        let context = store.context
        let name = id.recordName
        if let householdId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "household-") {
            guard
                let household = try? context.fetch(FetchDescriptor<StoredHousehold>()).first(where: {
                    $0.id == householdId && $0.deletedAt == nil
                })
            else { return nil }
            return CloudRecordMapper.record(for: household)
        }
        if let babyId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "baby-") {
            guard let baby = try? context.fetch(FetchDescriptor<StoredBaby>()).first(where: { $0.id == babyId }) else {
                return nil
            }
            return CloudRecordMapper.record(for: baby, zoneID: id.zoneID)
        }
        if let mark = leapMark(recordName: name) {
            return CloudRecordMapper.record(for: mark, zoneID: id.zoneID)
        }
        guard let event = event(recordName: name, in: events) else { return nil }
        return CloudRecordMapper.record(for: event, zoneID: id.zoneID)
    }

    // MARK: CloudKit → Local

    func didFetch(records: [CKRecord], deletions: [CKRecord.ID], scope: CloudScope) {
        let events = eventLookup(records.map(\.recordID) + deletions)
        let waiting = Set(SharedStorage.pendingSync(defaults: store.defaults))
        for record in records {
            let id = record.recordID
            let local = localRecord(id, events: events)
            // Nothing new in it, and this iPhone may have changed the record since. iCloud's own dates:
            // `updatedAt` comes from each phone's clock (SWF-208).
            if let known = local?.modificationDate, let fetched = record.modificationDate, fetched <= known { continue }
            let isUnsent =
                waiting.contains(id.recordName) || changedSinceSend.contains(id)
                || transports[scope]?.isPending(id) ?? false
            reconcile(server: record, unsent: isUnsent ? local : nil, scope: scope, events: events)
        }
        for id in deletions { deleteLocal(id, events: events) }
        // Saved per batch, so a first sync never holds the whole household in memory.
        save()
        if !records.isEmpty || !deletions.isEmpty {
            isUnreachable = false
            noteRemoteChange()
        }
    }

    func didSend(saved: [CKRecord], failed: [(record: CKRecord, error: CKError)], scope: CloudScope) {
        let events = eventLookup((saved + failed.map(\.record)).map(\.recordID))
        for record in saved {
            let id = record.recordID
            // The other caregiver's next version may have been fetched before this.
            let known = localRecord(id, events: events)?.modificationDate
            if (record.modificationDate ?? .distantFuture) >= (known ?? .distantPast) {
                setSystemFields(CloudRecordMapper.systemFields(of: record), for: id, events: events)
            }
            resendIfChanged(id, scope: scope)
        }
        var quotaExceeded = false
        var merged = false
        for (record, error) in failed {
            let id = record.recordID
            switch error.code {
            case .serverRecordChanged:
                if let server = error.serverRecord {
                    reconcile(server: server, unsent: localRecord(id, events: events), scope: scope, events: events)
                    merged = true
                    // This device's change still has to get there, on top of the other caregiver's.
                    if mayResendConflict, transports[scope]?.isPending(id) == true {
                        mayResendConflict = false
                        sendSoon()
                    }
                }
            case .zoneNotFound, .userDeletedZone:
                if scope == .private {
                    transports[.private]?.enqueue(saveZone: id.zoneID)
                    transports[.private]?.enqueue(saves: [id])
                } else {
                    removeHousehold(zoneID: id.zoneID, scope: scope)
                }
            case .unknownItem:
                // Gone on the server: forget the stale change tag and upload it as new.
                setSystemFields(nil, for: id, events: events)
                transports[scope]?.enqueue(saves: [id])
            case .quotaExceeded:
                quotaExceeded = true
                transports[scope]?.enqueue(saves: [id])
            case .permissionFailure where scope == .shared:
                // No longer allowed to write: the owner removed this caregiver.
                removeHousehold(zoneID: id.zoneID, scope: scope)
            case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited,
                .zoneBusy, .notAuthenticated, .accountTemporarilyUnavailable:
                transports[scope]?.enqueue(saves: [id])
            default:
                // Permanent: retrying would fail the same way forever.
                Self.log.error(
                    "Save \(id.recordName, privacy: .private) failed, dropped: \(Self.diagnostics(for: error), privacy: .public)"
                )
                resendIfChanged(id, scope: scope)
            }
        }
        if quotaExceeded {
            status = .quotaExceeded
        } else if status == .quotaExceeded, !saved.isEmpty {
            status = .available
        }
        if !saved.isEmpty { isUnreachable = false }
        save()
        stopWaiting(
            for: (saved + failed.map(\.record)).map(\.recordID).filter { transports[scope]?.isPending($0) != true }
                .map(\.recordName))
        pendingChangesChanged()
        if merged { noteRemoteChange() }
    }

    func didSend(deletedZones: [CKRecordZone.ID], scope: CloudScope) {
        let zones = Set(deletedZones.map(\.zoneName))
        let households = (try? store.context.fetch(FetchDescriptor<StoredHousehold>())) ?? []
        stopWaiting(
            for: households.filter { $0.zoneScope == scope.rawValue && zones.contains($0.zoneName) }
                .map { CloudRecordMapper.recordName(household: $0.id) })
        pendingChangesChanged()
    }

    func didDeleteZone(_ zoneID: CKRecordZone.ID, scope: CloudScope) {
        if scope == .shared, store.pendingJoinZone == zoneID.zoneName { store.pendingJoinZone = nil }
        removeHousehold(zoneID: zoneID, scope: scope)
    }

    func accountChanged() async {
        let wasActive = isActive
        await refreshAccountStatus()
        if wasActive && isActive {
            // `resume` saw the account first, and the engine has just forgotten what it was handed then.
            enqueueUnsynced()
            enqueueWaiting()
        }
    }

    func willFetchChanges(scope: CloudScope) { activeFetches.insert(scope) }

    func didFinishFetchChanges(scope: CloudScope) async {
        activeFetches.remove(scope)
        if scope == .shared { finishJoin(everythingFetched: false) }
        flushRemoteChangeIfIdle()
        await finishRemoteChange()
    }

    func willSendChanges(scope: CloudScope) { activeSends.insert(scope) }

    func didFinishSendChanges(scope: CloudScope) async {
        activeSends.remove(scope)
        pendingChangesChanged()
        flushRemoteChangeIfIdle()
        await finishRemoteChange()
    }

    // MARK: Remote change coalescing

    /// Announces a remote change now, or once the cycle or block it is part of ends.
    private func noteRemoteChange() {
        pendingRemoteChange = true
        flushRemoteChangeIfIdle()
    }

    private func flushRemoteChangeIfIdle() {
        guard pendingRemoteChange, activeFetches.isEmpty, activeSends.isEmpty, coalesceDepth == 0 else { return }
        pendingRemoteChange = false
        onRemoteChange()
    }

    /// Everything `body` changes is announced once, when it returns.
    private func coalescingRemoteChanges(_ body: () async -> Void) async {
        let done = backgroundTime()
        coalesceDepth += 1
        await body()
        coalesceDepth -= 1
        flushRemoteChangeIfIdle()
        await finishRemoteChange()
        done()
    }

    /// Applies the server copy; if this device has an `unsent` change to the record, applies the deterministic
    /// merge instead and pushes it when it differs from the server.
    private func reconcile(
        server: CKRecord, unsent: CKRecord?, scope: CloudScope, events: CloudRecordMapper.EventLookup?
    ) {
        let id = server.recordID
        // The zone's delete is on its way; the other caregiver's change must not bring the household back.
        if scope == .private, isDeletedHousehold(id) { return }
        let merged = unsent.map { CloudConflictResolver.merge(local: $0, server: server) } ?? server
        apply(merged, scope: scope, events: events)
        if CloudConflictResolver.sameValues(merged, server) {
            changedSinceSend.remove(id)
        } else {
            enqueueChanged([id], scope: scope)
        }
    }

    private func apply(_ record: CKRecord, scope: CloudScope, events: CloudRecordMapper.EventLookup?) {
        do {
            try CloudRecordMapper.apply(record, scope: scope, to: store.context, events: events)
        } catch {
            Self.log.error(
                "Apply \(record.recordID.recordName, privacy: .private) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func save() {
        do {
            try store.context.save()
        } catch {
            Self.log.error("Saving synced changes failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Households & sharing

    func sharedHousehold(zoneName: String) -> StoredHousehold? {
        ((try? store.context.fetch(FetchDescriptor<StoredHousehold>())) ?? []).first {
            $0.zoneScope == CloudScope.shared.rawValue && $0.zoneName == zoneName && $0.deletedAt == nil
        }
    }

    /// Fetches the household whose invite was accepted; throws when it isn't on this iPhone afterwards. The
    /// fetch and the household switch announce one change together.
    func fetchJoinedHousehold(zoneName: String) async throws {
        var failure: (any Error)?
        await coalescingRemoteChanges {
            do {
                try await transports[.shared]?.fetchChanges()
                finishJoin(everythingFetched: true)
            } catch {
                failure = error
            }
        }
        if let failure, store.pendingJoinZone == zoneName { throw failure }
        // Not pending and not here: its owner withdrew the invite meanwhile.
        if sharedHousehold(zoneName: zoneName) == nil {
            throw store.pendingJoinZone == zoneName ? JoinFailure.other : .inviteUnusable
        }
    }

    /// Takes over the household whose invite was accepted once it is on this iPhone, whichever fetch brought
    /// it. Before everything is fetched its babies may be missing. An empty own household is replaced at
    /// once; one with babies is kept until the user confirms (`confirmShareSwitch`).
    private func finishJoin(everythingFetched: Bool) {
        guard let zoneName = store.pendingJoinZone, let shared = sharedHousehold(zoneName: zoneName),
            everythingFetched || babyCount(householdId: shared.id) > 0
        else { return }
        store.pendingJoinZone = nil
        let own = ((try? store.context.fetch(FetchDescriptor<StoredHousehold>())) ?? []).filter {
            $0.zoneScope == CloudScope.private.rawValue && $0.deletedAt == nil
        }
        if own.contains(where: { babyCount(householdId: $0.id) > 0 }) {
            store.selectedHouseholdId = (try? store.activeHousehold())?.id
            pendingShareSwitch = shared.id
        } else {
            // Its babies may still be on their way from iCloud: then it stays.
            let isComplete = hasFetchedPrivate && !activeFetches.contains(.private)
            for own in own where own.ckSystemFields == nil || isComplete {
                if own.ckSystemFields != nil {
                    transports[.private]?.enqueue(deleteZone: CloudRecordMapper.zoneID(for: own))
                }
                purgeHousehold(id: own.id)
            }
            store.selectedHouseholdId = shared.id
        }
        join = nil
        noteRemoteChange()
    }

    /// An invite to a household that is already here.
    func show(_ household: StoredHousehold) {
        store.selectedHouseholdId = household.id
        if pendingShareSwitch == household.id { pendingShareSwitch = nil }
        noteRemoteChange()
    }

    func confirmShareSwitch() {
        guard let pending = pendingShareSwitch else { return }
        store.selectedHouseholdId = pending
        pendingShareSwitch = nil
        noteRemoteChange()
    }

    /// Keeps this device on its own household; the shared one stays synced in the background.
    func declineShareSwitch() {
        pendingShareSwitch = nil
    }

    /// Leaves the active shared household: CloudKit removes this caregiver from the share and the
    /// local copy is cleared. The owner's and other caregivers' data is untouched.
    func leaveSharedHousehold() {
        guard let household = try? store.activeHousehold(), household.zoneScope == CloudScope.shared.rawValue else {
            return
        }
        removeFromCloud(zoneID: CloudRecordMapper.zoneID(for: household), scope: .shared)
        purgeHousehold(id: household.id)
        noteRemoteChange()
    }

    /// The owner deletes the zone (everything in it, and the share). A caregiver can't delete the
    /// owner's zone; deleting the zone-wide share record in their shared database leaves it.
    private func removeFromCloud(zoneID: CKRecordZone.ID, scope: CloudScope) {
        switch scope {
        case .private:
            transports[.private]?.enqueue(deleteZone: zoneID)
        case .shared:
            transports[.shared]?.enqueue(deletes: [CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)])
        }
    }

    private func removeHousehold(zoneID: CKRecordZone.ID, scope: CloudScope) {
        let households = (try? store.context.fetch(FetchDescriptor<StoredHousehold>())) ?? []
        guard
            let household = households.first(where: { $0.zoneScope == scope.rawValue && $0.zoneName == zoneID.zoneName }
            )
        else { return }
        if scope == .shared, household.deletedAt == nil { sharedHouseholdRemoved = true }
        if pendingShareSwitch == household.id { pendingShareSwitch = nil }
        purgeHousehold(id: household.id)
        noteRemoteChange()
    }

    /// Hard-deletes a household and everything in it from this device only.
    private func purgeHousehold(id: UUID) {
        let context = store.context
        let babyIds = Set(
            ((try? context.fetch(FetchDescriptor<StoredBaby>())) ?? []).filter { $0.householdId == id }.map(\.id))
        for baby in (try? context.fetch(FetchDescriptor<StoredBaby>())) ?? [] where babyIds.contains(baby.id) {
            context.delete(baby)
        }
        for event in (try? context.fetch(FetchDescriptor<StoredEvent>())) ?? [] where babyIds.contains(event.babyId) {
            context.delete(event)
        }
        for mark in (try? context.fetch(FetchDescriptor<StoredLeapMark>())) ?? [] where babyIds.contains(mark.babyId) {
            context.delete(mark)
        }
        for household in (try? context.fetch(FetchDescriptor<StoredHousehold>())) ?? [] where household.id == id {
            context.delete(household)
        }
        if store.selectedHouseholdId == id { store.selectedHouseholdId = nil }
        save()
        waitingModels()
    }

    // MARK: Lookup

    private func isDeletedHousehold(_ id: CKRecord.ID) -> Bool {
        guard let householdId = CloudRecordMapper.uuid(fromRecordName: id.recordName, prefix: "household-") else {
            return false
        }
        return ((try? store.context.fetch(FetchDescriptor<StoredHousehold>())) ?? []).contains {
            $0.id == householdId && $0.deletedAt != nil
        }
    }

    private func location(householdId: UUID) -> (CloudScope, CKRecordZone.ID)? {
        guard
            let household = try? store.context.fetch(FetchDescriptor<StoredHousehold>()).first(where: {
                $0.id == householdId
            }),
            household.deletedAt == nil
        else { return nil }
        return (CloudScope(rawValue: household.zoneScope) ?? .private, CloudRecordMapper.zoneID(for: household))
    }

    private func location(babyId: UUID) -> (CloudScope, CKRecordZone.ID)? {
        guard let baby = try? store.context.fetch(FetchDescriptor<StoredBaby>()).first(where: { $0.id == babyId })
        else { return nil }
        return location(householdId: baby.householdId)
    }

    private func babyCount(householdId: UUID) -> Int {
        ((try? store.context.fetch(FetchDescriptor<StoredBaby>())) ?? []).filter {
            $0.householdId == householdId && $0.deletedAt == nil
        }.count
    }

    private func leapMark(recordName name: String) -> StoredLeapMark? {
        // "leap-<baby uuid>-<leap number>"
        guard name.hasPrefix("leap-") else { return nil }
        let rest = name.dropFirst("leap-".count)
        guard rest.count > 37,
            let babyId = UUID(uuidString: String(rest.prefix(36))),
            let leapNumber = Int(rest.dropFirst(37))
        else { return nil }
        return try? store.context.fetch(FetchDescriptor<StoredLeapMark>()).first {
            $0.babyId == babyId && $0.leapNumber == leapNumber
        }
    }

    private func setSystemFields(_ data: Data?, for id: CKRecord.ID, events: CloudRecordMapper.EventLookup?) {
        let context = store.context
        let name = id.recordName
        if let householdId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "household-") {
            try? context.fetch(FetchDescriptor<StoredHousehold>()).first { $0.id == householdId }?.ckSystemFields = data
        } else if let babyId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "baby-") {
            try? context.fetch(FetchDescriptor<StoredBaby>()).first { $0.id == babyId }?.ckSystemFields = data
        } else if let mark = leapMark(recordName: name) {
            mark.ckSystemFields = data
        } else if let event = event(recordName: name, in: events) {
            event.ckSystemFields = data
        }
    }

    private func deleteLocal(_ id: CKRecord.ID, events: CloudRecordMapper.EventLookup?) {
        let context = store.context
        let name = id.recordName
        if let householdId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "household-") {
            purgeHousehold(id: householdId)
        } else if let babyId = CloudRecordMapper.uuid(fromRecordName: name, prefix: "baby-") {
            if let baby = try? context.fetch(FetchDescriptor<StoredBaby>()).first(where: { $0.id == babyId }) {
                context.delete(baby)
            }
        } else if let mark = leapMark(recordName: name) {
            context.delete(mark)
        } else if let event = event(recordName: name, in: events) {
            context.delete(event)
            events?[name] = nil
        }
    }

    /// One lookup per sync batch; if reading it fails, each record falls back to its own query.
    private func eventLookup(_ ids: [CKRecord.ID]) -> CloudRecordMapper.EventLookup? {
        try? CloudRecordMapper.EventLookup(recordNames: ids.map(\.recordName), context: store.context)
    }

    private func event(recordName: String, in events: CloudRecordMapper.EventLookup?) -> StoredEvent? {
        if let events { return events[recordName] }
        return try? CloudRecordMapper.existingEvent(recordName: recordName, context: store.context)
    }
}

extension CloudSyncManager {
    static let containerIdentifier = "iCloud.com.narvallabs.babytabs"

    /// Both databases of the app's container, each behind its own `CKSyncEngine`.
    static func live(store: LocalStore) -> CloudSyncManager {
        let container = CKContainer(identifier: containerIdentifier)
        let stateDirectory = URL.applicationSupportDirectory.appending(path: "CloudSync")
        return CloudSyncManager(
            store: store,
            transports: [
                .private: CKSyncEngineTransport(
                    database: container.privateCloudDatabase, scope: .private, stateDirectory: stateDirectory),
                .shared: CKSyncEngineTransport(
                    database: container.sharedCloudDatabase, scope: .shared, stateDirectory: stateDirectory),
            ],
            container: container,
            backgroundTime: BackgroundTime.begin,
            fetchInvite: { url in
                HouseholdInvite(try await container.shareMetadata(for: url), container: container)
            },
            openLink: { await UIApplication.shared.open($0) },
            accountStatus: { try await container.accountStatus() }
        )
    }
}
