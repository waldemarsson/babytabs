import BabyTabsCore
import Foundation
import SwiftData

/// One-time import of the NAS backup into the local store. Records keep their original UUIDs and
/// anything already on the device is skipped, so importing the same file again changes nothing.
struct BackupImporter {
    let store: LocalStore

    /// Parses and validates a backup file. Off the main actor: a year of history is a few MB.
    nonisolated static func decode(_ data: Data) throws -> BackupDocument {
        try BackupDocument.decode(data)
    }

    func preview(_ document: BackupDocument) throws -> BackupPreview {
        try plan(document).preview
    }

    /// Writes everything new in one save, which also queues it for CloudKit upload.
    @discardableResult
    func importBackup(_ document: BackupDocument) throws -> BackupPreview {
        let plan = try plan(document)
        let context = store.context
        let household: StoredHousehold
        if let existing = try store.activeHousehold() {
            household = existing
            if existing.preferences != document.household.preferences {
                existing.preferences = document.household.preferences
                existing.updatedAt = store.now()
            }
        } else {
            // Keep the NAS household's id unless this device once had (and deleted) one with it.
            let taken = try context.fetch(FetchDescriptor<StoredHousehold>()).contains {
                $0.id == document.household.id
            }
            let id = taken ? UUID() : document.household.id
            household = StoredHousehold(
                id: id,
                createdAt: document.household.createdAt,
                updatedAt: store.now(),
                preferences: document.household.preferences,
                zoneScope: CloudScope.private.rawValue,
                zoneName: "household-\(id.uuidString.lowercased())"
            )
            context.insert(household)
        }
        for model in plan.stale { context.delete(model) }
        for baby in plan.babies {
            context.insert(
                StoredBaby(
                    id: baby.id,
                    householdId: household.id,
                    name: baby.name,
                    birthDate: baby.birthDate,
                    dueDate: baby.dueDate,
                    avatarColor: baby.avatarColor.rawValue,
                    createdAt: baby.createdAt,
                    updatedAt: store.now()
                ))
        }
        for event in plan.events {
            context.insert(
                StoredEvent(
                    id: event.id,
                    babyId: event.babyId,
                    type: event.type.rawValue,
                    startTime: event.startTime,
                    endTime: event.endTime,
                    createdAt: event.createdAt,
                    updatedAt: event.updatedAt,
                    notes: event.notes,
                    loggedByName: event.loggedByName,
                    eventDate: event.eventDate ?? Self.vitaminDDate(event),
                    dataJSON: event.dataJSON
                ))
        }
        for mark in plan.leapMarks {
            context.insert(
                StoredLeapMark(
                    id: mark.id,
                    babyId: mark.babyId,
                    leapNumber: mark.leapNumber,
                    mark: mark.mark.rawValue,
                    markedAt: mark.markedAt,
                    markedByName: mark.markedByName,
                    updatedAt: mark.markedAt
                ))
        }
        do {
            try store.saveLocalChanges()
        } catch {
            context.rollback()
            throw error
        }
        return plan.preview
    }

    // MARK: - Planning

    private struct Plan {
        var babies: [BackupDocument.BabyRecord] = []
        var events: [BackupDocument.EventRecord] = []
        var leapMarks: [BackupDocument.LeapMarkRecord] = []
        /// Tombstones from a deleted household that the backup brings back: removed before inserting,
        /// so no UUID or CloudKit record name ends up with two rows.
        var stale: [any PersistentModel] = []
        var preview = BackupPreview()
    }

    /// Splits the backup into new and already-present records without writing anything. Vitamin D
    /// doses (one per baby per day) and leap marks (one per baby per leap) also match by meaning,
    /// like their CloudKit record names, so a dose logged on the phone before importing isn't doubled.
    ///
    /// Live records count as present, and so do deletions made in the current household (a
    /// re-import doesn't undo them). Tombstones left by *Delete household* don't count.
    private func plan(_ document: BackupDocument) throws -> Plan {
        let context = store.context
        let activeId = try store.activeHousehold()?.id
        let storedBabies = try context.fetch(FetchDescriptor<StoredBaby>())
        let babyHousehold = Dictionary(storedBabies.map { ($0.id, $0.householdId) }) { first, _ in first }
        func present(_ deletedAt: Date?, babyId: UUID) -> Bool {
            deletedAt == nil || (activeId != nil && babyHousehold[babyId] == activeId)
        }
        func vitaminDKey(_ babyId: UUID, _ day: String) -> String { "\(babyId)/\(day)" }
        func markKey(_ babyId: UUID, _ leapNumber: Int) -> String { "\(babyId)/\(leapNumber)" }

        let (babies, staleBabies) = split(storedBabies) { present($0.deletedAt, babyId: $0.id) }
        let (events, staleEvents) = split(try context.fetch(FetchDescriptor<StoredEvent>())) {
            present($0.deletedAt, babyId: $0.babyId)
        }
        let (marks, staleMarks) = split(try context.fetch(FetchDescriptor<StoredLeapMark>())) {
            present($0.deletedAt, babyId: $0.babyId)
        }

        var babyIds = Set(babies.map(\.id))
        let knownBabies = Set(babies.filter { $0.deletedAt == nil }.map(\.id)).union(document.babies.map(\.id))
        var eventIds = Set(events.map(\.id))
        var vitaminDDays = Set(
            events.filter { $0.type == LocalEventType.vitamind.rawValue && $0.deletedAt == nil }
                .map { vitaminDKey($0.babyId, $0.eventDate ?? AppTimeZone.appDateString(at: $0.startTime)) })
        var markIds = Set(marks.map(\.id))
        var markKeys = Set(marks.map { markKey($0.babyId, $0.leapNumber) })

        var plan = Plan()
        plan.preview.existingBabyNames =
            babies
            .filter { $0.householdId == activeId && $0.deletedAt == nil }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            .map(\.name)
        for baby in document.babies {
            plan.preview.babyNames.append(baby.name)
            if babyIds.insert(baby.id).inserted { plan.babies.append(baby) }
        }
        for (index, event) in document.events.enumerated() {
            guard knownBabies.contains(event.babyId) else {
                throw BackupImportError.invalid("events[\(index)].babyId")
            }
            switch event.type {
            case .sleep: plan.preview.sleeps += 1
            case .breast: plan.preview.breastfeeds += 1
            case .bottle: plan.preview.bottles += 1
            case .diaper: plan.preview.diapers += 1
            case .vitamind: plan.preview.vitaminD += 1
            case .weight: plan.preview.weights += 1
            }
            plan.preview.firstEvent = min(plan.preview.firstEvent ?? event.startTime, event.startTime)
            plan.preview.lastEvent = max(plan.preview.lastEvent ?? event.startTime, event.startTime)
            var isNew = eventIds.insert(event.id).inserted
            if isNew, event.type == .vitamind, let day = event.eventDate ?? Self.vitaminDDate(event) {
                isNew = vitaminDDays.insert(vitaminDKey(event.babyId, day)).inserted
            }
            if isNew { plan.events.append(event) }
        }
        for (index, mark) in document.leapMarks.enumerated() {
            guard knownBabies.contains(mark.babyId) else {
                throw BackupImportError.invalid("leapMarks[\(index)].babyId")
            }
            plan.preview.leapMarks += 1
            let isNew =
                markIds.insert(mark.id).inserted && markKeys.insert(markKey(mark.babyId, mark.leapNumber)).inserted
            if isNew { plan.leapMarks.append(mark) }
        }

        let newBabyIds = Set(plan.babies.map(\.id))
        let newEventIds = Set(plan.events.map(\.id))
        let newDoseKeys = Set(
            plan.events.compactMap { event in
                (event.eventDate ?? Self.vitaminDDate(event)).map { vitaminDKey(event.babyId, $0) }
            })
        let newMarkIds = Set(plan.leapMarks.map(\.id))
        let newMarkKeys = Set(plan.leapMarks.map { markKey($0.babyId, $0.leapNumber) })
        plan.stale += staleBabies.filter { newBabyIds.contains($0.id) } as [any PersistentModel]
        plan.stale +=
            staleEvents.filter { event in
                newEventIds.contains(event.id)
                    || (event.type == LocalEventType.vitamind.rawValue
                        && newDoseKeys.contains(
                            vitaminDKey(event.babyId, event.eventDate ?? AppTimeZone.appDateString(at: event.startTime))
                        ))
            } as [any PersistentModel]
        plan.stale +=
            staleMarks.filter {
                newMarkIds.contains($0.id) || newMarkKeys.contains(markKey($0.babyId, $0.leapNumber))
            } as [any PersistentModel]

        plan.preview.newRecords = plan.babies.count + plan.events.count + plan.leapMarks.count
        plan.preview.existingRecords =
            document.babies.count + document.events.count + document.leapMarks.count
            - plan.preview.newRecords
        return plan
    }

    private func split<Model>(_ models: [Model], present: (Model) -> Bool) -> (present: [Model], stale: [Model]) {
        var kept: [Model] = []
        var stale: [Model] = []
        for model in models {
            if present(model) { kept.append(model) } else { stale.append(model) }
        }
        return (kept, stale)
    }

    // MARK: - Validation

    /// The Stockholm day a vitamin D dose counts for; `nil` for every other event type.
    nonisolated private static func vitaminDDate(_ event: BackupDocument.EventRecord) -> String? {
        event.type == .vitamind ? AppTimeZone.appDateString(at: event.startTime) : nil
    }
}
