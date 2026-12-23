import Foundation
import Testing

@testable import BabyTabsCore

/// SWF-154: what the two iPhones say to each other.
@Suite struct MonitorMessageTests {
    private static let babyId = UUID(uuidString: "00010203-0405-0607-0809-0A0B0C0D0E0F")!

    private static func status(_ name: String, _ percent: Int?, charging: Bool, paused: Bool) -> MonitorMessage {
        .status(
            MonitorStationStatus(
                babyId: babyId, babyName: name, battery: MonitorBattery(percent: percent, isCharging: charging),
                isMicrophonePaused: paused))
    }

    static let samples: [MonitorMessage] = [
        .hello,
        status("Elsa", 82, charging: true, paused: false),
        status("Åsa-Märta 👶🏽", 0, charging: false, paused: true),
        status("", nil, charging: true, paused: true),
        status("Max", 100, charging: false, paused: false),
        .heartbeat, .level(0), .level(-37), .level(-100),
        .audio([]), .audio([0, 1, -1, 256, .min, .max]),
        .audio([Int16](repeating: -1_234, count: 32_000)),
        .busy, .stopped,
        .sensitivity(.low), .sensitivity(.medium), .sensitivity(.high),
        .listenNow(true), .listenNow(false), .levels(true), .levels(false),
        .listen(babyId), .audioReceived,
    ]

    /// Reads one message the way a connection does: header, then as many bytes as it says.
    private static func decode(_ data: Data) throws -> MonitorMessage {
        let length = try MonitorMessage.bodyLength(header: data.prefix(MonitorMessage.headerLength))
        let body = data.dropFirst(MonitorMessage.headerLength)
        #expect(body.count == length)
        return try MonitorMessage(body: body)
    }

    @Test(arguments: samples)
    func survivesEncodeAndDecode(message: MonitorMessage) throws {
        #expect(try Self.decode(message.encoded()) == message)
    }

    /// Pinned bytes: a change here breaks the monitor between app versions and needs a new `protocolVersion`.
    @Test func wireFormat() throws {
        #expect(try [UInt8](MonitorMessage.hello.encoded()) == [0, 0, 0, 3, 1, 0, 1])
        #expect(
            try [UInt8](Self.status("Bo", 55, charging: true, paused: true).encoded())
                == [0, 0, 0, 21, 2, 3, 55] + Array(0...15) + [0x42, 0x6F])
        #expect(try [UInt8](MonitorMessage.listen(Self.babyId).encoded()) == [0, 0, 0, 17, 11] + Array(0...15))
        #expect(try [UInt8](MonitorMessage.audio([0x0102]).encoded()) == [0, 0, 0, 3, 5, 1, 2])
    }

    /// Cut anywhere, a message is an error or, for a name or audio, a shorter valid one. Never a crash.
    @Test func truncatedInput() throws {
        #expect(throws: MonitorMessageError.truncated) { try MonitorMessage(body: Data()) }
        for count in 0..<MonitorMessage.headerLength {
            #expect(throws: MonitorMessageError.truncated) {
                try MonitorMessage.bodyLength(header: Data(count: count))
            }
        }
        // hello, status, level, sensitivity, listenNow, levels and listen without all their fields; half a sample.
        for body: [UInt8] in [
            [1], [1, 0], [2], [2, 0], [2, 0, 50, 1], [4], [8], [9], [10], [5, 1], [11], [11] + Array(0...14),
        ] {
            #expect(throws: MonitorMessageError.truncated, "\(body)") { try MonitorMessage(body: Data(body)) }
        }
        for message in Self.samples {
            let body = try message.encoded().dropFirst(MonitorMessage.headerLength)
            for count in 0..<min(body.count, 40) {
                #expect((try? MonitorMessage(body: body.prefix(count))) != message)
            }
        }
    }

    @Test func oversizedInputIsRefusedFromTheHeader() throws {
        #expect(throws: MonitorMessageError.oversized) {
            try MonitorMessage.bodyLength(header: Data([0xFF, 0xFF, 0xFF, 0xFF]))
        }
        let max = MonitorMessage.maxBodyLength
        #expect(max == 64_001)
        #expect(try MonitorMessage.bodyLength(header: Data([0, 0, 0xFA, 0x01])) == max)
        #expect(throws: MonitorMessageError.oversized) {
            try MonitorMessage.bodyLength(header: Data([0, 0, 0xFA, 0x02]))
        }
        #expect(throws: MonitorMessageError.oversized) { try MonitorMessage(body: Data(count: max + 1)) }
        #expect(throws: MonitorMessageError.oversized) {
            try MonitorMessage.audio([Int16](repeating: 0, count: 32_001)).encoded()
        }
    }

    @Test func unknownTypes() {
        for type in [UInt8(0)] + Array(13...255) {
            #expect(throws: MonitorMessageError.unknownType(type)) { try MonitorMessage(body: Data([type, 1])) }
        }
    }

    private static let id = [UInt8](repeating: 7, count: 16)

    @Test(
        arguments: [
            [1, 0, 1, 9],  // hello with extra bytes
            [2, 4, 50] + id, [2, 0, 101] + id, [2, 0, 254] + id,  // flags, battery
            [2, 0, 50] + id + [0xFF, 0xFE],  // name not UTF-8
            [3, 0], [6, 0], [7, 0], [12, 0],  // heartbeat, busy, stopped and audioReceived carry nothing
            [11] + id + [0],
            [4, 101], [4, 1, 1], [8, 3], [8, 0, 0], [9, 2], [10, 255],
        ] as [[UInt8]])
    func malformedInput(body: [UInt8]) {
        #expect(throws: MonitorMessageError.malformed) { try MonitorMessage(body: Data(body)) }
    }

    @Test func emptyBodyLengthIsMalformed() {
        #expect(throws: MonitorMessageError.malformed) { try MonitorMessage.bodyLength(header: Data(count: 4)) }
    }

    @Test func garbageNeverCrashes() {
        var rng = SplitMix(state: 154)
        for _ in 0..<20_000 {
            let body = Data(
                (0..<Int.random(in: 0...40, using: &rng)).map { _ in UInt8.random(in: 0...255, using: &rng) })
            // Whatever decodes must be a real message, so it survives another round.
            if let message = try? MonitorMessage(body: body) {
                #expect((try? Self.decode(message.encoded())) == message)
            }
            _ = try? MonitorMessage.bodyLength(header: body)
        }
    }

    @Test func anotherProtocolVersionIsReported() {
        #expect(throws: MonitorMessageError.unsupportedVersion(2)) { try MonitorMessage(body: Data([1, 0, 2])) }
        #expect(throws: MonitorMessageError.unsupportedVersion(0)) { try MonitorMessage(body: Data([1, 0, 0])) }
        // Even when that version's hello carries more than ours.
        #expect(throws: MonitorMessageError.unsupportedVersion(258)) {
            try MonitorMessage(body: Data([1, 1, 2, 7, 7, 7]))
        }
    }

    @Test func levelsOutsideTheScaleAreClamped() throws {
        #expect(try Self.decode(MonitorMessage.level(12).encoded()) == .level(0))
        #expect(try Self.decode(MonitorMessage.level(.min).encoded()) == .level(-100))
    }

    @Test func impossibleBatteryLevelsAreUnknown() {
        #expect(MonitorBattery(percent: -100, isCharging: false).percent == nil)
        #expect(MonitorBattery(percent: 101, isCharging: false).percent == nil)
        #expect(MonitorBattery(percent: 100, isCharging: false).percent == 100)
    }

    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
