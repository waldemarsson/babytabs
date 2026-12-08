import CloudKit
import Foundation
import SwiftData
@testable import BabyTabs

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
    /// Version of each record each peer last saw, by peer then record name.
    private var seen: [String: [String: Int]] = [:]
    /// Change-feed position per peer and scope.
    private var tokens: [String: Int] = [:]
    /// Zones a peer lost access to, delivered on its next fetch.
    private var removedZones: [String: [(CKRecordZone.ID, CloudScope)]] = [:]
    private var seq = 0
    var quotaExceeded = false

    func recordCount(zone: String) -> Int { zones[zone]?.records.count ?? 0 }
    func value(_ key: String, record name: String, zone: String) -> Any? { zones[zone]?.records[name]?.record[key] }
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

    func deleteZone(_ id: CKRecordZone.ID, by peer: String, scope: CloudScope) {
        guard let zone = zones[id.zoneName] else { return }
        if scope == .shared {
            removeParticipant(peer, zone: id.zoneName)
            return
        }
        guard zone.owner == peer else { return }
        zones[id.zoneName] = nil
        for participant in zone.participants {
            removedZones[participant, default: []].append((zoneID(id.zoneName), .shared))
        }
    }

    func save(_ record: CKRecord, by peer: String, scope: CloudScope) -> Result<CKRecord, CKError> {
        let zoneName = record.recordID.zoneID.zoneName
        guard let zone = zones[zoneName], canAccess(zone, peer: peer, scope: scope) else {
            return .failure(CKError(.zoneNotFound))
        }
        if quotaExceeded { return .failure(CKError(.quotaExceeded)) }
        let name = record.recordID.recordName
        if let existing = zone.records[name], seen[peer]?[name] != existing.version {
            return .failure(CKError(.serverRecordChanged, userInfo: [CKRecordChangedErrorServerRecordKey: existing.record.copy() as! CKRecord]))
        }
        seq += 1
        let version = (zone.records[name]?.version ?? 0) + 1
        zones[zoneName]?.records[name] = (record.copy() as! CKRecord, version, seq)
        seen[peer, default: [:]][name] = version
        return .success(record.copy() as! CKRecord)
    }

    func changes(for peer: String, scope: CloudScope) -> (records: [CKRecord], removedZones: [CKRecordZone.ID]) {
        let tokenKey = "\(peer)-\(scope.rawValue)"
        let since = tokens[tokenKey] ?? 0
        var records: [(CKRecord, Int)] = []
        for zone in zones.values where canAccess(zone, peer: peer, scope: scope) {
            for (name, entry) in zone.records where entry.seq > since {
                records.append((entry.record.copy() as! CKRecord, entry.seq))
                seen[peer, default: [:]][name] = entry.version
            }
        }
        tokens[tokenKey] = seq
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
    /// No network: sends and fetches do nothing, changes stay pending.
    var offline = false

    private var pendingSaves: [CKRecord.ID] = []
    private var pendingZoneSaves: [CKRecordZone.ID] = []
    private var pendingZoneDeletes: [CKRecordZone.ID] = []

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
    func isPending(_ id: CKRecord.ID) -> Bool { pendingSaves.contains(id) }

    func sendChanges() async throws {
        guard !offline else { return }
        for zone in pendingZoneSaves { cloud.saveZone(zone, by: peer) }
        for zone in pendingZoneDeletes { cloud.deleteZone(zone, by: peer, scope: scope) }
        pendingZoneSaves = []
        pendingZoneDeletes = []

        let ids = pendingSaves
        pendingSaves = []
        var saved: [CKRecord] = []
        var failed: [(record: CKRecord, error: CKError)] = []
        for id in ids {
            guard let record = delegate?.recordToSave(id, scope: scope) else { continue }
            switch cloud.save(record, by: peer, scope: scope) {
            case .success(let copy): saved.append(copy)
            case .failure(let error): failed.append((record, error))
            }
        }
        if !saved.isEmpty || !failed.isEmpty {
            delegate?.didSend(saved: saved, failed: failed, scope: scope)
        }
    }

    func fetchChanges() async throws {
        guard !offline else { return }
        let changes = cloud.changes(for: peer, scope: scope)
        for zone in changes.removedZones { delegate?.didDeleteZone(zone, scope: scope) }
        if !changes.records.isEmpty {
            delegate?.didFetch(records: changes.records, deletions: [], scope: scope)
        }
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

    var store: LocalStore { env.store }

    init(_ name: String, cloud: InMemoryCloud, now: Date, account: CKAccountStatus = .available) async throws {
        self.name = name
        let clock = Clock(now)
        self.clock = clock
        env = try LocalTestEnv(caregiverName: name, now: { clock.now })
        privateTransport = InMemoryCloudTransport(cloud: cloud, peer: name, scope: .private)
        sharedTransport = InMemoryCloudTransport(cloud: cloud, peer: name, scope: .shared)
        manager = CloudSyncManager(
            store: env.store,
            transports: [.private: privateTransport, .shared: sharedTransport],
            accountStatus: { account }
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
