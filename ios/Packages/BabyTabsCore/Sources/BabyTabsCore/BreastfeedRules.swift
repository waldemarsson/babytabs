import Foundation

/// A running or paused breastfeed session. The minutes are closed segments only; the open one runs
/// from `currentSideStartedAt`, which is `nil` while paused.
public struct BreastSession: Decodable, Sendable, Equatable {
    public var eventId: String
    public var isActive: Bool
    public var leftMinutes: Int
    public var rightMinutes: Int
    public var currentSide: BreastSide?
    public var currentSideStartedAt: Date?
    public var isPaused: Bool
    /// When the whole feed started, on whichever side.
    public var startedAt: Date?

    public init(
        eventId: String, isActive: Bool, leftMinutes: Int, rightMinutes: Int, currentSide: BreastSide? = nil,
        currentSideStartedAt: Date? = nil, isPaused: Bool, startedAt: Date? = nil
    ) {
        self.eventId = eventId
        self.isActive = isActive
        self.leftMinutes = leftMinutes
        self.rightMinutes = rightMinutes
        self.currentSide = currentSide
        self.currentSideStartedAt = currentSideStartedAt
        self.isPaused = isPaused
        self.startedAt = startedAt
    }
}

public enum BreastfeedAction: Sendable, Equatable {
    case `switch`, pause
    /// On the given side; `nil` continues the last one.
    case resume(BreastSide?)
}

/// Live numbers on the running screen (PWA `log/feed/breastfeed/+page.svelte`): the banked minutes
/// plus the open segment, which only the clock moves.
public enum BreastfeedRules {
    public struct Totals: Equatable, Sendable {
        public var left: Int
        public var right: Int
        public var total: Int { left + right }

        public init(left: Int, right: Int) {
            self.left = left
            self.right = right
        }
    }

    /// Time on the open segment; 0 while paused.
    public static func currentSideElapsed(_ session: BreastSession, now: Date) -> TimeInterval {
        guard let start = session.currentSideStartedAt else { return 0 }
        return max(0, now.timeIntervalSince(start))
    }

    /// Per side: the server's closed minutes, plus the open segment's rounded minutes on the current
    /// side (the page's `sideTotals`).
    public static func totals(_ session: BreastSession, now: Date) -> Totals {
        let open = Int((currentSideElapsed(session, now: now) / 60).rounded())
        return Totals(
            left: session.leftMinutes + (session.currentSide == .left ? open : 0),
            right: session.rightMinutes + (session.currentSide == .right ? open : 0)
        )
    }

    /// The suggested side first; without a suggestion, Left (PWA `?? 'left'`).
    public static func startOrder(suggested: BreastSide?) -> [BreastSide] {
        suggested == .right ? [.right, .left] : [.left, .right]
    }
}

extension BreastSession {
    /// Today's running breastfeed as the session the screen acts on; `nil` without an event id.
    public init?(_ active: ActiveBreastfeed) {
        guard let eventId = active.eventId else { return nil }
        self.init(
            eventId: eventId, isActive: true, leftMinutes: active.leftMinutes, rightMinutes: active.rightMinutes,
            currentSide: active.currentSide, currentSideStartedAt: active.currentSideStartedAt,
            isPaused: active.isPaused, startedAt: active.startedAt
        )
    }
}
