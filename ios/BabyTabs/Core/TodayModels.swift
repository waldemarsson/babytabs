import Foundation

// The Today read endpoints' response shapes (`frontend/src/lib/events.ts`,
// `backend/BabyTabs.Api/Events/EventEndpoints.cs`). Ids stay strings: the app only passes them
// back and compares them.

nonisolated enum BreastSide: String, Codable, Sendable {
    case left, right
}

nonisolated enum DiaperType: String, Decodable, Sendable {
    case pee, poop, both, empty
}

nonisolated enum DiaperSize: String, Codable, Sendable {
    case small, large
}

/// `GET /babies/{babyId}/today?date=`. Only `diaperCounts` and `vitaminD` are scoped to `date`;
/// the last sleep, feed and diaper are the latest ever, whatever the date.
nonisolated struct TodayResponse: Decodable, Sendable, Equatable {
    var lastSleep: SleepSummary?
    var lastFeed: FeedSummary?
    var lastDiaper: DiaperSummary?
    var diaperCounts: DiaperCounts
    var vitaminD: VitaminDSummary?
}

nonisolated struct SleepSummary: Decodable, Sendable, Equatable {
    var eventId: String?
    var isActive: Bool
    var startedAt: Date
    var endedAt: Date?
    var durationMinutes: Int?
}

nonisolated enum FeedSummary: Decodable, Sendable, Equatable {
    case bottle(at: Date, amountMl: Int)
    case breastfeed(BreastfeedSummary)

    nonisolated struct BreastfeedSummary: Decodable, Sendable, Equatable {
        var eventId: String?
        var at: Date
        var isActive: Bool
        var leftMinutes: Int
        var rightMinutes: Int
        var currentSide: BreastSide?
        var currentSideStartedAt: Date?
        var isPaused: Bool
    }

    var at: Date {
        switch self {
        case .bottle(let at, _): at
        case .breastfeed(let feed): feed.at
        }
    }

    private enum CodingKeys: String, CodingKey { case kind, at, amountMl }

    init(from decoder: any Decoder) throws {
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

nonisolated struct DiaperSummary: Decodable, Sendable, Equatable {
    var diaperType: DiaperType
    var size: DiaperSize?
    var at: Date
}

nonisolated struct DiaperCounts: Decodable, Sendable, Equatable {
    var total: Int
    var pee: Int
    var poop: Int
    var empty: Int

    static let zero = DiaperCounts(total: 0, pee: 0, poop: 0, empty: 0)
}

/// The requested date's vitamin D dose.
nonisolated struct VitaminDSummary: Decodable, Sendable, Equatable {
    var eventId: String
    var at: Date
    var loggedByName: String?
}

/// One row of `GET /babies/{babyId}/events?date=`, newest first.
nonisolated struct EventResponse: Decodable, Sendable, Equatable {
    var id: String
    var startTime: Date
    var endTime: Date?
    var detail: Detail
    var loggedByName: String?
    /// Minutes of a sleep or breastfeed inside the requested day (a running one clipped to the
    /// server's now); `nil` for the instant kinds.
    var dayMinutes: Int?
    var notes: String? = nil
    /// A breastfeed's segments, oldest first, read from its `detail`; `nil` for the other kinds.
    var segments: [BreastSegment]? = nil

    /// Discriminated by `kind`; breastfeed `segments` are lifted to `EventResponse.segments`.
    nonisolated enum Detail: Decodable, Sendable, Equatable {
        case sleep(durationMinutes: Int, isActive: Bool)
        case bottle(amountMl: Int)
        case breastfeed(durationMinutes: Int, leftMinutes: Int, rightMinutes: Int, isActive: Bool)
        case diaper(DiaperType, size: DiaperSize?)
        case vitaminD(drops: Int)

        private enum CodingKeys: String, CodingKey {
            case kind, durationMinutes, isActive, amountMl, leftMinutes, rightMinutes, diaperType, size, drops
        }

        init(from decoder: any Decoder) throws {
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
}

nonisolated extension EventResponse {
    private enum CodingKeys: String, CodingKey { case id, startTime, endTime, detail, loggedByName, dayMinutes, notes }
    private enum SegmentsKey: String, CodingKey { case segments }

    // Written out only to lift `segments` from `detail`; in an extension so the memberwise
    // initializer stays.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startTime = try c.decode(Date.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        detail = try c.decode(Detail.self, forKey: .detail)
        loggedByName = try c.decodeIfPresent(String.self, forKey: .loggedByName)
        dayMinutes = try c.decodeIfPresent(Int.self, forKey: .dayMinutes)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        segments = try c.nestedContainer(keyedBy: SegmentsKey.self, forKey: .detail).decodeIfPresent(
            [BreastSegment].self, forKey: .segments)
    }
}

/// One side stretch of a breastfeed; `endedAt` is `nil` only on a running session's open segment.
nonisolated struct BreastSegment: Codable, Sendable, Equatable {
    var side: BreastSide
    var startedAt: Date
    var endedAt: Date?
}

/// What a household tracks on Today and when an unlogged vitamin D dose warns.
nonisolated struct HouseholdPreferences: Codable, Sendable, Equatable {
    var trackSleep: Bool
    var trackFeed: Bool
    var trackDiaper: Bool
    var trackVitaminD: Bool
    var trackDevelopment: Bool
    var vitaminDWarningEnabled: Bool
    /// The Stockholm clock hour (0–23) from which an unlogged dose is late.
    var vitaminDWarningHour: Int
}
