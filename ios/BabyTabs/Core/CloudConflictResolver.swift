import BabyTabsCore
import CloudKit
import Foundation

/// Deterministic merge for a record this device changed while the server copy changed too
/// (`CKError.serverRecordChanged`, or a fetch that lands while a local save is still pending).
/// Every device resolves the same pair to the same values, so peers converge.
enum CloudConflictResolver {
    private typealias F = CloudSchema.Field

    /// The server record (so its change tag is kept and the retry succeeds) carrying the merged values.
    static func merge(local: CKRecord, server: CKRecord) -> CKRecord {
        let merged = server.copy() as! CKRecord
        switch (server.recordType, server[F.type] as? String) {
        case (CloudSchema.RecordType.event, LocalEventType.vitamind.rawValue):
            if vitaminDWinner(local: local, server: server) === local { copyValues(from: local, to: merged) }
        case (CloudSchema.RecordType.event, LocalEventType.breast.rawValue):
            mergeBreastfeed(local: local, server: server, into: merged)
        default:
            let winner = newer(local, server)
            if winner === local { copyValues(from: local, to: merged) }
            // A stop is never lost to a concurrent edit of the same sleep.
            if server[F.type] as? String == LocalEventType.sleep.rawValue, merged[F.endTime] == nil {
                let loser = winner === local ? server : local
                merged[F.endTime] = loser[F.endTime] as? Date
            }
        }
        return merged
    }

    /// Whether two records carry the same field values (system fields aside).
    static func sameValues(_ lhs: CKRecord, _ rhs: CKRecord) -> Bool {
        let keys = Set(lhs.allKeys()).union(rhs.allKeys())
        return keys.allSatisfy { key in
            switch (lhs[key], rhs[key]) {
            case (nil, nil): true
            case (let l?, let r?): (l as? NSObject)?.isEqual(r) ?? false
            default: false
            }
        }
    }

    // MARK: Rules

    /// Earliest live dose of the day wins. When one side deleted it, the later action wins: a re-log
    /// after a delete brings it back, a delete after a dose removes it.
    private static func vitaminDWinner(local: CKRecord, server: CKRecord) -> CKRecord {
        let localDeleted = local[F.deletedAt] != nil
        let serverDeleted = server[F.deletedAt] != nil
        switch (localDeleted, serverDeleted) {
        case (false, false):
            let localStart = local[F.startTime] as? Date ?? .distantFuture
            let serverStart = server[F.startTime] as? Date ?? .distantFuture
            return localStart < serverStart ? local : server
        case (true, true):
            return server
        default:
            return newer(local, server)
        }
    }

    /// Unions both sides' segments so neither a side switch nor a pause is dropped; other fields go
    /// to the most recent edit.
    private static func mergeBreastfeed(local: CKRecord, server: CKRecord, into merged: CKRecord) {
        let winner = newer(local, server)
        if winner === local { copyValues(from: local, to: merged) }

        let localPayload = LocalEventJSON.decode(BreastFeedPayload.self, from: local[F.data] as? String ?? "")
        let serverPayload = LocalEventJSON.decode(BreastFeedPayload.self, from: server[F.data] as? String ?? "")
        guard let localPayload, let serverPayload, localPayload.segments != serverPayload.segments else { return }

        var segments = unionSegments(localPayload.segments, serverPayload.segments)
        // A switch on either device closes the segment before it.
        for index in segments.indices.dropLast() {
            let nextStart = segments[index + 1].startedAt
            if segments[index].endedAt.map({ $0 > nextStart }) ?? true {
                segments[index].endedAt = nextStart
            }
        }
        // A pause or finish on either device (its newest segment closed) closes the merged open one.
        for payload in [localPayload, serverPayload] {
            guard let closedAt = payload.segments.last?.endedAt,
                let last = segments.indices.last,
                segments[last].endedAt == nil,
                segments[last].startedAt < closedAt
            else { continue }
            segments[last].endedAt = closedAt
        }

        let recommended = (winner === local ? localPayload : serverPayload).recommendedStartSide
        merged[F.data] = LocalEventJSON.encode(BreastFeedPayload(segments: segments, recommendedStartSide: recommended))
        if let first = segments.first { merged[F.startTime] = first.startedAt }
        // A segment still open (a switch or resume after the other device finished) keeps the
        // feed running; a finished feed never has an open segment.
        let finished =
            (local[F.endTime] != nil || server[F.endTime] != nil) && segments.allSatisfy { $0.endedAt != nil }
        merged[F.endTime] = finished ? segments.compactMap(\.endedAt).max() : nil
    }

    /// Segments keyed by side and start; when both sides have the same segment, a closed end beats an
    /// open one and the earlier close wins.
    private static func unionSegments(_ lhs: [BreastSegment], _ rhs: [BreastSegment]) -> [BreastSegment] {
        var bySegment: [String: BreastSegment] = [:]
        for segment in lhs + rhs {
            let key = "\(segment.side.rawValue)-\(segment.startedAt.timeIntervalSinceReferenceDate)"
            guard let existing = bySegment[key] else {
                bySegment[key] = segment
                continue
            }
            let ends = [existing.endedAt, segment.endedAt].compactMap { $0 }
            bySegment[key]?.endedAt = ends.min()
        }
        return bySegment.values.sorted { $0.startedAt < $1.startedAt }
    }

    // MARK: Helpers

    /// Latest `updatedAt` wins; the server wins a tie so both devices pick the same side.
    private static func newer(_ local: CKRecord, _ server: CKRecord) -> CKRecord {
        let localUpdated = local[F.updatedAt] as? Date ?? .distantPast
        let serverUpdated = server[F.updatedAt] as? Date ?? .distantPast
        return localUpdated > serverUpdated ? local : server
    }

    private static func copyValues(from source: CKRecord, to target: CKRecord) {
        for key in Set(source.allKeys()).union(target.allKeys()) {
            target[key] = source[key]
        }
    }
}
