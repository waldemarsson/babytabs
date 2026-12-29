import Foundation

public enum LocalEventType: String, Sendable {
    case sleep
    case bottle
    case breast
    case diaper
    case weight
    case vitamind
    case solids

    public static let timelineKinds: Set<String> = [
        sleep.rawValue,
        bottle.rawValue,
        breast.rawValue,
        diaper.rawValue,
        vitamind.rawValue,
        solids.rawValue,
    ]
}

public struct BottleFeedPayload: Codable, Sendable, Equatable {
    public var amountMl: Int

    public init(amountMl: Int) {
        self.amountMl = amountMl
    }
}

/// How much solid food: a first taste, or a small or large portion.
public enum SolidsSize: String, Codable, CaseIterable, Sendable {
    case taste, small, large
}

/// A solids feed's `dataJSON`. A missing or unknown `size` (a newer client) decodes to `nil`.
public struct SolidsPayload: Codable, Sendable, Equatable {
    public var size: SolidsSize?

    public init(size: SolidsSize) {
        self.size = size
    }

    public static func size(fromJSON json: String) -> SolidsSize? {
        LocalEventJSON.decode(SolidsPayload.self, from: json)?.size
    }
}

public struct BreastFeedPayload: Codable, Sendable, Equatable {
    public var segments: [BreastSegment]
    public var recommendedStartSide: BreastSide? = nil

    public init(segments: [BreastSegment], recommendedStartSide: BreastSide? = nil) {
        self.segments = segments
        self.recommendedStartSide = recommendedStartSide
    }
}

public struct DiaperPayload: Codable, Sendable, Equatable {
    public var pee: Bool
    public var poop: Bool
    public var size: DiaperSize? = nil

    public var diaperType: DiaperType {
        switch (pee, poop) {
        case (true, true): .both
        case (true, false): .pee
        case (false, true): .poop
        case (false, false): .empty
        }
    }

    /// Legacy non-empty diapers missing `size` default to `.small` (`EfEventService.cs:1609-1612`).
    public var resolvedSize: DiaperSize? {
        (!pee && !poop) ? nil : (size ?? .small)
    }

    public init(pee: Bool, poop: Bool, size: DiaperSize? = nil) {
        self.pee = pee
        self.poop = poop
        self.size = size
    }
}

/// A parent's explicit night/nap call on a sleep; `nil` leaves it to `NightSleepRule` (SWF-71).
public enum SleepKind: String, Codable, Sendable {
    case nap, night
}

/// A sleep's `dataJSON`: `{}` until a parent marks it night or nap. An unknown `kind` (a newer
/// client) or garbage decodes to `nil` through `LocalEventJSON.decode`, so the rule decides.
public struct SleepPayload: Codable, Sendable, Equatable {
    public var kind: SleepKind?

    public init(kind: SleepKind? = nil) {
        self.kind = kind
    }

    public static func kind(fromJSON json: String) -> SleepKind? {
        LocalEventJSON.decode(SleepPayload.self, from: json)?.kind
    }
}

public struct WeightPayload: Codable, Sendable, Equatable {
    public var grams: Int

    public init(grams: Int) {
        self.grams = grams
    }
}

public struct VitaminDPayload: Codable, Sendable, Equatable {
    public static let dailyDrops = 5
    public var drops: Int

    public init(drops: Int) {
        self.drops = drops
    }
}

public enum LocalEventJSON {
    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))
        }
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = try? Date(
                string, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))
            {
                return date
            }
            if let date = try? Date(string, strategy: .iso8601) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(string)")
        }
        return decoder
    }

    public static func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? makeEncoder().encode(value),
            let string = String(data: data, encoding: .utf8)
        else { return "{}" }
        return string
    }

    public static func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? makeDecoder().decode(type, from: data)
    }
}
