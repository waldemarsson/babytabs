import Foundation

// The Today read endpoints' response shapes (`frontend/src/lib/events.ts`,
// `backend/BabyTabs.Api/Events/EventEndpoints.cs`). Ids stay strings: the app only passes them
// back and compares them.

public enum BreastSide: String, Codable, Sendable {
    case left, right
}

public enum DiaperType: String, Decodable, Sendable {
    case pee, poop, both, empty
}

public enum DiaperSize: String, Codable, Sendable {
    case small, large
}

/// `diaperCounts` and `vitaminD` are the requested calendar date's; the last sleep, feed and diaper are the
/// latest ever, whatever the date.
public struct TodayResponse: Decodable, Sendable, Equatable {
    public var lastSleep: SleepSummary?
    public var lastFeed: FeedSummary?
    public var lastDiaper: DiaperSummary?
    public var diaperCounts: DiaperCounts
    public var vitaminD: VitaminDSummary?

    public init(
        lastSleep: SleepSummary? = nil, lastFeed: FeedSummary? = nil, lastDiaper: DiaperSummary? = nil,
        diaperCounts: DiaperCounts, vitaminD: VitaminDSummary? = nil
    ) {
        self.lastSleep = lastSleep
        self.lastFeed = lastFeed
        self.lastDiaper = lastDiaper
        self.diaperCounts = diaperCounts
        self.vitaminD = vitaminD
    }
}

public struct SleepSummary: Decodable, Sendable, Equatable {
    public var eventId: String?
    public var isActive: Bool
    public var startedAt: Date
    public var endedAt: Date?
    public var durationMinutes: Int?

    public init(
        eventId: String? = nil, isActive: Bool, startedAt: Date, endedAt: Date? = nil, durationMinutes: Int? = nil
    ) {
        self.eventId = eventId
        self.isActive = isActive
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationMinutes = durationMinutes
    }
}

public enum FeedSummary: Decodable, Sendable, Equatable {
    case bottle(at: Date, amountMl: Int)
    case breastfeed(BreastfeedSummary)
    case solids(at: Date, size: SolidsSize?)

    public struct BreastfeedSummary: Decodable, Sendable, Equatable {
        public var eventId: String?
        public var at: Date
        public var isActive: Bool
        public var leftMinutes: Int
        public var rightMinutes: Int
        public var currentSide: BreastSide?
        public var currentSideStartedAt: Date?
        public var isPaused: Bool

        public init(
            eventId: String? = nil, at: Date, isActive: Bool, leftMinutes: Int, rightMinutes: Int,
            currentSide: BreastSide? = nil, currentSideStartedAt: Date? = nil, isPaused: Bool
        ) {
            self.eventId = eventId
            self.at = at
            self.isActive = isActive
            self.leftMinutes = leftMinutes
            self.rightMinutes = rightMinutes
            self.currentSide = currentSide
            self.currentSideStartedAt = currentSideStartedAt
            self.isPaused = isPaused
        }
    }

    public var at: Date {
        switch self {
        case .bottle(let at, _): at
        case .breastfeed(let feed): feed.at
        case .solids(let at, _): at
        }
    }

    private enum CodingKeys: String, CodingKey { case kind, at, amountMl }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "bottle":
            self = .bottle(
                at: try container.decode(Date.self, forKey: .at),
                amountMl: try container.decode(Int.self, forKey: .amountMl))
        case "breastfeed":
            self = .breastfeed(try BreastfeedSummary(from: decoder))
        case let kind:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "Unknown feed kind \(kind)")
        }
    }
}

public struct DiaperSummary: Decodable, Sendable, Equatable {
    public var diaperType: DiaperType
    public var size: DiaperSize?
    public var at: Date

    public init(diaperType: DiaperType, size: DiaperSize? = nil, at: Date) {
        self.diaperType = diaperType
        self.size = size
        self.at = at
    }
}

public struct DiaperCounts: Decodable, Sendable, Equatable {
    public var total: Int
    public var pee: Int
    public var poop: Int
    public var empty: Int

    public static let zero = DiaperCounts(total: 0, pee: 0, poop: 0, empty: 0)

    public init(total: Int, pee: Int, poop: Int, empty: Int) {
        self.total = total
        self.pee = pee
        self.poop = poop
        self.empty = empty
    }
}

/// The requested date's vitamin D dose.
public struct VitaminDSummary: Decodable, Sendable, Equatable {
    public var eventId: String
    public var at: Date
    public var loggedByName: String?

    public init(eventId: String, at: Date, loggedByName: String? = nil) {
        self.eventId = eventId
        self.at = at
        self.loggedByName = loggedByName
    }
}

/// One row of `GET /babies/{babyId}/events?date=`, newest first.
public struct EventResponse: Decodable, Sendable, Equatable {
    public var id: String
    public var startTime: Date
    public var endTime: Date?
    public var detail: Detail
    public var loggedByName: String?
    /// A breastfeed's fed time before rounding, pauses excluded (a running one up to the read), so a
    /// day's total rounds once; `nil` for the other kinds.
    public var fedSeconds: TimeInterval?
    public var notes: String? = nil
    /// A breastfeed's segments, oldest first, read from its `detail`; `nil` for the other kinds.
    public var segments: [BreastSegment]? = nil
    /// A sleep's explicit night/nap call from its `dataJSON` (SWF-71); `nil` = automatic.
    public var sleepKind: SleepKind? = nil

    /// Discriminated by `kind`; breastfeed `segments` are lifted to `EventResponse.segments`.
    public enum Detail: Decodable, Sendable, Equatable {
        case sleep(durationMinutes: Int, isActive: Bool)
        case bottle(amountMl: Int)
        case breastfeed(durationMinutes: Int, leftMinutes: Int, rightMinutes: Int, isActive: Bool)
        case diaper(DiaperType, size: DiaperSize?)
        case vitaminD(drops: Int)
        /// `size` is `nil` when it is missing or unknown.
        case solids(size: SolidsSize?)

        private enum CodingKeys: String, CodingKey {
            case kind, durationMinutes, isActive, amountMl, leftMinutes, rightMinutes, diaperType, size, drops
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            switch try c.decode(String.self, forKey: .kind) {
            case "sleep":
                self = .sleep(
                    durationMinutes: try c.decode(Int.self, forKey: .durationMinutes),
                    isActive: try c.decode(Bool.self, forKey: .isActive))
            case "bottle":
                self = .bottle(amountMl: try c.decode(Int.self, forKey: .amountMl))
            case "breastfeed":
                self = .breastfeed(
                    durationMinutes: try c.decode(Int.self, forKey: .durationMinutes),
                    leftMinutes: try c.decode(Int.self, forKey: .leftMinutes),
                    rightMinutes: try c.decode(Int.self, forKey: .rightMinutes),
                    isActive: try c.decode(Bool.self, forKey: .isActive)
                )
            case "diaper":
                self = .diaper(
                    try c.decode(DiaperType.self, forKey: .diaperType),
                    size: try c.decodeIfPresent(DiaperSize.self, forKey: .size))
            case "vitaminD":
                self = .vitaminD(drops: try c.decode(Int.self, forKey: .drops))
            case let kind:
                throw DecodingError.dataCorruptedError(
                    forKey: .kind, in: c, debugDescription: "Unknown event kind \(kind)")
            }
        }
    }

    public init(
        id: String, startTime: Date, endTime: Date? = nil, detail: Detail, loggedByName: String? = nil,
        fedSeconds: TimeInterval? = nil, notes: String? = nil, segments: [BreastSegment]? = nil,
        sleepKind: SleepKind? = nil
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.detail = detail
        self.loggedByName = loggedByName
        self.fedSeconds = fedSeconds
        self.notes = notes
        self.segments = segments
        self.sleepKind = sleepKind
    }
}

extension EventResponse {
    private enum CodingKeys: String, CodingKey { case id, startTime, endTime, detail, loggedByName, fedSeconds, notes }
    private enum SegmentsKey: String, CodingKey { case segments }

    // Written out only to lift `segments` from `detail`; in an extension so the memberwise
    // initializer stays.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startTime = try c.decode(Date.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        detail = try c.decode(Detail.self, forKey: .detail)
        loggedByName = try c.decodeIfPresent(String.self, forKey: .loggedByName)
        fedSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .fedSeconds)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        segments = try c.nestedContainer(keyedBy: SegmentsKey.self, forKey: .detail).decodeIfPresent(
            [BreastSegment].self, forKey: .segments)
    }
}

/// One side stretch of a breastfeed; `endedAt` is `nil` only on a running session's open segment.
public struct BreastSegment: Codable, Sendable, Equatable {
    public var side: BreastSide
    public var startedAt: Date
    public var endedAt: Date?

    public init(side: BreastSide, startedAt: Date, endedAt: Date? = nil) {
        self.side = side
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

/// What a household tracks on Today and when an unlogged vitamin D dose warns.
public struct HouseholdPreferences: Codable, Sendable, Equatable {
    public var trackSleep: Bool
    public var trackFeed: Bool
    public var trackDiaper: Bool
    public var trackVitaminD: Bool
    public var trackDevelopment: Bool
    public var vitaminDWarningEnabled: Bool
    /// The Stockholm clock hour (0–23) from which an unlogged dose is late.
    public var vitaminDWarningHour: Int

    public init(
        trackSleep: Bool, trackFeed: Bool, trackDiaper: Bool, trackVitaminD: Bool, trackDevelopment: Bool,
        vitaminDWarningEnabled: Bool, vitaminDWarningHour: Int
    ) {
        self.trackSleep = trackSleep
        self.trackFeed = trackFeed
        self.trackDiaper = trackDiaper
        self.trackVitaminD = trackVitaminD
        self.trackDevelopment = trackDevelopment
        self.vitaminDWarningEnabled = vitaminDWarningEnabled
        self.vitaminDWarningHour = vitaminDWarningHour
    }
}

extension HouseholdPreferences {
    /// Matches `HouseholdPreferences.Default` in the backend: everything tracked, warn at 14:00 Stockholm.
    public static let `default` = HouseholdPreferences(
        trackSleep: true,
        trackFeed: true,
        trackDiaper: true,
        trackVitaminD: true,
        trackDevelopment: true,
        vitaminDWarningEnabled: true,
        vitaminDWarningHour: 14
    )
}
