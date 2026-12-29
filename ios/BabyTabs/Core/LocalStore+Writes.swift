import BabyTabsCore
import Foundation
import SwiftData

extension LocalStore {
    static let minWeightGrams = 200
    static let maxWeightGrams = 30_000
    nonisolated static let minLeapNumber = LeapSchedule.minLeapNumber
    nonisolated static let maxLeapNumber = LeapSchedule.maxLeapNumber

    // MARK: - Household

    @discardableResult
    func createHousehold() throws -> Household {
        if try activeHousehold() != nil {
            throw LocalStoreError.conflict(.householdAlreadyExists)
        }
        let timestamp = now()
        let id = UUID()
        let stored = StoredHousehold(
            id: id,
            createdAt: timestamp,
            updatedAt: timestamp,
            preferences: .default,
            zoneScope: "private",
            zoneName: "household-\(id.uuidString.lowercased())"
        )
        context.insert(stored)
        try saveLocalChanges()
        return try mapHousehold(stored)
    }

    @discardableResult
    func updatePreferences(_ preferences: HouseholdPreferences) throws -> Household {
        guard (0...23).contains(preferences.vitaminDWarningHour) else {
            throw LocalStoreError.validation(
                field: "vitaminDWarningHour", message: "vitaminDWarningHour must be between 0 and 23.")
        }
        guard let stored = try activeHousehold() else {
            throw LocalStoreError.notFound("Household was not found.")
        }
        stored.preferences = preferences
        stored.updatedAt = now()
        try saveLocalChanges()
        return try mapHousehold(stored)
    }

    func deleteHousehold() throws {
        guard let stored = try activeHousehold() else {
            throw LocalStoreError.notFound("Household was not found.")
        }
        let timestamp = now()
        stored.deletedAt = timestamp
        stored.updatedAt = timestamp

        let babies = try context.fetch(FetchDescriptor<StoredBaby>())
            .filter { $0.householdId == stored.id && $0.deletedAt == nil }
        let babyIds = Set(babies.map(\.id))
        for baby in babies {
            baby.deletedAt = timestamp
            baby.updatedAt = timestamp
        }
        if !babyIds.isEmpty {
            for event in try context.fetch(FetchDescriptor<StoredEvent>())
            where babyIds.contains(event.babyId) && event.deletedAt == nil {
                event.deletedAt = timestamp
                event.updatedAt = timestamp
            }
            for mark in try context.fetch(FetchDescriptor<StoredLeapMark>())
            where babyIds.contains(mark.babyId) && mark.deletedAt == nil {
                mark.deletedAt = timestamp
                mark.updatedAt = timestamp
            }
        }
        try saveLocalChanges()
    }

    // MARK: - Babies

    @discardableResult
    func addBaby(
        name: String, birthDate: String, dueDate: String? = nil, avatarColor: AvatarColor,
        nightWindow: NightWindow = .default, createsHousehold: Bool = false
    ) throws -> Baby {
        // First, so an invalid baby never leaves an empty household behind.
        let trimmed = try validateBabyFields(name: name, birthDate: birthDate, dueDate: dueDate)
        if createsHousehold, try activeHousehold() == nil { try createHousehold() }
        guard let household = try activeHousehold() else {
            throw LocalStoreError.notFound("Household was not found.")
        }
        let timestamp = now()
        let stored = StoredBaby(
            householdId: household.id,
            name: trimmed,
            birthDate: birthDate,
            dueDate: dueDate,
            avatarColor: avatarColor.rawValue,
            createdAt: timestamp,
            updatedAt: timestamp
        )
        stored.nightWindow = nightWindow
        context.insert(stored)
        try saveLocalChanges()
        return mapBaby(stored)
    }

    @discardableResult
    func updateBaby(
        id: UUID, name: String, birthDate: String, dueDate: String?, avatarColor: AvatarColor,
        nightWindow: NightWindow = .default
    ) throws -> Baby {
        let trimmed = try validateBabyFields(name: name, birthDate: birthDate, dueDate: dueDate)
        let stored = try requireBaby(id: id)
        stored.name = trimmed
        stored.birthDate = birthDate
        stored.dueDate = dueDate
        stored.avatarColor = avatarColor.rawValue
        stored.nightWindow = nightWindow
        stored.updatedAt = now()
        try saveLocalChanges()
        return mapBaby(stored)
    }

    func removeBaby(id: UUID) throws {
        let stored = try requireBaby(id: id)
        let timestamp = now()
        stored.deletedAt = timestamp
        stored.updatedAt = timestamp

        for event in try activeEvents(babyId: id) {
            event.deletedAt = timestamp
            event.updatedAt = timestamp
        }
        for mark in try context.fetch(FetchDescriptor<StoredLeapMark>())
        where mark.babyId == id && mark.deletedAt == nil {
            mark.deletedAt = timestamp
            mark.updatedAt = timestamp
        }
        try saveLocalChanges()
    }

    // MARK: - Sleep

    @discardableResult
    func startSleep(babyId: UUID, startTime: Date? = nil) throws -> EventResponse {
        let baby = try requireBaby(id: babyId)
        let sleep = LocalEventType.sleep.rawValue
        let hasActiveSleep =
            try context.fetchCount(
                FetchDescriptor<StoredEvent>(
                    predicate: #Predicate {
                        $0.babyId == babyId && $0.deletedAt == nil && $0.type == sleep && $0.endTime == nil
                    })) > 0
        if hasActiveSleep {
            throw LocalStoreError.conflict(.activeSleepExists)
        }
        let timestamp = now()
        if let startTime {
            // The same rules as editing a sleep's start.
            if startTime > timestamp {
                throw LocalStoreError.validation(field: "startTime", message: "startTime must not be in the future.")
            }
            try validateWithinBabysDays(field: "startTime", at: startTime, birthDate: baby.birthDate, now: timestamp)
        }
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.sleep.rawValue,
            startTime: startTime ?? timestamp,
            endTime: nil,
            createdAt: timestamp,
            updatedAt: timestamp,
            loggedByName: caregiverName(),
            dataJSON: "{}"
        )
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    /// A sleep that already ended, logged in one step. Rejected when it is empty, ends in the
    /// future, starts before the birth date, runs over 24 h, or overlaps another of the baby's sleeps
    /// (running ones included); touching end-to-start is fine. `kind` is the parent's night/nap call,
    /// `nil` = automatic.
    @discardableResult
    func logCompletedSleep(
        babyId: UUID, startTime: Date, endTime: Date, notes: String?, kind: SleepKind? = nil
    ) throws -> EventResponse {
        let baby = try requireBaby(id: babyId)
        let timestamp = now()
        guard endTime > startTime else {
            throw LocalStoreError.validation(field: "endTime", message: "endTime must be after startTime.")
        }
        if endTime > timestamp {
            throw LocalStoreError.validation(field: "endTime", message: "endTime must not be in the future.")
        }
        try validateWithinBabysDays(field: "startTime", at: startTime, birthDate: baby.birthDate, now: timestamp)
        if endTime.timeIntervalSince(startTime) > 24 * 3600 {
            throw LocalStoreError.validation(field: "duration", message: "A sleep can't be longer than 24 hours.")
        }
        let sleep = LocalEventType.sleep.rawValue
        let open = Date.distantFuture
        let overlapping = try context.fetchCount(
            FetchDescriptor<StoredEvent>(
                predicate: #Predicate {
                    $0.babyId == babyId && $0.deletedAt == nil && $0.type == sleep && $0.startTime < endTime
                        && ($0.endTime ?? open) > startTime
                }))
        if overlapping > 0 {
            throw LocalStoreError.conflict(.sleepOverlaps)
        }
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.sleep.rawValue,
            startTime: startTime,
            endTime: endTime,
            createdAt: timestamp,
            updatedAt: timestamp,
            loggedByName: caregiverName(),
            dataJSON: kind.map { LocalEventJSON.encode(SleepPayload(kind: $0)) } ?? "{}"
        )
        let trimmed = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        event.notes = trimmed.isEmpty ? nil : trimmed
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    @discardableResult
    func stopSleep(eventId: UUID) throws -> EventResponse {
        let event = try requireEvent(id: eventId)
        guard event.type == LocalEventType.sleep.rawValue else {
            throw LocalStoreError.notFound("Sleep event '\(eventId.uuidString.lowercased())' was not found.")
        }
        if event.endTime != nil {
            throw LocalStoreError.conflict(.sleepAlreadyStopped)
        }
        let timestamp = now()
        event.endTime = timestamp
        event.updatedAt = timestamp
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    // MARK: - Breastfeed

    @discardableResult
    func startBreast(babyId: UUID, side: BreastSide, notes: String? = nil) throws -> BreastSession {
        _ = try requireBaby(id: babyId)
        // Only the baby's latest breastfeed by startTime counts as running (`docs/architecture.md:159`).
        let latestBreast = try latestEvent(babyId: babyId, types: [.breast])
        if let latestBreast, latestBreast.endTime == nil {
            throw LocalStoreError.conflict(.activeBreastfeedExists)
        }

        let timestamp = now()
        let recommended = BreastRecommendation.recommend(
            segments: try lastCompletedBreastData(babyId: babyId)?.segments)
        let payload = BreastFeedPayload(
            segments: [BreastSegment(side: side, startedAt: timestamp, endedAt: nil)],
            recommendedStartSide: recommended?.side
        )
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.breast.rawValue,
            startTime: timestamp,
            endTime: nil,
            createdAt: timestamp,
            updatedAt: timestamp,
            notes: notes,
            loggedByName: caregiverName(),
            dataJSON: LocalEventJSON.encode(payload)
        )
        context.insert(event)
        try saveLocalChanges()
        return mapBreastSession(event, payload: payload)
    }

    @discardableResult
    func switchBreast(eventId: UUID) throws -> BreastSession {
        let (event, payload) = try requireActiveBreastEvent(id: eventId)
        guard let openIndex = payload.segments.lastIndex(where: { $0.endedAt == nil }) else {
            throw LocalStoreError.conflict(.breastfeedNoActiveSegment)
        }
        let timestamp = now()
        var segments = payload.segments
        let current = segments[openIndex]
        segments[openIndex].endedAt = timestamp
        let nextSide: BreastSide = current.side == .left ? .right : .left
        segments.append(BreastSegment(side: nextSide, startedAt: timestamp, endedAt: nil))

        let updated = BreastFeedPayload(segments: segments, recommendedStartSide: payload.recommendedStartSide)
        event.dataJSON = LocalEventJSON.encode(updated)
        event.updatedAt = timestamp
        try saveLocalChanges()
        return mapBreastSession(event, payload: updated)
    }

    @discardableResult
    func pauseBreast(eventId: UUID) throws -> BreastSession {
        let (event, payload) = try requireActiveBreastEvent(id: eventId)
        guard let openIndex = payload.segments.lastIndex(where: { $0.endedAt == nil }) else {
            throw LocalStoreError.conflict(
                payload.segments.isEmpty ? .breastfeedInvalidState : .breastfeedAlreadyPaused)
        }
        let timestamp = now()
        var segments = payload.segments
        segments[openIndex].endedAt = timestamp

        let updated = BreastFeedPayload(segments: segments, recommendedStartSide: payload.recommendedStartSide)
        event.dataJSON = LocalEventJSON.encode(updated)
        event.updatedAt = timestamp
        try saveLocalChanges()
        return mapBreastSession(event, payload: updated)
    }

    /// Opens a segment on `side`, or on the last segment's side without one.
    @discardableResult
    func resumeBreast(eventId: UUID, side: BreastSide? = nil) throws -> BreastSession {
        let (event, payload) = try requireActiveBreastEvent(id: eventId)
        if payload.segments.contains(where: { $0.endedAt == nil }) {
            throw LocalStoreError.conflict(.breastfeedNotPaused)
        }
        guard let lastSegment = payload.segments.last else {
            throw LocalStoreError.conflict(.breastfeedInvalidState)
        }
        let timestamp = now()
        var segments = payload.segments
        segments.append(BreastSegment(side: side ?? lastSegment.side, startedAt: timestamp, endedAt: nil))

        let updated = BreastFeedPayload(segments: segments, recommendedStartSide: payload.recommendedStartSide)
        event.dataJSON = LocalEventJSON.encode(updated)
        event.updatedAt = timestamp
        try saveLocalChanges()
        return mapBreastSession(event, payload: updated)
    }

    @discardableResult
    func finishBreast(eventId: UUID) throws -> EventResponse {
        let (event, payload) = try requireActiveBreastEvent(id: eventId)
        let timestamp = now()
        var segments = payload.segments
        if let openIndex = segments.lastIndex(where: { $0.endedAt == nil }) {
            segments[openIndex].endedAt = timestamp
        }
        let updated = BreastFeedPayload(segments: segments, recommendedStartSide: payload.recommendedStartSide)

        // Shrink window to segments so finishing while paused ends at the last segment, never `now`.
        let startTime = segments.first?.startedAt ?? event.startTime
        let endTime = segments.last?.endedAt ?? timestamp

        event.dataJSON = LocalEventJSON.encode(updated)
        event.startTime = startTime
        event.endTime = endTime
        event.updatedAt = timestamp
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    // MARK: - Bottle, Solids, Diaper, Vitamin D

    @discardableResult
    func logBottle(babyId: UUID, amountMl: Int, fedAt: Date? = nil, notes: String? = nil) throws -> EventResponse {
        guard amountMl > 0 else {
            throw LocalStoreError.validation(field: "amountMl", message: "amountMl must be greater than 0.")
        }
        let baby = try requireBaby(id: babyId)
        let currentNow = now()
        if let fedAt {
            try Self.validateInstant(fedAt, birthDate: baby.birthDate, now: currentNow)
        }
        let timestamp = fedAt ?? currentNow
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.bottle.rawValue,
            startTime: timestamp,
            endTime: timestamp,
            createdAt: currentNow,
            updatedAt: currentNow,
            notes: notes,
            loggedByName: caregiverName(),
            dataJSON: LocalEventJSON.encode(BottleFeedPayload(amountMl: amountMl))
        )
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    @discardableResult
    func logSolids(babyId: UUID, size: SolidsSize, fedAt: Date? = nil, notes: String? = nil) throws -> EventResponse {
        let baby = try requireBaby(id: babyId)
        let currentNow = now()
        if let fedAt {
            try Self.validateInstant(fedAt, birthDate: baby.birthDate, now: currentNow)
        }
        let timestamp = fedAt ?? currentNow
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.solids.rawValue,
            startTime: timestamp,
            endTime: timestamp,
            createdAt: currentNow,
            updatedAt: currentNow,
            notes: notes,
            loggedByName: caregiverName(),
            dataJSON: LocalEventJSON.encode(SolidsPayload(size: size))
        )
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    @discardableResult
    func logDiaper(babyId: UUID, pee: Bool, poop: Bool, size: DiaperSize?, changedAt: Date? = nil, notes: String? = nil)
        throws -> EventResponse
    {
        try validateDiaperData(pee: pee, poop: poop, size: size)
        let baby = try requireBaby(id: babyId)
        let currentNow = now()
        if let changedAt {
            try Self.validateInstant(changedAt, birthDate: baby.birthDate, now: currentNow)
        }
        let timestamp = changedAt ?? currentNow
        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.diaper.rawValue,
            startTime: timestamp,
            endTime: timestamp,
            createdAt: currentNow,
            updatedAt: currentNow,
            notes: notes,
            loggedByName: caregiverName(),
            dataJSON: LocalEventJSON.encode(DiaperPayload(pee: pee, poop: poop, size: size))
        )
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    @discardableResult
    func logVitaminD(babyId: UUID) throws -> EventResponse {
        _ = try requireBaby(id: babyId)
        let currentNow = now()
        let appDate = AppTimeZone.appDateString(at: currentNow)
        let (dayStart, dayEnd) = try validDayRange(appDate, field: "date")

        let vitamind = LocalEventType.vitamind.rawValue
        let loggedDate: String? = appDate
        let alreadyLogged =
            try context.fetchCount(
                FetchDescriptor<StoredEvent>(
                    predicate: #Predicate {
                        $0.babyId == babyId && $0.deletedAt == nil && $0.type == vitamind
                            && (($0.startTime >= dayStart && $0.startTime < dayEnd) || $0.eventDate == loggedDate)
                    })) > 0
        if alreadyLogged {
            throw LocalStoreError.conflict(.vitaminDAlreadyLogged)
        }

        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.vitamind.rawValue,
            startTime: currentNow,
            endTime: currentNow,
            createdAt: currentNow,
            updatedAt: currentNow,
            loggedByName: caregiverName(),
            eventDate: appDate,
            dataJSON: LocalEventJSON.encode(VitaminDPayload(drops: VitaminDPayload.dailyDrops))
        )
        context.insert(event)
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    // MARK: - Weight

    @discardableResult
    func logWeight(babyId: UUID, measuredOn: String, grams: Int, notes: String? = nil) throws -> Weight {
        try validateWeightGrams(grams)
        let baby = try requireBaby(id: babyId)
        let currentNow = now()
        let startTime = try validateMeasuredOn(measuredOn, birthDate: baby.birthDate, now: currentNow)

        let event = StoredEvent(
            babyId: babyId,
            type: LocalEventType.weight.rawValue,
            startTime: startTime,
            endTime: nil,
            createdAt: currentNow,
            updatedAt: currentNow,
            notes: notes,
            loggedByName: caregiverName(),
            dataJSON: LocalEventJSON.encode(WeightPayload(grams: grams))
        )
        context.insert(event)
        try saveLocalChanges()
        return mapWeight(event)
    }

    @discardableResult
    func editWeight(eventId: UUID, measuredOn: String? = nil, grams: Int? = nil, notes: String? = nil) throws -> Weight
    {
        let event = try requireEvent(id: eventId)
        guard event.type == LocalEventType.weight.rawValue else {
            throw LocalStoreError.notFound("Weight event '\(eventId.uuidString.lowercased())' was not found.")
        }
        let baby = try requireBaby(id: event.babyId)
        let currentNow = now()
        let currentPayload = LocalEventJSON.decode(WeightPayload.self, from: event.dataJSON) ?? WeightPayload(grams: 0)
        try validateWeightGrams(grams ?? currentPayload.grams)

        if let measuredOn {
            event.startTime = try validateMeasuredOn(measuredOn, birthDate: baby.birthDate, now: currentNow)
        }
        if let grams {
            event.dataJSON = LocalEventJSON.encode(WeightPayload(grams: grams))
        }
        if let notes {
            event.notes = notes.isEmpty ? nil : notes
        }
        event.updatedAt = currentNow
        try saveLocalChanges()
        return mapWeight(event)
    }

    func deleteWeight(eventId: UUID) throws {
        let event = try requireEvent(id: eventId)
        guard event.type == LocalEventType.weight.rawValue else {
            throw LocalStoreError.notFound("Weight event '\(eventId.uuidString.lowercased())' was not found.")
        }
        let timestamp = now()
        event.deletedAt = timestamp
        event.updatedAt = timestamp
        try saveLocalChanges()
    }

    // MARK: - Generic Event Edit & Delete

    @discardableResult
    func editEvent(eventId: UUID, patch: EventEditPatch) throws -> EventResponse {
        let event = try requireEvent(id: eventId)
        let baby = try requireBaby(id: event.babyId)
        guard let eventType = LocalEventType(rawValue: event.type) else {
            throw LocalStoreError.notFound("Event '\(eventId.uuidString.lowercased())' was not found.")
        }
        if let illegalField = Self.findIllegalField(for: eventType, patch: patch) {
            throw LocalStoreError.validation(
                field: illegalField, message: "\(illegalField) is not editable for \(event.type) events.")
        }

        let currentNow = now()
        // Before anything is written, so a rejected time leaves the rest of the edit out too.
        if [.bottle, .diaper, .solids].contains(eventType), let time = patch.startTime {
            try Self.validateInstant(time, birthDate: baby.birthDate, now: currentNow)
        }
        switch eventType {
        case .bottle:
            if let amountMl = patch.amountMl {
                guard amountMl > 0 else {
                    throw LocalStoreError.validation(field: "amountMl", message: "amountMl must be greater than 0.")
                }
                event.dataJSON = LocalEventJSON.encode(BottleFeedPayload(amountMl: amountMl))
            }
            if let time = patch.startTime { Self.move(event, to: time) }
        case .breast:
            if let segments = patch.segments {
                guard event.endTime != nil else {
                    throw LocalStoreError.validation(
                        field: "segments",
                        message: "Active breastfeed sessions must be finished before their segments can be edited.")
                }
                try Self.validateSegments(segments, birthDate: baby.birthDate, now: currentNow)
                let current =
                    LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON)
                    ?? BreastFeedPayload(segments: [])
                let updated = BreastFeedPayload(segments: segments, recommendedStartSide: current.recommendedStartSide)
                event.dataJSON = LocalEventJSON.encode(updated)
                event.startTime = segments[0].startedAt
                event.endTime = segments[segments.count - 1].endedAt
            }
        case .diaper:
            if patch.pee != nil || patch.poop != nil || patch.diaperSize != nil {
                let current =
                    LocalEventJSON.decode(DiaperPayload.self, from: event.dataJSON)
                    ?? DiaperPayload(pee: false, poop: false)
                let updatedPee = patch.pee ?? current.pee
                let updatedPoop = patch.poop ?? current.poop
                if !updatedPee && !updatedPoop && patch.diaperSize != nil {
                    throw LocalStoreError.validation(
                        field: "size", message: "size must be omitted for an empty diaper.")
                }
                let updatedSize: DiaperSize? =
                    (!updatedPee && !updatedPoop) ? nil : (patch.diaperSize ?? current.resolvedSize)
                try validateDiaperData(pee: updatedPee, poop: updatedPoop, size: updatedSize)
                event.dataJSON = LocalEventJSON.encode(
                    DiaperPayload(pee: updatedPee, poop: updatedPoop, size: updatedSize))
            }
            if let time = patch.startTime { Self.move(event, to: time) }
        case .sleep:
            if event.endTime == nil && patch.endTime != nil {
                throw LocalStoreError.validation(
                    field: "endTime", message: "Active sleep sessions must be stopped via stop sleep.")
            }
            if let newStart = patch.startTime {
                if newStart > currentNow {
                    throw LocalStoreError.validation(
                        field: "startTime", message: "startTime must not be in the future.")
                }
                try validateWithinBabysDays(
                    field: "startTime", at: newStart, birthDate: baby.birthDate, now: currentNow)
            }
            if let newEnd = patch.endTime {
                try validateWithinBabysDays(field: "endTime", at: newEnd, birthDate: baby.birthDate, now: currentNow)
            }
            let effectiveStart = patch.startTime ?? event.startTime
            let effectiveEnd = patch.endTime ?? event.endTime
            if let effectiveEnd, effectiveEnd < effectiveStart {
                throw LocalStoreError.validation(
                    field: "endTime", message: "endTime must be greater than or equal to startTime.")
            }
            if let newStart = patch.startTime { event.startTime = newStart }
            if let newEnd = patch.endTime { event.endTime = newEnd }
            if let kind = patch.sleepKind { event.dataJSON = LocalEventJSON.encode(SleepPayload(kind: kind)) }
        case .weight:
            let current = LocalEventJSON.decode(WeightPayload.self, from: event.dataJSON) ?? WeightPayload(grams: 0)
            try validateWeightGrams(patch.grams ?? current.grams)
            if let measuredOn = patch.measuredOn {
                event.startTime = try validateMeasuredOn(measuredOn, birthDate: baby.birthDate, now: currentNow)
            }
            if let grams = patch.grams {
                event.dataJSON = LocalEventJSON.encode(WeightPayload(grams: grams))
            }
        case .solids:
            if let size = patch.solidsSize { event.dataJSON = LocalEventJSON.encode(SolidsPayload(size: size)) }
            if let time = patch.startTime { Self.move(event, to: time) }
        case .vitamind:
            break
        }

        if let notes = patch.notes {
            event.notes = notes.isEmpty ? nil : notes
        }
        event.updatedAt = currentNow
        try saveLocalChanges()
        return mapEventResponse(event, now: now())
    }

    func deleteEvent(eventId: UUID) throws {
        let event = try requireEvent(id: eventId)
        let timestamp = now()
        event.deletedAt = timestamp
        event.updatedAt = timestamp
        try saveLocalChanges()
    }

    // MARK: - Leap Marks

    @discardableResult
    func setLeapMark(babyId: UUID, leapNumber: Int, mark: LeapMark) throws -> LeapMarkRecord {
        guard (Self.minLeapNumber...Self.maxLeapNumber).contains(leapNumber) else {
            throw LocalStoreError.validation(
                field: "leapNumber",
                message: "Leap number must be between \(Self.minLeapNumber) and \(Self.maxLeapNumber).")
        }
        _ = try requireBaby(id: babyId)
        let timestamp = now()
        let actorName = caregiverName()

        let existing = try context.fetch(FetchDescriptor<StoredLeapMark>())
            .first(where: { $0.babyId == babyId && $0.leapNumber == leapNumber })
        if let existing {
            existing.mark = mark.rawValue
            existing.markedAt = timestamp
            existing.markedByName = actorName
            existing.updatedAt = timestamp
            existing.deletedAt = nil
        } else {
            let stored = StoredLeapMark(
                babyId: babyId,
                leapNumber: leapNumber,
                mark: mark.rawValue,
                markedAt: timestamp,
                markedByName: actorName,
                updatedAt: timestamp
            )
            context.insert(stored)
        }
        try saveLocalChanges()
        return LeapMarkRecord(leapNumber: leapNumber, mark: mark, markedAt: timestamp, markedByName: actorName)
    }

    @discardableResult
    func clearLeapMark(babyId: UUID, leapNumber: Int) throws -> Bool {
        guard (Self.minLeapNumber...Self.maxLeapNumber).contains(leapNumber) else {
            throw LocalStoreError.validation(
                field: "leapNumber",
                message: "Leap number must be between \(Self.minLeapNumber) and \(Self.maxLeapNumber).")
        }
        _ = try requireBaby(id: babyId)
        guard
            let existing = try context.fetch(FetchDescriptor<StoredLeapMark>())
                .first(where: { $0.babyId == babyId && $0.leapNumber == leapNumber && $0.deletedAt == nil })
        else {
            return false
        }
        let timestamp = now()
        existing.deletedAt = timestamp
        existing.updatedAt = timestamp
        try saveLocalChanges()
        return true
    }

    // MARK: - Validation & Lookup Helpers

    private func requireEvent(id: UUID) throws -> StoredEvent {
        var descriptor = FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.id == id && $0.deletedAt == nil })
        descriptor.fetchLimit = 1
        guard let event = try context.fetch(descriptor).first else {
            throw LocalStoreError.notFound("Event '\(id.uuidString.lowercased())' was not found.")
        }
        _ = try requireBaby(id: event.babyId)
        return event
    }

    private func requireActiveBreastEvent(id: UUID) throws -> (StoredEvent, BreastFeedPayload) {
        let event = try requireEvent(id: id)
        guard event.type == LocalEventType.breast.rawValue else {
            throw LocalStoreError.conflict(.breastfeedInvalidState)
        }
        guard event.endTime == nil else {
            throw LocalStoreError.conflict(.breastfeedAlreadyFinished)
        }
        guard let payload = LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON) else {
            throw LocalStoreError.conflict(.breastfeedInvalidState)
        }
        return (event, payload)
    }

    private func validateBabyFields(name: String, birthDate: String, dueDate: String?) throws -> String {
        guard let trimmed = OnboardingRules.trimmedName(name) else {
            throw LocalStoreError.validation(field: "name", message: "Name is required.")
        }
        _ = try validDayRange(birthDate, field: "birthDate")
        let today = AppTimeZone.appDateString(at: now())
        if birthDate > today {
            throw LocalStoreError.validation(field: "birthDate", message: "Birth date cannot be in the future.")
        }
        if let dueDate {
            _ = try validDayRange(dueDate, field: "dueDate")
            guard let offset = LeapSchedule.daysBetween(birthDate, dueDate),
                abs(offset) <= OnboardingRules.maxDueDateOffsetDays
            else {
                throw LocalStoreError.validation(
                    field: "dueDate",
                    message: "Due date must be within \(OnboardingRules.maxDueDateOffsetDays) days of the birth date."
                )
            }
        }
        return trimmed
    }

    private func validateDiaperData(pee: Bool, poop: Bool, size: DiaperSize?) throws {
        if !pee && !poop {
            if size != nil {
                throw LocalStoreError.validation(field: "size", message: "size must be omitted for an empty diaper.")
            }
            return
        }
        if size == nil {
            throw LocalStoreError.validation(field: "size", message: "size is required for a non-empty diaper.")
        }
    }

    private func validateWeightGrams(_ grams: Int) throws {
        guard (Self.minWeightGrams...Self.maxWeightGrams).contains(grams) else {
            throw LocalStoreError.validation(
                field: "grams", message: "grams must be between \(Self.minWeightGrams) and \(Self.maxWeightGrams).")
        }
    }

    private func validateMeasuredOn(_ measuredOn: String, birthDate: String, now: Date) throws -> Date {
        _ = try validDayRange(measuredOn, field: "measuredOn")
        let today = AppTimeZone.appDateString(at: now)
        guard measuredOn >= birthDate && measuredOn <= today else {
            throw LocalStoreError.validation(
                field: "measuredOn", message: "measuredOn must be between the baby's birth date and today.")
        }
        guard let utcMidnight = ChartDate.date(measuredOn) else {
            throw LocalStoreError.validation(
                field: "measuredOn", message: "measuredOn must be a valid YYYY-MM-DD date.")
        }
        return utcMidnight
    }

    private func validateWithinBabysDays(field: String, at: Date, birthDate: String, now: Date) throws {
        let day = AppTimeZone.appDateString(at: at)
        let today = AppTimeZone.appDateString(at: now)
        if day < birthDate || day > today {
            throw LocalStoreError.validation(
                field: field, message: "\(field) must fall between the baby's birth date and today.")
        }
    }

    /// A bottle, diaper or solids feed's time, to the second: `validateWithinBabysDays` lets later today through.
    /// The field name `time` picks `FlowError`'s copy.
    private static func validateInstant(_ time: Date, birthDate: String, now: Date) throws {
        if time > now {
            throw LocalStoreError.validation(field: "time", message: "time must not be in the future.")
        }
        if AppTimeZone.appDateString(at: time) < birthDate {
            throw LocalStoreError.validation(field: "time", message: "time must not be before the birth date.")
        }
    }

    /// An instant's end equals its start.
    private static func move(_ event: StoredEvent, to time: Date) {
        event.startTime = time
        event.endTime = time
    }

    private static func validateSegments(_ segments: [BreastSegment], birthDate: String, now: Date) throws {
        if segments.isEmpty {
            throw LocalStoreError.validation(
                field: "segments", message: "segments must contain at least one segment. Delete the event instead.")
        }
        if segments.count > BreastfeedSegments.maxSegments {
            throw LocalStoreError.validation(
                field: "segments", message: "segments must contain at most \(BreastfeedSegments.maxSegments) segments.")
        }
        for (i, segment) in segments.enumerated() {
            guard let endedAt = segment.endedAt else {
                throw LocalStoreError.validation(field: "segments", message: "segments[\(i)].endedAt is required.")
            }
            if endedAt < segment.startedAt {
                throw LocalStoreError.validation(
                    field: "segments",
                    message: "segments[\(i)].endedAt must be greater than or equal to segments[\(i)].startedAt.")
            }
        }
        for i in segments.indices.dropFirst() {
            if let prevEnd = segments[i - 1].endedAt, segments[i].startedAt < prevEnd {
                throw LocalStoreError.validation(
                    field: "segments", message: "segments[\(i)] must start at or after segments[\(i - 1)] ends.")
            }
        }
        let today = AppTimeZone.appDateString(at: now)
        for segment in segments {
            for at in [segment.startedAt, segment.endedAt!] {
                let day = AppTimeZone.appDateString(at: at)
                if day > today {
                    throw LocalStoreError.validation(field: "time", message: "time must not be in the future.")
                }
                if day < birthDate {
                    throw LocalStoreError.validation(field: "time", message: "time must not be before the birth date.")
                }
            }
        }
    }

    private static func findIllegalField(for type: LocalEventType, patch: EventEditPatch) -> String? {
        if type != .sleep, patch.sleepKind != nil { return "sleepKind" }
        if type != .solids, patch.solidsSize != nil { return "size" }
        switch type {
        case .diaper:
            if patch.endTime != nil { return "endTime" }
            if patch.amountMl != nil { return "amountMl" }
            if patch.measuredOn != nil { return "measuredOn" }
            if patch.grams != nil { return "grams" }
            if patch.segments != nil { return "segments" }
            return nil
        case .bottle, .solids:
            if type == .solids, patch.amountMl != nil { return "amountMl" }
            if patch.endTime != nil { return "endTime" }
            if patch.pee != nil { return "pee" }
            if patch.poop != nil { return "poop" }
            if patch.diaperSize != nil { return "size" }
            if patch.measuredOn != nil { return "measuredOn" }
            if patch.grams != nil { return "grams" }
            if patch.segments != nil { return "segments" }
            return nil
        case .breast:
            if patch.startTime != nil { return "startTime" }
            if patch.endTime != nil { return "endTime" }
            if patch.pee != nil { return "pee" }
            if patch.poop != nil { return "poop" }
            if patch.diaperSize != nil { return "size" }
            if patch.amountMl != nil { return "amountMl" }
            if patch.measuredOn != nil { return "measuredOn" }
            if patch.grams != nil { return "grams" }
            return nil
        case .sleep:
            if patch.amountMl != nil { return "amountMl" }
            if patch.pee != nil { return "pee" }
            if patch.poop != nil { return "poop" }
            if patch.diaperSize != nil { return "size" }
            if patch.measuredOn != nil { return "measuredOn" }
            if patch.grams != nil { return "grams" }
            if patch.segments != nil { return "segments" }
            return nil
        case .weight:
            if patch.startTime != nil { return "startTime" }
            if patch.endTime != nil { return "endTime" }
            if patch.pee != nil { return "pee" }
            if patch.poop != nil { return "poop" }
            if patch.diaperSize != nil { return "size" }
            if patch.amountMl != nil { return "amountMl" }
            if patch.segments != nil { return "segments" }
            return nil
        case .vitamind:
            if patch.startTime != nil { return "startTime" }
            if patch.endTime != nil { return "endTime" }
            if patch.pee != nil { return "pee" }
            if patch.poop != nil { return "poop" }
            if patch.diaperSize != nil { return "size" }
            if patch.amountMl != nil { return "amountMl" }
            if patch.measuredOn != nil { return "measuredOn" }
            if patch.grams != nil { return "grams" }
            if patch.segments != nil { return "segments" }
            return nil
        }
    }
}
