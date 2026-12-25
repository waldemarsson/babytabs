import Foundation

/// What the running sleep is, as the Live Activity names it (SWF-73).
public enum SleepLiveActivityKind: Sendable, Equatable {
    /// `ordinal`: today's daytime naps up to and including this one, 1-based.
    case nap(ordinal: Int)
    case night
}

/// One running sleep's Live Activity, as it should look now.
public struct SleepLiveActivityDesired: Sendable, Equatable {
    public let eventId: UUID
    public let babyId: UUID
    public let babyName: String
    public let startedAt: Date
    public let kind: SleepLiveActivityKind
    /// `nil` with the prediction switched off, insufficient data or no window to show.
    public let expectedWake: PredictedTimeWindow?
    /// The household has more than one baby: the Watch names the baby instead of "Asleep".
    public let multipleBabies: Bool

    public init(
        eventId: UUID, babyId: UUID, babyName: String, startedAt: Date, kind: SleepLiveActivityKind,
        expectedWake: PredictedTimeWindow?, multipleBabies: Bool
    ) {
        self.eventId = eventId
        self.babyId = babyId
        self.babyName = babyName
        self.startedAt = startedAt
        self.kind = kind
        self.expectedWake = expectedWake
        self.multipleBabies = multipleBabies
    }
}

/// What reconciling the wanted Live Activities with the running ones does.
public struct SleepLiveActivityChanges: Sendable, Equatable {
    public var start: [SleepLiveActivityDesired] = []
    /// The running activity's id and what it should show now.
    public var update: [(activityId: String, desired: SleepLiveActivityDesired)] = []
    public var end: [String] = []

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.start == rhs.start && lhs.end == rhs.end
            && lhs.update.map(\.activityId) == rhs.update.map(\.activityId)
            && lhs.update.map(\.desired) == rhs.update.map(\.desired)
    }
}

/// Decides which sleeps have a Live Activity and what each shows (SWF-73).
public enum SleepLiveActivityPlanner {
    /// One baby of the active household, with what Today already reads for it.
    public struct Baby: Sendable {
        public let id: UUID
        public let name: String
        /// The running sleep, if any.
        public let running: (eventId: UUID, startedAt: Date)?
        /// Its sleeps as the prediction reads them (the running one included).
        public let sleeps: [SleepInterval]
        public let prediction: SleepPrediction?
        public let nightWindow: NightWindow

        public init(
            id: UUID, name: String, running: (eventId: UUID, startedAt: Date)?, sleeps: [SleepInterval],
            prediction: SleepPrediction?, nightWindow: NightWindow = .default
        ) {
            self.id = id
            self.name = name
            self.running = running
            self.sleeps = sleeps
            self.prediction = prediction
            self.nightWindow = nightWindow
        }
    }

    /// Every running sleep in the household; none while sleep isn't tracked.
    public static func desired(
        babies: [Baby], tracksSleep: Bool, showsPrediction: Bool, now: Date, zone: TimeZone = AppTimeZone.current
    ) -> [SleepLiveActivityDesired] {
        guard tracksSleep else { return [] }
        return babies.compactMap { baby in
            guard let running = baby.running else { return nil }
            let explicit = baby.sleeps.first { $0.start == running.startedAt && $0.end == nil }?.kind
            let kind = NightSleepRule.effectiveKind(
                start: running.startedAt, end: max(now, running.startedAt), kind: explicit,
                predicted: baby.prediction?.state, window: baby.nightWindow, zone: zone)
            let wake = baby.prediction.flatMap { prediction in
                showsPrediction && [.asleep, .nightSleep].contains(prediction.state) ? prediction.expectedWake : nil
            }
            return SleepLiveActivityDesired(
                eventId: running.eventId, babyId: baby.id, babyName: baby.name, startedAt: running.startedAt,
                kind: kind == .night
                    ? .night
                    : .nap(
                        ordinal: napOrdinal(
                            baby.sleeps, running: running.startedAt, now: now, window: baby.nightWindow, zone: zone)),
                expectedWake: wake, multipleBabies: babies.count > 1)
        }
    }

    /// Naps on the running sleep's app day that started no later than it, itself included.
    static func napOrdinal(
        _ sleeps: [SleepInterval], running: Date, now: Date, window: NightWindow = .default, zone: TimeZone
    ) -> Int {
        let day = AppTimeZone.appDateString(at: running, in: zone)
        let earlier = sleeps.filter { sleep in
            sleep.start < running && AppTimeZone.appDateString(at: sleep.start, in: zone) == day
                && NightSleepRule.effectiveKind(
                    start: sleep.start, end: sleep.end ?? now, kind: sleep.kind, window: window, zone: zone) == .nap
        }
        return earlier.count + 1
    }

    /// Starts what is missing, updates what runs, ends what no longer has a running sleep (and any
    /// duplicate for the same sleep). `expired`: iOS ended it after 8 hours but still shows it. One whose
    /// sleep still runs stays until its replacement in `start` is up, which iOS may refuse.
    public static func reconcile(
        desired: [SleepLiveActivityDesired], active: [(activityId: String, eventId: UUID)],
        expired: [(activityId: String, eventId: UUID)] = []
    ) -> SleepLiveActivityChanges {
        var changes = SleepLiveActivityChanges()
        var claimed: Set<UUID> = []
        let wanted = Dictionary(desired.map { ($0.eventId, $0) }, uniquingKeysWith: { first, _ in first })
        for activity in active {
            if let want = wanted[activity.eventId], !claimed.contains(activity.eventId) {
                claimed.insert(activity.eventId)
                changes.update.append((activity.activityId, want))
            } else {
                changes.end.append(activity.activityId)
            }
        }
        changes.end += expired.filter { wanted[$0.eventId] == nil || claimed.contains($0.eventId) }.map(\.activityId)
        changes.start = desired.filter { !claimed.contains($0.eventId) }
        return changes
    }
}

/// Where the expected-wake band starts on the Live Activity's progress bar, which runs from the
/// sleep's start to the window's end.
public enum SleepLiveActivityWakeTrack {
    /// `nil` when the window ends before the sleep started (no bar); else clamped to 0…1.
    public static func windowStartFraction(startedAt: Date, window: PredictedTimeWindow) -> Double? {
        let span = window.windowEnd.timeIntervalSince(startedAt)
        guard span > 0 else { return nil }
        return min(1, max(0, window.windowStart.timeIntervalSince(startedAt) / span))
    }
}

/// `babytabs://sleep/<baby id>`: a tap on the Live Activity opens Today on that baby.
public enum SleepLiveActivityDeepLink {
    public static let scheme = "babytabs"
    static let host = "sleep"

    public static func url(babyId: UUID) -> URL {
        URL(string: "\(scheme)://\(host)/\(babyId.uuidString)")!
    }

    public static func babyId(from url: URL) -> UUID? {
        guard url.scheme == scheme, url.host() == host, url.pathComponents.count == 2 else { return nil }
        return UUID(uuidString: url.pathComponents[1])
    }
}
