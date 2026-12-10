import Foundation

nonisolated enum LocalEventType: String, Sendable {
    case sleep
    case bottle
    case breast
    case diaper
    case weight
    case vitamind

    static let timelineKinds: Set<String> = [
        sleep.rawValue,
        bottle.rawValue,
        breast.rawValue,
        diaper.rawValue,
        vitamind.rawValue,
    ]
}

nonisolated struct BottleFeedPayload: Codable, Sendable, Equatable {
    var amountMl: Int
}

nonisolated struct BreastFeedPayload: Codable, Sendable, Equatable {
    var segments: [BreastSegment]
    var recommendedStartSide: BreastSide? = nil
}

nonisolated struct DiaperPayload: Codable, Sendable, Equatable {
    var pee: Bool
    var poop: Bool
    var size: DiaperSize? = nil

    var diaperType: DiaperType {
        switch (pee, poop) {
        case (true, true): .both
        case (true, false): .pee
        case (false, true): .poop
        case (false, false): .empty
        }
    }

    /// Legacy non-empty diapers missing `size` default to `.small` (`EfEventService.cs:1609-1612`).
    var resolvedSize: DiaperSize? {
        (!pee && !poop) ? nil : (size ?? .small)
    }
}

nonisolated struct WeightPayload: Codable, Sendable, Equatable {
    var grams: Int
}

nonisolated struct VitaminDPayload: Codable, Sendable, Equatable {
    static let dailyDrops = 5
    var drops: Int
}

nonisolated enum LocalEventJSON {
    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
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

    static func encode<T: Encodable>(_ value: T) -> String {
        guard let data = try? makeEncoder().encode(value),
            let string = String(data: data, encoding: .utf8)
        else { return "{}" }
        return string
    }

    static func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? makeDecoder().decode(type, from: data)
    }
}
