import BabyTabsCore
import Foundation
import SwiftData

/// Local-first SwiftData persistence facade returning the app's existing `Sendable` value types.
final class LocalStore {
    let container: ModelContainer
    let context: ModelContext
    let caregiverName: () -> String?
    let now: () -> Date
    /// Each is called after every local write with the models it inserted or changed: sync pushes
    /// them, reminders reschedule.
    private var localChangeObservers: [([any PersistentModel]) -> Void] = []
    private let defaults: UserDefaults?
    private var memorySelectedHouseholdId: UUID?

    static let selectedHouseholdKey = "babytabs-selected-household"

    static let breastRecommendationCandidates = 5
    static let dayOverlapLookbackSeconds: TimeInterval = 24 * 60 * 60

    init(
        container: ModelContainer,
        caregiverName: @escaping () -> String? = { nil },
        now: @escaping () -> Date = { .now },
        defaults: UserDefaults? = nil
    ) {
        self.container = container
        self.defaults = defaults
        self.context = ModelContext(container)
        self.context.autosaveEnabled = false
        self.caregiverName = caregiverName
        self.now = now
    }

    convenience init(
        container: ModelContainer,
        profile: LocalProfileStore,
        now: @escaping () -> Date = { .now }
    ) {
        self.init(container: container, caregiverName: { profile.name }, now: now, defaults: profile.defaults)
    }

    /// The household Today shows when this device has more than one (its own and a shared one).
    var selectedHouseholdId: UUID? {
        get {
            guard let defaults else { return memorySelectedHouseholdId }
            return defaults.string(forKey: Self.selectedHouseholdKey).flatMap(UUID.init(uuidString:))
        }
        set {
            guard let defaults else {
                memorySelectedHouseholdId = newValue
                return
            }
            defaults.set(newValue?.uuidString, forKey: Self.selectedHouseholdKey)
        }
    }

    func observeLocalChanges(_ observer: @escaping ([any PersistentModel]) -> Void) {
        localChangeObservers.append(observer)
    }

    /// Saves and reports what changed to the local change observers. Remote changes save the context directly
    /// so they aren't echoed back to CloudKit.
    func saveLocalChanges() throws {
        let changed: [any PersistentModel] = context.insertedModelsArray + context.changedModelsArray
        try context.save()
        if !changed.isEmpty { for observer in localChangeObservers { observer(changed) } }
    }

    // MARK: - Household & Babies

    func household() throws -> Household? {
        guard let stored = try activeHousehold() else { return nil }
        return try mapHousehold(stored)
    }

    func baby(id: UUID) throws -> Baby {
        let stored = try requireBaby(id: id)
        return mapBaby(stored)
    }

    // MARK: - Today & Breast Recommendation

    func breastRecommendation(babyId: UUID) throws -> BreastSide? {
        _ = try requireBaby(id: babyId)
        return BreastRecommendation.recommend(segments: try lastCompletedBreastData(babyId: babyId)?.segments)
    }

    func today(babyId: UUID, date: String? = nil) throws -> TodayResponse {
        _ = try requireBaby(id: babyId)
        let appDate = date ?? AppTimeZone.appDateString(at: now())
        let (dayStart, dayEnd) = try validDayRange(appDate, field: "date")

        let latestSleep = try latestEvent(babyId: babyId, types: [.sleep])
        let latestFeed = try latestEvent(babyId: babyId, types: [.bottle, .breast])
        let latestDiaper = try latestEvent(babyId: babyId, types: [.diaper])

        let diapersOnDate = try activeEvents(babyId: babyId, types: [.diaper], from: dayStart, to: dayEnd)
        let vitaminDOnDate = try activeEvents(babyId: babyId, types: [.vitamind], from: dayStart, to: dayEnd)
            .max(by: { $0.startTime < $1.startTime })

        return TodayResponse(
            lastSleep: latestSleep.map(mapSleepSummary),
            lastFeed: latestFeed.flatMap(mapFeedSummary),
            lastDiaper: latestDiaper.map(mapDiaperSummary),
            diaperCounts: computeDiaperCounts(diapersOnDate),
            vitaminD: vitaminDOnDate.map {
                VitaminDSummary(eventId: $0.id.uuidString.lowercased(), at: $0.startTime, loggedByName: $0.loggedByName)
            }
        )
    }

    /// Whether yesterday's Stockholm calendar date (relative to `date` or `now`) had a non-deleted Vitamin D dose.
    func hadVitaminDYesterday(babyId: UUID, date: String? = nil) throws -> Bool {
        _ = try requireBaby(id: babyId)
        let appDate = date ?? AppTimeZone.appDateString(at: now())
        _ = try validDayRange(appDate, field: "date")
        let yesterday: String
        do {
            yesterday = try AppTimeZone.previousDateString(appDate)
        } catch {
            throw LocalStoreError.validation(field: "date", message: "date must be a valid YYYY-MM-DD date.")
        }
        let (dayStart, dayEnd) = try validDayRange(yesterday, field: "date")
        return try !activeEvents(babyId: babyId, types: [.vitamind], from: dayStart, to: dayEnd).isEmpty
    }

    // MARK: - Per-day Timeline

    func events(babyId: UUID, date: String) throws -> [EventResponse] {
        _ = try requireBaby(id: babyId)
        let (dayStart, dayEnd) = try validDayRange(date, field: "date")
        let lookbackStart = dayStart.addingTimeInterval(-Self.dayOverlapLookbackSeconds)
        let currentNow = now()

        let matching = try activeEvents(
            babyId: babyId, types: LocalEventType.timelineKinds.compactMap(LocalEventType.init(rawValue:)),
            from: lookbackStart, to: dayEnd
        )
        .filter { ev in
            if ev.startTime >= dayStart { return true }
            return (ev.type == LocalEventType.sleep.rawValue || ev.type == LocalEventType.breast.rawValue)
                && (ev.endTime == nil || ev.endTime! > dayStart)
        }
        .sorted { $0.startTime > $1.startTime }

        return try matching.map { ev in
            var response = mapEventResponse(ev, now: currentNow)
            response.dayMinutes = try computeDayMinutes(response, date: date, now: currentNow)
            return response
        }
    }

    // MARK: - 7 / 30 / 90-day Histories

    func sleepHistory(babyId: UUID, endDate: String, days: HistoryDays) throws -> [DailyDuration] {
        _ = try requireBaby(id: babyId)
        let (startDate, rangeStart, rangeEnd) = try historyBounds(endDate: endDate, days: days)
        let lookbackStart = rangeStart.addingTimeInterval(-Self.dayOverlapLookbackSeconds)

        let sleeps = try activeEvents(babyId: babyId, types: [.sleep], from: lookbackStart, to: rangeEnd)
            .filter { $0.endTime != nil }

        var rawMinutesByDate: [String: Double] = [:]
        for sleep in sleeps {
            guard let endTime = sleep.endTime else { continue }
            for (day, duration) in AppTimeZone.splitByDay(start: sleep.startTime, end: endTime) {
                rawMinutesByDate[day, default: 0] += duration / 60
            }
        }

        return try denseHistory(startDate: startDate, days: days.rawValue, rawMinutesByDate: rawMinutesByDate)
    }

    /// Sleeps starting from a day before `startDate` (the one-day lookback) through `endDate`, oldest
    /// first, for the Sleep tab (SWF-70). Running ones are included: the charts skip them, but they
    /// keep an unfinished night out of the KPIs.
    func sleepIntervals(babyId: UUID, startDate: String, endDate: String) throws -> [SleepInterval] {
        _ = try requireBaby(id: babyId)
        let (rangeStart, _) = try validDayRange(startDate, field: "startDate")
        let (_, rangeEnd) = try validDayRange(endDate, field: "endDate")
        let lookbackStart = rangeStart.addingTimeInterval(-Self.dayOverlapLookbackSeconds)
        return try activeEvents(babyId: babyId, types: [.sleep], from: lookbackStart, to: rangeEnd)
            .map { SleepInterval(start: $0.startTime, end: $0.endTime, kind: SleepPayload.kind(fromJSON: $0.dataJSON)) }
            .sorted { $0.start < $1.start }
    }

    /// Sleeps the nap prediction learns from: live sleeps overlapping the last `days` Stockholm days
    /// (plus a day of lookback), and the running sleep however long ago it started.
    func sleepIntervalsForPrediction(babyId: UUID, asOf: Date, days: Int = 60) throws -> [SleepInterval] {
        _ = try requireBaby(id: babyId)
        let today = AppTimeZone.appDateString(at: asOf)
        let (windowStart, _) = try validDayRange(try AppTimeZone.addDays(-(days - 1), to: today), field: "asOf")
        let lookbackStart = windowStart.addingTimeInterval(-Self.dayOverlapLookbackSeconds)
        let sleep = LocalEventType.sleep.rawValue
        let unended = Date.distantFuture
        let candidates = try context.fetch(
            FetchDescriptor<StoredEvent>(
                predicate: #Predicate {
                    $0.babyId == babyId && $0.deletedAt == nil && $0.type == sleep
                        && ($0.endTime ?? unended) > lookbackStart
                }))
        return
            candidates
            .filter { event in
                guard let end = event.endTime else { return true }
                return end > lookbackStart && event.startTime <= asOf
            }
            .sorted { $0.startTime < $1.startTime }
            .map { SleepInterval(start: $0.startTime, end: $0.endTime, kind: SleepPayload.kind(fromJSON: $0.dataJSON)) }
    }

    func breastfeedingHistory(babyId: UUID, endDate: String, days: HistoryDays) throws -> [DailyDuration] {
        _ = try requireBaby(id: babyId)
        let (startDate, rangeStart, rangeEnd) = try historyBounds(endDate: endDate, days: days)
        let lookbackStart = rangeStart.addingTimeInterval(-Self.dayOverlapLookbackSeconds)

        let feeds = try activeEvents(babyId: babyId, types: [.breast], from: lookbackStart, to: rangeEnd)
            .filter { $0.endTime != nil }

        var rawMinutesByDate: [String: Double] = [:]
        for feed in feeds {
            guard let payload = LocalEventJSON.decode(BreastFeedPayload.self, from: feed.dataJSON) else { continue }
            for segment in payload.segments {
                guard let endedAt = segment.endedAt else { continue }
                for (day, duration) in AppTimeZone.splitByDay(start: segment.startedAt, end: endedAt) {
                    rawMinutesByDate[day, default: 0] += duration / 60
                }
            }
        }

        return try denseHistory(startDate: startDate, days: days.rawValue, rawMinutesByDate: rawMinutesByDate)
    }

    // MARK: - Weights & Leap Marks

    func weights(babyId: UUID) throws -> [Weight] {
        _ = try requireBaby(id: babyId)
        return try activeEvents(babyId: babyId, types: [.weight])
            .sorted { lhs, rhs in
                if lhs.startTime != rhs.startTime { return lhs.startTime < rhs.startTime }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map(mapWeight)
    }

    func leapMarks(babyId: UUID) throws -> [LeapMarkRecord] {
        _ = try requireBaby(id: babyId)
        let all = try context.fetch(FetchDescriptor<StoredLeapMark>())
        return
            all
            .filter { $0.babyId == babyId && $0.deletedAt == nil }
            .sorted { $0.leapNumber < $1.leapNumber }
            .compactMap(mapLeapMark)
    }

    // MARK: - Shared Internal Helpers

    /// The selected household, else this device's own, else a shared one.
    func activeHousehold() throws -> StoredHousehold? {
        let live = try context.fetch(FetchDescriptor<StoredHousehold>())
            .filter { $0.deletedAt == nil }
            .sorted { $0.createdAt < $1.createdAt }
        if let selected = selectedHouseholdId, let household = live.first(where: { $0.id == selected }) {
            return household
        }
        return live.first { $0.zoneScope == "private" } ?? live.first
    }

    func requireBaby(id: UUID) throws -> StoredBaby {
        var descriptor = FetchDescriptor<StoredBaby>(predicate: #Predicate { $0.id == id && $0.deletedAt == nil })
        descriptor.fetchLimit = 1
        guard let baby = try context.fetch(descriptor).first else {
            throw LocalStoreError.notFound("Baby '\(id.uuidString.lowercased())' was not found.")
        }
        return baby
    }

    // Event reads filter in SwiftData, never in Swift: a fetch without a predicate materialises
    // every event row, and with an imported history (thousands of rows) on the main actor that
    // froze the UI, quadratically so in sync.

    func activeEvents(babyId: UUID) throws -> [StoredEvent] {
        try context.fetch(
            FetchDescriptor<StoredEvent>(predicate: #Predicate { $0.babyId == babyId && $0.deletedAt == nil }))
    }

    /// Live events of `types` starting in `[from, to)`.
    func activeEvents(babyId: UUID, types: [LocalEventType], from: Date = .distantPast, to: Date = .distantFuture)
        throws -> [StoredEvent]
    {
        let types = types.map(\.rawValue)
        return try context.fetch(
            FetchDescriptor<StoredEvent>(
                predicate: #Predicate {
                    $0.babyId == babyId && $0.deletedAt == nil && types.contains($0.type) && $0.startTime >= from
                        && $0.startTime < to
                }))
    }

    /// The live event of `types` with the latest start, running or not.
    func latestEvent(babyId: UUID, types: [LocalEventType]) throws -> StoredEvent? {
        let types = types.map(\.rawValue)
        var descriptor = FetchDescriptor<StoredEvent>(
            predicate: #Predicate { $0.babyId == babyId && $0.deletedAt == nil && types.contains($0.type) },
            sortBy: [SortDescriptor(\.startTime, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func lastCompletedBreastData(babyId: UUID) throws -> BreastFeedPayload? {
        let breast = LocalEventType.breast.rawValue
        var descriptor = FetchDescriptor<StoredEvent>(
            predicate: #Predicate {
                $0.babyId == babyId && $0.deletedAt == nil && $0.type == breast && $0.endTime != nil
            },
            sortBy: [SortDescriptor(\.startTime, order: .reverse)]
        )
        descriptor.fetchLimit = Self.breastRecommendationCandidates
        let candidates = try context.fetch(descriptor)

        for candidate in candidates {
            if let payload = LocalEventJSON.decode(BreastFeedPayload.self, from: candidate.dataJSON),
                !payload.segments.isEmpty
            {
                return payload
            }
        }
        return nil
    }

    func validDayRange(_ date: String, field: String) throws -> (start: Date, end: Date) {
        do {
            return try AppTimeZone.dayRange(date)
        } catch {
            throw LocalStoreError.validation(field: field, message: "\(field) must be a valid YYYY-MM-DD date.")
        }
    }

    private func historyBounds(endDate: String, days: HistoryDays) throws -> (
        startDate: String, rangeStart: Date, rangeEnd: Date
    ) {
        let (_, rangeEnd) = try validDayRange(endDate, field: "endDate")
        let startDate: String
        do {
            startDate = try AppTimeZone.addDays(-(days.rawValue - 1), to: endDate)
        } catch {
            throw LocalStoreError.validation(field: "endDate", message: "endDate must be a valid YYYY-MM-DD date.")
        }
        let (rangeStart, _) = try validDayRange(startDate, field: "endDate")
        return (startDate, rangeStart, rangeEnd)
    }

    private func denseHistory(startDate: String, days: Int, rawMinutesByDate: [String: Double]) throws
        -> [DailyDuration]
    {
        var result: [DailyDuration] = []
        result.reserveCapacity(days)
        var current = startDate
        for _ in 0..<days {
            let raw = rawMinutesByDate[current] ?? 0
            result.append(DailyDuration(date: current, totalMinutes: Int(raw.rounded())))
            current = try AppTimeZone.nextDateString(current)
        }
        return result
    }

    // MARK: - Mappers

    func mapHousehold(_ stored: StoredHousehold) throws -> Household {
        let babies = try context.fetch(FetchDescriptor<StoredBaby>())
            .filter { $0.householdId == stored.id && $0.deletedAt == nil }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map(mapBaby)

        return Household(
            id: stored.id,
            inviteCode: "",
            babies: babies,
            members: [],
            preferences: stored.preferences
        )
    }

    func mapBaby(_ stored: StoredBaby) -> Baby {
        Baby(
            id: stored.id,
            name: stored.name,
            birthDate: stored.birthDate,
            avatarColor: AvatarColor(rawValue: stored.avatarColor) ?? .sage,
            dueDate: stored.dueDate,
            nightWindow: stored.nightWindow
        )
    }

    func mapSleepSummary(_ event: StoredEvent) -> SleepSummary {
        let isActive = event.endTime == nil
        let durationMinutes = event.endTime.map { Self.roundMinutes($0.timeIntervalSince(event.startTime)) }
        return SleepSummary(
            eventId: event.id.uuidString.lowercased(),
            isActive: isActive,
            startedAt: event.startTime,
            endedAt: event.endTime,
            durationMinutes: durationMinutes
        )
    }

    func mapFeedSummary(_ event: StoredEvent) -> FeedSummary? {
        if event.type == LocalEventType.bottle.rawValue {
            guard let payload = LocalEventJSON.decode(BottleFeedPayload.self, from: event.dataJSON) else { return nil }
            return .bottle(at: event.endTime ?? event.startTime, amountMl: payload.amountMl)
        }
        guard let payload = LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON) else { return nil }
        return .breastfeed(mapBreastfeedSummary(event, payload: payload))
    }

    func mapBreastfeedSummary(_ event: StoredEvent, payload: BreastFeedPayload) -> FeedSummary.BreastfeedSummary {
        let isActive = event.endTime == nil
        let openSegment = isActive ? payload.segments.last(where: { $0.endedAt == nil }) : nil
        let isPaused = isActive && openSegment == nil && !payload.segments.isEmpty
        let currentSideSegment = openSegment ?? (isActive ? payload.segments.last : nil)

        return FeedSummary.BreastfeedSummary(
            eventId: event.id.uuidString.lowercased(),
            at: event.endTime ?? event.startTime,
            isActive: isActive,
            leftMinutes: Self.closedSegmentMinutes(payload.segments, side: .left),
            rightMinutes: Self.closedSegmentMinutes(payload.segments, side: .right),
            currentSide: currentSideSegment?.side,
            currentSideStartedAt: openSegment?.startedAt,
            isPaused: isPaused
        )
    }

    func mapBreastSession(_ event: StoredEvent, payload: BreastFeedPayload) -> BreastSession {
        let summary = mapBreastfeedSummary(event, payload: payload)
        return BreastSession(
            eventId: event.id.uuidString.lowercased(),
            isActive: summary.isActive,
            leftMinutes: summary.leftMinutes,
            rightMinutes: summary.rightMinutes,
            currentSide: summary.currentSide,
            currentSideStartedAt: summary.currentSideStartedAt,
            isPaused: summary.isPaused
        )
    }

    func mapDiaperSummary(_ event: StoredEvent) -> DiaperSummary {
        let payload =
            LocalEventJSON.decode(DiaperPayload.self, from: event.dataJSON) ?? DiaperPayload(pee: false, poop: false)
        return DiaperSummary(diaperType: payload.diaperType, size: payload.resolvedSize, at: event.startTime)
    }

    private func computeDiaperCounts(_ events: [StoredEvent]) -> DiaperCounts {
        var total = 0
        var pee = 0
        var poop = 0
        var empty = 0
        for event in events {
            total += 1
            let payload =
                LocalEventJSON.decode(DiaperPayload.self, from: event.dataJSON)
                ?? DiaperPayload(pee: false, poop: false)
            if payload.pee { pee += 1 }
            if payload.poop { poop += 1 }
            if !payload.pee && !payload.poop { empty += 1 }
        }
        return DiaperCounts(total: total, pee: pee, poop: poop, empty: empty)
    }

    func mapEventResponse(_ event: StoredEvent, now: Date) -> EventResponse {
        let detail: EventResponse.Detail
        var segments: [BreastSegment]? = nil

        switch LocalEventType(rawValue: event.type) {
        case .sleep:
            let isActive = event.endTime == nil
            let duration = Self.roundMinutes((event.endTime ?? now).timeIntervalSince(event.startTime))
            detail = .sleep(durationMinutes: duration, isActive: isActive)
        case .bottle:
            let payload = LocalEventJSON.decode(BottleFeedPayload.self, from: event.dataJSON)
            detail = .bottle(amountMl: payload?.amountMl ?? 0)
        case .breast:
            let payload =
                LocalEventJSON.decode(BreastFeedPayload.self, from: event.dataJSON) ?? BreastFeedPayload(segments: [])
            let left = Self.segmentMinutesIncludingOpen(payload.segments, side: .left, now: now)
            let right = Self.segmentMinutesIncludingOpen(payload.segments, side: .right, now: now)
            detail = .breastfeed(
                durationMinutes: left + right, leftMinutes: left, rightMinutes: right, isActive: event.endTime == nil)
            segments = payload.segments
        case .diaper:
            let payload =
                LocalEventJSON.decode(DiaperPayload.self, from: event.dataJSON)
                ?? DiaperPayload(pee: false, poop: false)
            detail = .diaper(payload.diaperType, size: payload.resolvedSize)
        case .vitamind:
            let payload = LocalEventJSON.decode(VitaminDPayload.self, from: event.dataJSON)
            detail = .vitaminD(drops: payload?.drops ?? 0)
        case .weight, .none:
            detail = .bottle(amountMl: 0)
        }

        return EventResponse(
            id: event.id.uuidString.lowercased(),
            startTime: event.startTime,
            endTime: event.endTime,
            detail: detail,
            loggedByName: event.loggedByName,
            dayMinutes: nil,
            notes: event.notes,
            segments: segments,
            sleepKind: event.type == LocalEventType.sleep.rawValue ? SleepPayload.kind(fromJSON: event.dataJSON) : nil
        )
    }

    func mapWeight(_ event: StoredEvent) -> Weight {
        let payload = LocalEventJSON.decode(WeightPayload.self, from: event.dataJSON)
        let components = ChartDate.utc.dateComponents([.year, .month, .day], from: event.startTime)
        let measuredOn = String(
            format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
        return Weight(
            id: event.id.uuidString.lowercased(),
            measuredOn: measuredOn,
            grams: payload?.grams ?? 0,
            notes: event.notes,
            loggedByName: event.loggedByName
        )
    }

    func mapLeapMark(_ stored: StoredLeapMark) -> LeapMarkRecord? {
        guard let mark = LeapMark(rawValue: stored.mark) else { return nil }
        return LeapMarkRecord(
            leapNumber: stored.leapNumber,
            mark: mark,
            markedAt: stored.markedAt,
            markedByName: stored.markedByName
        )
    }

    private func computeDayMinutes(_ record: EventResponse, date: String, now: Date) throws -> Int? {
        switch record.detail {
        case .sleep:
            let overlap = try AppTimeZone.overlapWithDay(date, start: record.startTime, end: record.endTime ?? now)
            return Self.roundMinutes(overlap)
        case .breastfeed:
            let segments = record.segments ?? []
            return try sideDayMinutes(segments, side: .left, date: date, now: now)
                + sideDayMinutes(segments, side: .right, date: date, now: now)
        case .bottle, .diaper, .vitaminD:
            return nil
        }
    }

    private func sideDayMinutes(_ segments: [BreastSegment], side: BreastSide, date: String, now: Date) throws -> Int {
        var totalSeconds: TimeInterval = 0
        for segment in segments where segment.side == side {
            totalSeconds += try AppTimeZone.overlapWithDay(date, start: segment.startedAt, end: segment.endedAt ?? now)
        }
        return Self.roundMinutes(totalSeconds)
    }

    static func closedSegmentMinutes(_ segments: [BreastSegment], side: BreastSide) -> Int {
        let seconds =
            segments
            .filter { $0.side == side }
            .compactMap { seg in seg.endedAt.map { $0.timeIntervalSince(seg.startedAt) } }
            .reduce(0, +)
        return roundMinutes(seconds)
    }

    static func segmentMinutesIncludingOpen(_ segments: [BreastSegment], side: BreastSide, now: Date) -> Int {
        let seconds =
            segments
            .filter { $0.side == side }
            .reduce(0.0) { $0 + ($1.endedAt ?? now).timeIntervalSince($1.startedAt) }
        return roundMinutes(seconds)
    }

    static func roundMinutes(_ seconds: TimeInterval) -> Int {
        Int((seconds / 60).rounded())
    }
}
