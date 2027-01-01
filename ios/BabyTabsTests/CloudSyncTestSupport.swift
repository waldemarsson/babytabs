import BabyTabsCore
import CloudKit
import Foundation
import SwiftData

@testable import BabyTabs

extension CKRecord {
    /// A copy with the `modificationDate` only iCloud can set, written the way it is archived.
    func modified(at date: Date) -> CKRecord {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: archiver)
        archiver.encode(date as NSDate, forKey: "RecordMtime")
        archiver.finishEncoding()
        let unarchiver = try! NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
        unarchiver.requiresSecureCoding = true
        let copy = CKRecord(coder: unarchiver)!
        unarchiver.finishDecoding()
        for key in allKeys() { copy[key] = self[key] }
        return copy
    }
}

/// A minimal CloudKit server: zones with an owner and participants, per-record versions standing in
/// for change tags (a save based on an older version gets `serverRecordChanged`), and per-peer change
/// feeds. It returns copies, like the network would.
@MainActor
final class InMemoryCloud {
    private struct Zone {
        var owner: String
        var participants: Set<String> = []
        var records: [String: (record: CKRecord, version: Int, seq: Int)] = [:]
    }

    private var zones: [String: Zone] = [:]
    /// Version of each record each device last saw, by device then record name.
    private var seen: [String: [String: Int]] = [:]
    /// Change-feed position per device, scope and zone.
    private var tokens: [String: Int] = [:]
    /// Zones a peer lost access to, delivered on its next fetch.
    private var removedZones: [String: [(CKRecordZone.ID, CloudScope)]] = [:]
    private var seq = 0
    var quotaExceeded = false
    /// Every save over an existing record conflicts, as if someone else always got there first.
    var alwaysConflicts = false
    /// Fails the next record save with this error.
    var failNextSave: CKError?
    /// Zone and record deletes CloudKit rejected.
    private(set) var rejectedDeletes: [CKError] = []

    func reject(_ error: CKError?) { if let error { rejectedDeletes.append(error) } }

    func recordCount(zone: String) -> Int { zones[zone]?.records.count ?? 0 }
    func value(_ key: String, record name: String, zone: String) -> Any? { zones[zone]?.records[name]?.record[key] }
    func record(_ name: String, zone: String) -> CKRecord? { zones[zone]?.records[name]?.record.copy() as? CKRecord }
    func hasZone(_ name: String) -> Bool { zones[name] != nil }
    func participants(zone: String) -> Set<String> { zones[zone]?.participants ?? [] }

    func share(zone: String, with peer: String) {
        zones[zone]?.participants.insert(peer)
    }

    /// The owner removes a caregiver from the share.
    func removeParticipant(_ peer: String, zone name: String) {
        guard zones[name]?.participants.remove(peer) != nil else { return }
        removedZones[peer, default: []].append((zoneID(name), .shared))
    }

    func saveZone(_ id: CKRecordZone.ID, by peer: String) {
        if zones[id.zoneName] == nil { zones[id.zoneName] = Zone(owner: peer) }
    }

    /// Like CloudKit, only the owner can delete a zone; a participant's delete in the shared
    /// database fails. Participants leave by deleting the zone-wide share record instead.
    func deleteZone(_ id: CKRecordZone.ID, by peer: String, scope: CloudScope) -> CKError? {
        guard let zone = zones[id.zoneName] else { return CKError(.zoneNotFound) }
        guard scope == .private, zone.owner == peer else { return CKError(.permissionFailure) }
        zones[id.zoneName] = nil
        for participant in zone.participants {
            removedZones[participant, default: []].append((zoneID(id.zoneName), .shared))
        }
        return nil
    }

    /// Deleting the zone-wide `CKShare` as a participant leaves the share.
    func deleteRecord(_ id: CKRecord.ID, by peer: String, scope: CloudScope) -> CKError? {
        guard let zone = zones[id.zoneID.zoneName], canAccess(zone, peer: peer, scope: scope) else {
            return CKError(.zoneNotFound)
        }
        guard id.recordName == CKRecordNameZoneWideShare else {
            zones[id.zoneID.zoneName]?.records[id.recordName] = nil
            return nil
        }
        guard scope == .shared else { return CKError(.invalidArguments) }
        zones[id.zoneID.zoneName]?.participants.remove(peer)
        return nil
    }

    func save(_ record: CKRecord, by peer: String, device: String, scope: CloudScope) -> Result<CKRecord, CKError> {
        let zoneName = record.recordID.zoneID.zoneName
        guard let zone = zones[zoneName], canAccess(zone, peer: peer, scope: scope) else {
            return .failure(CKError(.zoneNotFound))
        }
        if quotaExceeded { return .failure(CKError(.quotaExceeded)) }
        if let error = failNextSave {
            failNextSave = nil
            return .failure(error)
        }
        let name = record.recordID.recordName
        if let existing = zone.records[name], seen[device]?[name] != existing.version || alwaysConflicts {
            // The error carries the server's copy, change tag included.
            seen[device, default: [:]][name] = existing.version
            return .failure(
                CKError(
                    .serverRecordChanged,
                    userInfo: [CKRecordChangedErrorServerRecordKey: existing.record.copy() as! CKRecord]))
        }
        seq += 1
        let version = (zone.records[name]?.version ?? 0) + 1
        // The server's own clock, whatever the devices' say.
        let saved = record.modified(at: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(seq)))
        zones[zoneName]?.records[name] = (saved, version, seq)
        seen[device, default: [:]][name] = version
        return .success(saved.copy() as! CKRecord)
    }

    func changes(for peer: String, device: String, scope: CloudScope) -> (
        records: [CKRecord], removedZones: [CKRecordZone.ID]
    ) {
        var records: [(CKRecord, Int)] = []
        // One token per zone, so a zone shared later is fetched from the start.
        for (zoneName, zone) in zones where canAccess(zone, peer: peer, scope: scope) {
            let tokenKey = "\(device)-\(scope.rawValue)-\(zoneName)"
            let since = tokens[tokenKey] ?? 0
            for (name, entry) in zone.records where entry.seq > since {
                records.append((entry.record.copy() as! CKRecord, entry.seq))
                seen[device, default: [:]][name] = entry.version
            }
            tokens[tokenKey] = seq
        }
        let removed = (removedZones[peer] ?? []).filter { $0.1 == scope }.map(\.0)
        removedZones[peer]?.removeAll { $0.1 == scope }
        return (records.sorted { $0.1 < $1.1 }.map(\.0), removed)
    }

    private func canAccess(_ zone: Zone, peer: String, scope: CloudScope) -> Bool {
        scope == .private ? zone.owner == peer : zone.participants.contains(peer)
    }

    private func zoneID(_ name: String) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: name, ownerName: CKCurrentUserDefaultName)
    }
}

@MainActor
final class InMemoryCloudTransport: CloudSyncTransport {
    weak var delegate: (any CloudSyncTransportDelegate)?
    let cloud: InMemoryCloud
    let peer: String
    let scope: CloudScope
    /// Change tokens and tags are per device, not per Apple ID.
    let device = UUID().uuidString
    /// No network: sends and fetches do nothing, changes stay pending.
    var offline = false
    /// Every fetch fails with this error.
    var fetchError: CKError?
    /// Records per `didFetch` batch, like `CKSyncEngine` paging a large fetch; nil sends one batch.
    var fetchBatchSize: Int?
    /// Fails the next fetch after this many batches, like a dropped connection mid-fetch.
    var failFetchAfterBatches: Int?
    /// `didFetch` batches delivered so far.
    private(set) var fetchedBatches = 0
    /// Send cycles run so far.
    private(set) var sends = 0
    /// Runs once in the next send, after the records are built and before iCloud answers.
    var whileSending: (() -> Void)?
    /// Runs once in the next send, after iCloud saved and before the app hears of it.
    var beforeSentEvent: (() -> Void)?

    private var pendingSaves: [CKRecord.ID] = []
    private var pendingZoneSaves: [CKRecordZone.ID] = []
    private var pendingZoneDeletes: [CKRecordZone.ID] = []
    private var pendingDeletes: [CKRecord.ID] = []

    init(cloud: InMemoryCloud, peer: String, scope: CloudScope) {
        self.cloud = cloud
        self.peer = peer
        self.scope = scope
    }

    func enqueue(saves: [CKRecord.ID]) {
        for id in saves where !pendingSaves.contains(id) { pendingSaves.append(id) }
    }

    func enqueue(saveZone: CKRecordZone.ID) { pendingZoneSaves.append(saveZone) }
    func enqueue(deleteZone: CKRecordZone.ID) { pendingZoneDeletes.append(deleteZone) }
    func enqueue(deletes: [CKRecord.ID]) { pendingDeletes += deletes }
    func isPending(_ id: CKRecord.ID) -> Bool { pendingSaves.contains(id) }
    var hasPendingChanges: Bool {
        !pendingSaves.isEmpty || !pendingZoneSaves.isEmpty || !pendingZoneDeletes.isEmpty || !pendingDeletes.isEmpty
    }

    /// What `CKSyncEngine` does when the account changes.
    func forgetPendingChanges() {
        pendingSaves = []
        pendingZoneSaves = []
        pendingZoneDeletes = []
        pendingDeletes = []
    }

    func sendChanges() async throws {
        guard !offline else { return }
        sends += 1
        // Like `CKSyncEngine`: every send cycle is bracketed, whatever it sends.
        delegate?.willSendChanges(scope: scope)
        for zone in pendingZoneSaves { cloud.saveZone(zone, by: peer) }
        for zone in pendingZoneDeletes { cloud.reject(cloud.deleteZone(zone, by: peer, scope: scope)) }
        for id in pendingDeletes { cloud.reject(cloud.deleteRecord(id, by: peer, scope: scope)) }
        let deletedZones = pendingZoneDeletes
        pendingZoneSaves = []
        pendingZoneDeletes = []
        pendingDeletes = []
        if !deletedZones.isEmpty { delegate?.didSend(deletedZones: deletedZones, scope: scope) }

        let ids = pendingSaves
        let records = ids.compactMap { delegate?.recordToSave($0, scope: scope) }
        run(&whileSending)
        var saved: [CKRecord] = []
        var failed: [(record: CKRecord, error: CKError)] = []
        for record in records {
            switch cloud.save(record, by: peer, device: device, scope: scope) {
            case .success(let copy): saved.append(copy)
            case .failure(let error): failed.append((record, error))
            }
        }
        // `CKSyncEngineState.h`: a change stays pending until its save succeeds, or fails for good.
        let kept = Set(
            failed.filter { CKSyncEngineTransport.retriesZoneSave(after: $0.error) }.map(\.record.recordID))
        pendingSaves.removeAll { ids.contains($0) && !kept.contains($0) }
        run(&beforeSentEvent)
        if !saved.isEmpty || !failed.isEmpty {
            delegate?.didSend(saved: saved, failed: failed, scope: scope)
        }
        await delegate?.didFinishSendChanges(scope: scope)
    }

    private func run(_ hook: inout (() -> Void)?) {
        let body = hook
        hook = nil
        body?()
    }

    func fetchChanges() async throws {
        guard !offline else { return }
        if let fetchError { throw fetchError }
        delegate?.willFetchChanges(scope: scope)
        let changes = cloud.changes(for: peer, device: device, scope: scope)
        for zone in changes.removedZones { delegate?.didDeleteZone(zone, scope: scope) }
        let size = max(1, fetchBatchSize ?? changes.records.count)
        for (index, start) in stride(from: 0, to: changes.records.count, by: size).enumerated() {
            if let failAfter = failFetchAfterBatches, index == failAfter {
                failFetchAfterBatches = nil
                await delegate?.didFinishFetchChanges(scope: scope)
                throw CKError(.networkFailure)
            }
            let batch = Array(changes.records[start..<min(start + size, changes.records.count)])
            fetchedBatches += 1
            delegate?.didFetch(records: batch, deletions: [], scope: scope)
        }
        await delegate?.didFinishFetchChanges(scope: scope)
    }
}

/// One caregiver's device: its own in-memory store and session, syncing through `cloud`.
@MainActor
final class SyncPeer {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    let name: String
    let env: LocalTestEnv
    let clock: Clock
    let manager: CloudSyncManager
    let privateTransport: InMemoryCloudTransport
    let sharedTransport: InMemoryCloudTransport
    private(set) var remoteChanges = 0
    final class AccountBox { var value = CKAccountStatus.available }
    private let accountBox: AccountBox
    /// What iCloud reports on the next status check (signing in or out in iOS Settings).
    var account: CKAccountStatus {
        get { accountBox.value }
        set { accountBox.value = newValue }
    }

    var store: LocalStore { env.store }

    init(_ name: String, cloud: InMemoryCloud, now: Date, account: CKAccountStatus = .available) async throws {
        self.name = name
        let clock = Clock(now)
        self.clock = clock
        env = try LocalTestEnv(caregiverName: name, now: { clock.now })
        privateTransport = InMemoryCloudTransport(cloud: cloud, peer: name, scope: .private)
        sharedTransport = InMemoryCloudTransport(cloud: cloud, peer: name, scope: .shared)
        let status = AccountBox()
        status.value = account
        accountBox = status
        manager = CloudSyncManager(
            store: env.store,
            transports: [.private: privateTransport, .shared: sharedTransport],
            accountStatus: { status.value }
        )
        manager.onRemoteChange = { [weak self] in self?.remoteChanges += 1 }
        await manager.start()
    }

    var offline: Bool {
        get { privateTransport.offline }
        set {
            privateTransport.offline = newValue
            sharedTransport.offline = newValue
        }
    }

    /// Sends, then fetches, twice: the second round carries anything a conflict re-queued.
    func sync() async {
        for _ in 0..<2 { await manager.syncNow() }
    }

    func advance(_ seconds: TimeInterval) { clock.now = clock.now.addingTimeInterval(seconds) }

    func activeHousehold() throws -> StoredHousehold {
        guard let household = try store.activeHousehold() else { throw LocalStoreError.notFound("No household") }
        return household
    }
}

extension CloudSyncManager {
    /// Opens an invite iCloud lets this caregiver accept.
    func handleAcceptedShare(zoneID: CKRecordZone.ID) async {
        await join(HouseholdInvite(zoneName: zoneID.zoneName, accept: {}))
    }
}
