import Foundation

// A port of `frontend/src/lib/today-view-model.ts`: the pure transform from the Today read
// endpoints to what the Today screen renders. One difference by design: the app shows one selected
// day, so the view-model holds one day's list where the PWA holds today's and yesterday's.

public enum EventKind: Sendable {
    case sleep, bottle, breastfeed, diaper, vitaminD
}

/// A timeline row's substance, without the server's running/segment fields.
public enum EventDetail: Equatable, Sendable {
    case sleep(durationMinutes: Int)
    case bottle(amountMl: Int)
    case breastfeed(durationMinutes: Int, leftMinutes: Int, rightMinutes: Int)
    case diaper(DiaperType, size: DiaperSize?)
    case vitaminD(drops: Int)

    public var kind: EventKind {
        switch self {
        case .sleep: .sleep
        case .bottle: .bottle
        case .breastfeed: .breastfeed
        case .diaper: .diaper
        case .vitaminD: .vitaminD
        }
    }
}

public struct TimelineEvent: Equatable, Sendable, Identifiable {
    public var id: String
    public var at: Date
    /// `nil` while a sleep or breastfeed runs. The instant kinds carry their start here too; the
    /// time column picks its shape by kind, never by this.
    public var endedAt: Date?
    public var detail: EventDetail
    public var loggedByInitial: String
    /// Minutes inside the list's day (see `EventResponse.dayMinutes`).
    public var dayMinutes: Int?
    /// A sleep's explicit night/nap call (see `EventResponse.sleepKind`).
    public var sleepKind: SleepKind?

    public init(
        id: String, at: Date, endedAt: Date? = nil, detail: EventDetail, loggedByInitial: String,
        dayMinutes: Int? = nil,
        sleepKind: SleepKind? = nil
    ) {
        self.id = id
        self.at = at
        self.endedAt = endedAt
        self.detail = detail
        self.loggedByInitial = loggedByInitial
        self.dayMinutes = dayMinutes
        self.sleepKind = sleepKind
    }
}

public struct ActiveBreastfeed: Equatable, Sendable {
    /// The session's event, which the running-breastfeed screen acts on.
    public var eventId: String?
    public var currentSide: BreastSide
    /// `nil` while paused.
    public var currentSideStartedAt: Date?
    public var isPaused: Bool
    /// Closed segments only, as the server banks them.
    public var leftMinutes = 0
    public var rightMinutes = 0

    public init(
        eventId: String? = nil, currentSide: BreastSide, currentSideStartedAt: Date? = nil, isPaused: Bool,
        leftMinutes: Int = 0, rightMinutes: Int = 0
    ) {
        self.eventId = eventId
        self.currentSide = currentSide
        self.currentSideStartedAt = currentSideStartedAt
        self.isPaused = isPaused
        self.leftMinutes = leftMinutes
        self.rightMinutes = rightMinutes
    }
}

public struct LastSleep: Equatable, Sendable {
    public var durationMinutes: Int
    public var endedAt: Date

    public init(durationMinutes: Int, endedAt: Date) {
        self.durationMinutes = durationMinutes
        self.endedAt = endedAt
    }
}

public struct LastFeed: Equatable, Sendable {
    /// `.bottle` or `.breastfeed`.
    public var detail: EventDetail
    public var at: Date

    public init(detail: EventDetail, at: Date) {
        self.detail = detail
        self.at = at
    }
}

public struct TodayViewModel: Equatable, Sendable {
    /// The last completed sleep's end (its start when it has none); `nil` while a sleep runs or
    /// with no sleep history.
    public var awakeSince: Date?
    /// The running sleep's server start, the PWA's `activeSleepStartedAt`.
    public var runningSleepStartedAt: Date?
    /// The running sleep's event, which Stop ends.
    public var runningSleepId: String?
    public var activeBreastfeed: ActiveBreastfeed?
    public var lastSleep: LastSleep?
    public var lastFeed: LastFeed?
    public var lastDiaper: DiaperSummary?
    public var diaperCounts: DiaperCounts
    public var vitaminD: VitaminDSummary?
    /// The day's timeline, in the server's (newest first) order.
    public var events: [TimelineEvent]
    /// When the lists were requested: a running sleep's served `dayMinutes` is as of then.
    public var fetchedAt: Date
    /// The Stockholm `YYYY-MM-DD` both reads were made for.
    public var date: String

    public init(
        awakeSince: Date? = nil, runningSleepStartedAt: Date? = nil, runningSleepId: String? = nil,
        activeBreastfeed: ActiveBreastfeed? = nil, lastSleep: LastSleep? = nil, lastFeed: LastFeed? = nil,
        lastDiaper: DiaperSummary? = nil, diaperCounts: DiaperCounts, vitaminD: VitaminDSummary? = nil,
        events: [TimelineEvent], fetchedAt: Date, date: String
    ) {
        self.awakeSince = awakeSince
        self.runningSleepStartedAt = runningSleepStartedAt
        self.runningSleepId = runningSleepId
        self.activeBreastfeed = activeBreastfeed
        self.lastSleep = lastSleep
        self.lastFeed = lastFeed
        self.lastDiaper = lastDiaper
        self.diaperCounts = diaperCounts
        self.vitaminD = vitaminD
        self.events = events
        self.fetchedAt = fetchedAt
        self.date = date
    }
}

public struct DailyTotals: Equatable, Sendable {
    public var sleepMinutes = 0
    public var sleepCount = 0
    public var breastfeedMinutes = 0
    public var bottleMl = 0
    /// Bottles and breastfeeds together.
    public var feedCount = 0
    /// `sleepMinutes` split by `NightSleepRule`; `napCount` counts only the naps.
    public var nightMinutes = 0
    public var napMinutes = 0
    public var napCount = 0

    public init(
        sleepMinutes: Int = 0, sleepCount: Int = 0, breastfeedMinutes: Int = 0, bottleMl: Int = 0, feedCount: Int = 0,
        nightMinutes: Int = 0, napMinutes: Int = 0, napCount: Int = 0
    ) {
        self.sleepMinutes = sleepMinutes
        self.sleepCount = sleepCount
        self.breastfeedMinutes = breastfeedMinutes
        self.bottleMl = bottleMl
        self.feedCount = feedCount
        self.nightMinutes = nightMinutes
        self.napMinutes = napMinutes
        self.napCount = napCount
    }
}

/// Which of the Today screen's day blocks appear.
public struct TodayScreenLayout: Equatable, Sendable {
    /// "Nothing logged yet today": today only.
    public var showEmptyCard: Bool
    public var showTimeline: Bool
    /// A one-line "nothing logged" in the timeline's place when the card doesn't speak for the day.
    public var showEmptyDayLine: Bool

    public init(showEmptyCard: Bool, showTimeline: Bool, showEmptyDayLine: Bool) {
        self.showEmptyCard = showEmptyCard
        self.showTimeline = showTimeline
        self.showEmptyDayLine = showEmptyDayLine
    }
}

/// The four kinds a household can track, in the tile grid's order.
public enum TrackedKind: CaseIterable, Sendable {
    case sleep, feed, diaper, vitaminD
}

/// The quick-action bar's buttons, in its order.
public enum QuickActionKind: CaseIterable, Sendable {
    case sleep, breastfeed, bottle, diaper, vitaminD
}

public struct RunningSessions: Sendable {
    public var sleep: Bool
    public var feed: Bool

    public init(sleep: Bool, feed: Bool) {
        self.sleep = sleep
        self.feed = feed
    }
}

/// What a quick action's VoiceOver value says (SWF-55): its session runs, or vitamin D was given today.
public enum QuickActionMark: Sendable {
    case none, running, givenToday
}

/// Where tapping Today's Sleep card goes (SWF-78).
public enum SleepCardAction: Sendable {
    case openSleepPlan, openRunningSleep, none
}

public enum SummaryRowKind: Sendable {
    case sleep, feed, diapers
}

public struct SleepGroup: Equatable, Sendable {
    /// The newest member's id.
    public var id: String
    /// Newest first, as they arrived.
    public var events: [TimelineEvent]
    /// The earliest member's start.
    public var at: Date
    /// The latest member's end; `nil` while it runs.
    public var endedAt: Date?
    /// The members' own minutes, never the gaps.
    public var totalMinutes: Int

    public init(id: String, events: [TimelineEvent], at: Date, endedAt: Date? = nil, totalMinutes: Int) {
        self.id = id
        self.events = events
        self.at = at
        self.endedAt = endedAt
        self.totalMinutes = totalMinutes
    }
}

public enum TimelineItem: Equatable, Sendable {
    case event(TimelineEvent)
    case sleepGroup(SleepGroup)
}

public enum TodayRules {
    /// Sleeps whose gap (previous end → next start) is shorter than this render as one row.
    public static let sleepGroupGapMinutes = 15

    /// Maps one day's `/today` + `/events?date=` responses. It decides nothing about which day a
    /// row belongs to and doesn't re-sort: the backend already listed each row under `date`.
    public static func buildTodayViewModel(today: TodayResponse, events: [EventResponse], fetchedAt: Date, date: String)
        -> TodayViewModel
    {
        let lastSleep = today.lastSleep.flatMap { sleep in
            sleep.isActive
                ? nil
                : LastSleep(durationMinutes: sleep.durationMinutes ?? 0, endedAt: sleep.endedAt ?? sleep.startedAt)
        }
        return TodayViewModel(
            awakeSince: lastSleep?.endedAt,
            runningSleepStartedAt: today.lastSleep?.isActive == true ? today.lastSleep?.startedAt : nil,
            runningSleepId: today.lastSleep?.isActive == true ? today.lastSleep?.eventId : nil,
            activeBreastfeed: activeBreastfeed(today.lastFeed),
            lastSleep: lastSleep,
            lastFeed: today.lastFeed.flatMap(lastFeed),
            lastDiaper: today.lastDiaper,
            diaperCounts: today.diaperCounts,
            vitaminD: today.vitaminD,
            events: events.map(timelineEvent),
            fetchedAt: fetchedAt,
            date: date
        )
    }

    /// Totals one day's rows for the summary card. Minutes come from each row's served
    /// `dayMinutes` (its share of this day), `durationMinutes` only as a fallback. A running sleep
    /// adds the time since the fetch, so the total ticks; a running breastfeed keeps its served
    /// minutes, which already exclude paused time. `predicted` is the running sleep's prediction
    /// state, nil when predictions are off. `nightWindow` is the baby's.
    public static func buildDailyTotals(
        _ events: [TimelineEvent], now: Date, fetchedAt: Date, predicted: SleepPredictionState? = nil,
        nightWindow: NightWindow = .default
    ) -> DailyTotals {
        var totals = DailyTotals()
        for event in events {
            switch event.detail {
            case .sleep(let durationMinutes):
                let minutes =
                    (event.dayMinutes ?? durationMinutes)
                    + (event.endedAt == nil ? elapsedMinutes(since: fetchedAt, now: now) : 0)
                totals.sleepMinutes += minutes
                totals.sleepCount += 1
                // A running sleep counts where the Night switch and the Live Activity put it.
                let isNight =
                    if let endedAt = event.endedAt {
                        NightSleepRule.isNight(
                            start: event.at, end: endedAt, kind: event.sleepKind, window: nightWindow)
                    } else {
                        NightSleepRule.effectiveKind(
                            start: event.at, end: max(event.at, now), kind: event.sleepKind, predicted: predicted,
                            window: nightWindow) == .night
                    }
                if isNight {
                    totals.nightMinutes += minutes
                } else {
                    totals.napMinutes += minutes
                    totals.napCount += 1
                }
            case .breastfeed(let durationMinutes, _, _):
                totals.breastfeedMinutes += event.dayMinutes ?? durationMinutes
                totals.feedCount += 1
            case .bottle(let amountMl):
                totals.bottleMl += amountMl
                totals.feedCount += 1
            case .diaper, .vitaminD:
                break
            }
        }
        return totals
    }

    /// The empty card speaks about today only, and not while awake (the Sleep tile says so) or
    /// while a breastfeed runs (its hero does).
    public static func toTodayScreenLayout(_ model: TodayViewModel, isToday: Bool) -> TodayScreenLayout {
        let hasEvents = !model.events.isEmpty
        let emptyCard = isToday && !hasEvents && model.awakeSince == nil && model.activeBreastfeed == nil
        return TodayScreenLayout(
            showEmptyCard: emptyCard, showTimeline: hasEvents, showEmptyDayLine: !hasEvents && !emptyCard)
    }

    /// The tiles to render, in order. A running session keeps its tile whatever the toggle says.
    public static func enabledTileKinds(_ preferences: HouseholdPreferences?, running: RunningSessions) -> [TrackedKind]
    {
        TrackedKind.allCases.filter { kind in
            tracks(preferences, kind) || (kind == .sleep && running.sleep) || (kind == .feed && running.feed)
        }
    }

    /// The bar's buttons: the tiles' rule (a running session keeps its kind), feed split into
    /// breastfeed and bottle. Bottle has no session, so it needs feed tracked.
    public static func quickActionKinds(_ preferences: HouseholdPreferences?, running: RunningSessions)
        -> [QuickActionKind]
    {
        enabledTileKinds(preferences, running: running).flatMap { kind -> [QuickActionKind] in
            switch kind {
            case .sleep: [.sleep]
            case .feed: tracks(preferences, .feed) ? [.breastfeed, .bottle] : [.breastfeed]
            case .diaper: [.diaper]
            case .vitaminD: [.vitaminD]
            }
        }
    }

    public static func quickActionMark(_ kind: QuickActionKind, running: RunningSessions, vitaminDGiven: Bool)
        -> QuickActionMark
    {
        switch kind {
        case .sleep: running.sleep ? .running : .none
        case .breastfeed: running.feed ? .running : .none
        case .bottle, .diaper: .none
        case .vitaminD: vitaminDGiven ? .givenToday : .none
        }
    }

    /// A row per kind that is tracked and has something logged; no running-session exception.
    public static func summaryRowKinds(
        _ totals: DailyTotals, diaperCounts: DiaperCounts, preferences: HouseholdPreferences?
    )
        -> [SummaryRowKind]
    {
        var kinds: [SummaryRowKind] = []
        if tracks(preferences, .sleep) && totals.sleepCount > 0 { kinds.append(.sleep) }
        if tracks(preferences, .feed) && totals.feedCount > 0 { kinds.append(.feed) }
        if tracks(preferences, .diaper) && diaperCounts.total > 0 { kinds.append(.diapers) }
        return kinds
    }

    /// The status block's rows: on today the tiles' rule without Sleep (the Sleep card has it, SWF-78);
    /// on a past day only the kinds with a total.
    public static func statusRowKinds(
        _ preferences: HouseholdPreferences?, running: RunningSessions, totalKinds: [SummaryRowKind], isToday: Bool
    ) -> [TrackedKind] {
        guard !isToday else { return enabledTileKinds(preferences, running: running).filter { $0 != .sleep } }
        return TrackedKind.allCases.filter { kind in
            switch kind {
            case .sleep: totalKinds.contains(.sleep)
            case .feed: totalKinds.contains(.feed)
            case .diaper: totalKinds.contains(.diapers)
            case .vitaminD: false
            }
        }
    }

    /// Today's Sleep card: when Sleep is tracked or a sleep runs (the tiles' rule); never on a past day.
    public static func showsSleepCard(_ preferences: HouseholdPreferences?, running: RunningSessions, isToday: Bool)
        -> Bool
    {
        isToday && (tracks(preferences, .sleep) || running.sleep)
    }

    /// What tapping the Sleep card opens: the Sleep plan whenever there is a prediction to show
    /// (stale included), the running sleep without one, else nothing.
    public static func sleepCardAction(_ prediction: SleepPrediction?, asleep: Bool) -> SleepCardAction {
        if let prediction, prediction.state != .insufficientData { return .openSleepPlan }
        return asleep ? .openRunningSleep : .none
    }

    /// Today's dose untaken at or after the household's Stockholm warning hour. `loaded` keeps a
    /// placeholder or failed first fetch from claiming anything.
    public static func isVitaminDLate(
        _ vitaminD: VitaminDSummary?, now: Date, loaded: Bool, preferences: HouseholdPreferences?
    ) -> Bool {
        guard let preferences, warningApplies(preferences) else { return false }
        return loaded && vitaminD == nil && AppTimeZone.appHour(at: now) >= preferences.vitaminDWarningHour
    }

    /// Today's dose untaken, yesterday logged something that started yesterday, and none of it was
    /// a dose. Computed now, shown from I4.
    public static func missedVitaminDYesterday(
        _ vitaminD: VitaminDSummary?, yesterdayEvents: [TimelineEvent], yesterdayDate: String,
        preferences: HouseholdPreferences?
    ) -> Bool {
        guard let preferences, warningApplies(preferences) else { return false }
        let startedYesterday = yesterdayEvents.filter { !startedBefore($0.at, date: yesterdayDate) }
        return vitaminD == nil && !startedYesterday.isEmpty
            && !startedYesterday.contains { $0.detail.kind == .vitaminD }
    }

    /// Started on a Stockholm day before `date`: a session carried over into that day's list.
    /// `YYYY-MM-DD` strings order like the dates they name.
    public static func startedBefore(_ at: Date, date: String) -> Bool {
        AppTimeZone.appDateString(at: at) < date
    }

    /// Started on or before `date` and ended on a later Stockholm day. A running session never does.
    public static func endedAfter(at: Date, endedAt: Date?, date: String) -> Bool {
        guard let endedAt else { return false }
        return AppTimeZone.appDateString(at: at) <= date && AppTimeZone.appDateString(at: endedAt) > date
    }

    /// A finished midnight-crossing session's minutes inside `date`, when only part of it counts
    /// there; `nil` when the whole session counts, and for a running one.
    public static func partialDayMinutes(_ event: TimelineEvent, date: String) -> Int? {
        guard event.endedAt != nil, let dayMinutes = event.dayMinutes else { return nil }
        let durationMinutes: Int
        switch event.detail {
        case .sleep(let minutes), .breastfeed(let minutes, _, _): durationMinutes = minutes
        default: return nil
        }
        guard startedBefore(event.at, date: date) || endedAfter(at: event.at, endedAt: event.endedAt, date: date) else {
            return nil
        }
        return dayMinutes < durationMinutes ? dayMinutes : nil
    }

    /// Collapses back-to-back sleeps under `sleepGroupGapMinutes` apart into one group, which takes
    /// its newest member's place. Any other event between two sleeps ends the group. Display only.
    public static func groupTimelineEvents(_ events: [TimelineEvent]) -> [TimelineItem] {
        var clusters: [[TimelineEvent]] = []
        var current: [TimelineEvent]?
        for event in events.sorted(by: { $0.at < $1.at }) {
            guard event.detail.kind == .sleep else {
                current = nil
                continue
            }
            let gap = current?.last?.endedAt.map { event.at.timeIntervalSince($0) } ?? .infinity
            if current != nil, gap < Double(sleepGroupGapMinutes * 60) {
                current!.append(event)
                clusters[clusters.count - 1] = current!
            } else {
                current = [event]
                clusters.append([event])
            }
        }

        var groupByNewestId: [String: SleepGroup] = [:]
        var hidden: Set<String> = []
        for cluster in clusters where cluster.count > 1 {
            let ids = Set(cluster.map(\.id))
            let ordered = events.filter { ids.contains($0.id) }
            groupByNewestId[ordered[0].id] = SleepGroup(
                id: ordered[0].id,
                events: ordered,
                at: cluster[0].at,
                endedAt: cluster[cluster.count - 1].endedAt,
                totalMinutes: cluster.reduce(0) { sum, e in
                    guard case .sleep(let minutes) = e.detail else { return sum }
                    return sum + (e.dayMinutes ?? minutes)
                }
            )
            hidden.formUnion(ordered.dropFirst().map(\.id))
        }

        return events.compactMap { event in
            if hidden.contains(event.id) { return nil }
            return groupByNewestId[event.id].map(TimelineItem.sleepGroup) ?? .event(event)
        }
    }

    /// Missing preferences mean "not yet known": every kind is tracked, so nothing is hidden.
    public static func tracks(_ preferences: HouseholdPreferences?, _ kind: TrackedKind) -> Bool {
        guard let preferences else { return true }
        switch kind {
        case .sleep: return preferences.trackSleep
        case .feed: return preferences.trackFeed
        case .diaper: return preferences.trackDiaper
        case .vitaminD: return preferences.trackVitaminD
        }
    }

    // MARK: Private

    private static func warningApplies(_ preferences: HouseholdPreferences) -> Bool {
        preferences.trackVitaminD && preferences.vitaminDWarningEnabled
    }

    private static func elapsedMinutes(since start: Date, now: Date) -> Int {
        max(0, Int((now.timeIntervalSince(start) / 60).rounded()))
    }

    /// A running breastfeed is reported here, never as a last feed; one without a side isn't active.
    private static func activeBreastfeed(_ feed: FeedSummary?) -> ActiveBreastfeed? {
        guard case .breastfeed(let session) = feed, session.isActive, let side = session.currentSide else { return nil }
        return ActiveBreastfeed(
            eventId: session.eventId, currentSide: side, currentSideStartedAt: session.currentSideStartedAt,
            isPaused: session.isPaused, leftMinutes: session.leftMinutes, rightMinutes: session.rightMinutes)
    }

    private static func lastFeed(_ feed: FeedSummary) -> LastFeed? {
        switch feed {
        case .bottle(let at, let amountMl):
            return LastFeed(detail: .bottle(amountMl: amountMl), at: at)
        case .breastfeed(let session):
            guard !session.isActive else { return nil }
            return LastFeed(
                detail: .breastfeed(
                    durationMinutes: session.leftMinutes + session.rightMinutes, leftMinutes: session.leftMinutes,
                    rightMinutes: session.rightMinutes), at: session.at)
        }
    }

    public static func timelineEvent(_ event: EventResponse) -> TimelineEvent {
        let detail: EventDetail
        var running = false
        switch event.detail {
        case .sleep(let minutes, let isActive):
            detail = .sleep(durationMinutes: minutes)
            running = isActive
        case .breastfeed(let minutes, let left, let right, let isActive):
            detail = .breastfeed(durationMinutes: minutes, leftMinutes: left, rightMinutes: right)
            running = isActive
        case .bottle(let amountMl): detail = .bottle(amountMl: amountMl)
        case .diaper(let type, let size): detail = .diaper(type, size: size)
        case .vitaminD(let drops): detail = .vitaminD(drops: drops)
        }
        return TimelineEvent(
            id: event.id,
            at: event.startTime,
            endedAt: running ? nil : event.endTime,
            detail: detail,
            loggedByInitial: event.loggedByName?.first.map { String($0).uppercased() } ?? "?",
            dayMinutes: event.dayMinutes,
            sleepKind: event.sleepKind
        )
    }
}
