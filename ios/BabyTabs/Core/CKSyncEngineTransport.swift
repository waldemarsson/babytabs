import CloudKit
import Foundation
import OSLog

/// `CloudSyncTransport` over one `CKSyncEngine`. The engine syncs automatically (push notifications
/// via its database subscription, plus batching and retries); its state is persisted per scope in
/// Application Support so a relaunch fetches only what changed.
final class CKSyncEngineTransport: CloudSyncTransport, CKSyncEngineDelegate {
    weak var delegate: (any CloudSyncTransportDelegate)?

    private let database: CKDatabase
    private let scope: CloudScope
    private let stateURL: URL
    private var cachedEngine: CKSyncEngine?

    private static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "CloudSync")

    init(database: CKDatabase, scope: CloudScope, stateDirectory: URL) {
        self.database = database
        self.scope = scope
        self.stateURL = stateDirectory.appending(path: "sync-state-\(scope.rawValue).json")
    }

    /// Created on first use, so nothing touches CloudKit until there is an account.
    private var engine: CKSyncEngine {
        if let cachedEngine { return cachedEngine }
        let configuration = CKSyncEngine.Configuration(
            database: database, stateSerialization: loadState(), delegate: self)
        let engine = CKSyncEngine(configuration)
        cachedEngine = engine
        return engine
    }

    func enqueue(saves: [CKRecord.ID]) {
        engine.state.add(pendingRecordZoneChanges: saves.map { .saveRecord($0) })
    }

    func enqueue(saveZone: CKRecordZone.ID) {
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: saveZone))])
    }

    func enqueue(deleteZone: CKRecordZone.ID) {
        engine.state.add(pendingDatabaseChanges: [.deleteZone(deleteZone)])
    }

    func enqueue(deletes: [CKRecord.ID]) {
        engine.state.add(pendingRecordZoneChanges: deletes.map { .deleteRecord($0) })
    }

    func isPending(_ id: CKRecord.ID) -> Bool {
        engine.state.pendingRecordZoneChanges.contains(.saveRecord(id))
    }

    var hasPendingChanges: Bool {
        !engine.state.pendingRecordZoneChanges.isEmpty || !engine.state.pendingDatabaseChanges.isEmpty
    }

    func sendChanges() async throws {
        try await engine.sendChanges()
    }

    func fetchChanges() async throws {
        try await engine.fetchChanges()
    }

    /// Transient zone save and delete failures go back in the queue (the same codes `CloudSyncManager.didSend`
    /// retries for records); anything else would fail the same way forever.
    nonisolated static func retriesZoneSave(after error: CKError) -> Bool {
        switch error.code {
        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited,
            .zoneBusy, .notAuthenticated, .accountTemporarilyUnavailable, .quotaExceeded:
            true
        default:
            false
        }
    }

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)
            delegate?.pendingChangesChanged()
        case .accountChange:
            await delegate?.accountChanged()
        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions {
                delegate?.didDeleteZone(deletion.zoneID, scope: scope)
            }
        case .fetchedRecordZoneChanges(let changes):
            delegate?.didFetch(
                records: changes.modifications.map(\.record),
                deletions: changes.deletions.map(\.recordID),
                scope: scope
            )
        case .sentRecordZoneChanges(let sent):
            delegate?.didSend(
                saved: sent.savedRecords,
                failed: sent.failedRecordSaves.map { ($0.record, $0.error) },
                scope: scope
            )
        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                let retry = Self.retriesZoneSave(after: failure.error)
                Self.log.error(
                    "Zone save failed, \(retry ? "retrying" : "dropped", privacy: .public): \(CloudSyncManager.diagnostics(for: failure.error), privacy: .public)"
                )
                if retry { syncEngine.state.add(pendingDatabaseChanges: [.saveZone(failure.zone)]) }
            }
            var deletedZones = sent.deletedZoneIDs
            for (zoneID, error) in sent.failedZoneDeletes {
                // Anything that would fail the same way again (the zone is already gone) is over.
                if Self.retriesZoneSave(after: error) {
                    syncEngine.state.add(pendingDatabaseChanges: [.deleteZone(zoneID)])
                } else {
                    deletedZones.append(zoneID)
                }
            }
            delegate?.didSend(deletedZones: deletedZones, scope: scope)
        case .didFetchRecordZoneChanges(let fetched):
            // A shared zone this caregiver lost access to can fail the fetch instead of arriving
            // as a database deletion.
            if scope == .shared, let error = fetched.error,
                [.zoneNotFound, .userDeletedZone, .permissionFailure].contains(error.code)
            {
                delegate?.didDeleteZone(fetched.zoneID, scope: scope)
            }
        case .willFetchChanges:
            delegate?.willFetchChanges(scope: scope)
        case .didFetchChanges:
            await delegate?.didFinishFetchChanges(scope: scope)
        case .willSendChanges:
            delegate?.willSendChanges(scope: scope)
        case .didSendChanges:
            await delegate?.didFinishSendChanges(scope: scope)
        case .willFetchRecordZoneChanges:
            break
        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async
        -> CKSyncEngine.RecordZoneChangeBatch?
    {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] id in
            await self?.record(for: id, syncEngine: syncEngine)
        }
    }

    private func record(for id: CKRecord.ID, syncEngine: CKSyncEngine) -> CKRecord? {
        guard let record = delegate?.recordToSave(id, scope: scope) else {
            // Nothing left locally to send for it.
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            return nil
        }
        return record
    }

    // MARK: State

    /// A missing or unreadable state means a full fetch; local unsynced records are re-queued by
    /// `CloudSyncManager` on start, so nothing is lost.
    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        do {
            try FileManager.default.createDirectory(
                at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
        } catch {
            Self.log.error("Saving sync state failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
