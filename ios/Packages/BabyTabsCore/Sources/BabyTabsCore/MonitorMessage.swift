import Foundation

/// The baby station's battery as iOS reports it.
public struct MonitorBattery: Equatable, Sendable {
    /// `0...100`, or `nil` when unknown (simulator, or battery monitoring off).
    public let percent: Int?
    public let isCharging: Bool

    /// Anything outside `0...100` counts as unknown; iOS reports an unknown level as −1.
    public init(percent: Int?, isCharging: Bool) {
        self.percent = percent.flatMap { (0...100).contains($0) ? $0 : nil }
        self.isCharging = isCharging
    }
}

/// What the baby station tells the parent about itself.
public struct MonitorStationStatus: Equatable, Sendable {
    public let babyId: UUID
    public let babyName: String
    public let battery: MonitorBattery
    /// iOS took the microphone, e.g. for a call.
    public let isMicrophonePaused: Bool

    public init(babyId: UUID, babyName: String, battery: MonitorBattery, isMicrophonePaused: Bool) {
        self.babyId = babyId
        self.babyName = babyName
        self.battery = battery
        self.isMicrophonePaused = isMicrophonePaused
    }
}

public enum MonitorMessageError: Error, Equatable {
    case truncated
    case oversized
    case unknownType(UInt8)
    case malformed
    /// The other iPhone runs another BabyTabs version.
    case unsupportedVersion(UInt16)
}

/// Everything the two iPhones say to each other (SWF-154).
///
/// On the wire: a 4-byte big-endian body length, then the body: one type byte and its payload. Read
/// `headerLength` bytes, ask `bodyLength(header:)` how many follow, then decode those with `init(body:)`.
/// The framing and the start of `hello` must never change, or versions can't recognise each other.
public enum MonitorMessage: Equatable, Sendable {
    /// First message in both directions; carries `protocolVersion`.
    case hello

    /// "Still here", every `heartbeatInterval` in both directions. The baby station sends it only to the
    /// parent that listens, so the first one also tells a parent that its `listen` was accepted.
    case heartbeat

    // Baby station to parent.
    /// To everyone who connects, listening or not.
    case status(MonitorStationStatus)
    /// Room level in dBFS, `-100...0`.
    case level(Int)
    /// 16 kHz mono 16-bit PCM.
    case audio([Int16])
    /// Another parent is already listening.
    case busy
    /// Someone stopped the baby station on purpose.
    case stopped

    // Parent to baby station.
    /// Asks for the one listening slot. The random ID stays the same on this iPhone, so its new connection
    /// replaces its old one instead of finding the station busy.
    case listen(UUID)
    /// One `audio` message arrived. The baby station holds audio back when these lag behind.
    case audioReceived
    case sensitivity(MonitorSensitivity)
    case listenNow(Bool)
    case levels(Bool)

    public static let protocolVersion: UInt16 = 1
    public static let heartbeatInterval: TimeInterval = 2
    public static let headerLength = 4
    /// Two seconds of audio: room for the 1 s pre-roll plus the microphone buffer that triggered it.
    public static let maxBodyLength = 1 + 2 * 2 * MonitorSoundTrigger.sampleRate

    private static let unknownBattery = UInt8.max

    private enum Kind: UInt8 {
        case hello = 1
        case status, heartbeat, level, audio, busy, stopped, sensitivity, listenNow, levels, listen, audioReceived
    }

    /// Header and body. Throws `oversized` rather than producing something the other iPhone would refuse.
    public func encoded() throws(MonitorMessageError) -> Data {
        let (kind, payload) = wire
        let length = 1 + payload.count
        guard length <= Self.maxBodyLength else { throw .oversized }
        return Self.bigEndian(UInt32(length)) + [kind.rawValue] + payload
    }

    private var wire: (Kind, Data) {
        switch self {
        case .hello: return (.hello, Self.bigEndian(Self.protocolVersion))
        case .status(let status):
            let flags: UInt8 = (status.battery.isCharging ? 1 : 0) | (status.isMicrophonePaused ? 2 : 0)
            let percent = status.battery.percent.map { UInt8($0) } ?? Self.unknownBattery
            return (.status, Data([flags, percent]) + Self.bytes(status.babyId) + Data(status.babyName.utf8))
        case .heartbeat: return (.heartbeat, Data())
        case .level(let level): return (.level, Data([UInt8(-min(max(level, -100), 0))]))
        case .audio(let samples):
            var payload = Data(capacity: samples.count * 2)
            for sample in samples {
                payload.append(UInt8(truncatingIfNeeded: sample >> 8))
                payload.append(UInt8(truncatingIfNeeded: sample))
            }
            return (.audio, payload)
        case .busy: return (.busy, Data())
        case .stopped: return (.stopped, Data())
        case .sensitivity(let sensitivity): return (.sensitivity, Data([sensitivity.rawValue]))
        case .listenNow(let isOn): return (.listenNow, Data([isOn ? 1 : 0]))
        case .levels(let isOn): return (.levels, Data([isOn ? 1 : 0]))
        case .listen(let id): return (.listen, Self.bytes(id))
        case .audioReceived: return (.audioReceived, Data())
        }
    }

    /// How many bytes to read after the header; refuses a length no message has before anything is allocated.
    public static func bodyLength(header: Data) throws(MonitorMessageError) -> Int {
        guard header.count >= headerLength else { throw .truncated }
        let length = header.prefix(headerLength).reduce(0) { $0 << 8 | Int($1) }
        guard length > 0 else { throw .malformed }
        guard length <= maxBodyLength else { throw .oversized }
        return length
    }

    public init(body: Data) throws(MonitorMessageError) {
        guard let type = body.first else { throw .truncated }
        guard body.count <= Self.maxBodyLength else { throw .oversized }
        guard let kind = Kind(rawValue: type) else { throw .unknownType(type) }
        let payload = [UInt8](body.dropFirst())

        switch kind {
        case .hello:
            guard payload.count >= 2 else { throw .truncated }
            let version = UInt16(payload[0]) << 8 | UInt16(payload[1])
            // Before any other check: another version may have added fields.
            guard version == Self.protocolVersion else { throw .unsupportedVersion(version) }
            guard payload.count == 2 else { throw .malformed }
            self = .hello
        case .status:
            guard payload.count >= 2 + Self.uuidLength else { throw .truncated }
            let (flags, percent) = (payload[0], payload[1])
            guard flags <= 3, percent <= 100 || percent == Self.unknownBattery,
                let name = String(bytes: payload[(2 + Self.uuidLength)...], encoding: .utf8)
            else { throw .malformed }
            self = .status(
                MonitorStationStatus(
                    babyId: Self.uuid(payload[2..<(2 + Self.uuidLength)]), babyName: name,
                    battery: MonitorBattery(
                        percent: percent == Self.unknownBattery ? nil : Int(percent), isCharging: flags & 1 != 0),
                    isMicrophonePaused: flags & 2 != 0))
        case .audio:
            guard payload.count.isMultiple(of: 2) else { throw .truncated }
            self = .audio(
                stride(from: 0, to: payload.count, by: 2).map {
                    Int16(bitPattern: UInt16(payload[$0]) << 8 | UInt16(payload[$0 + 1]))
                })
        case .level:
            let value = try Self.singleByte(payload)
            guard value <= 100 else { throw .malformed }
            self = .level(-Int(value))
        case .sensitivity:
            guard let sensitivity = MonitorSensitivity(rawValue: try Self.singleByte(payload)) else {
                throw .malformed
            }
            self = .sensitivity(sensitivity)
        case .listenNow: self = .listenNow(try Self.flag(payload))
        case .levels: self = .levels(try Self.flag(payload))
        case .listen:
            guard payload.count >= Self.uuidLength else { throw .truncated }
            guard payload.count == Self.uuidLength else { throw .malformed }
            self = .listen(Self.uuid(payload[...]))
        case .heartbeat: self = try Self.bare(.heartbeat, payload)
        case .busy: self = try Self.bare(.busy, payload)
        case .stopped: self = try Self.bare(.stopped, payload)
        case .audioReceived: self = try Self.bare(.audioReceived, payload)
        }
    }

    private static func bare(_ message: MonitorMessage, _ payload: [UInt8]) throws(MonitorMessageError) -> Self {
        guard payload.isEmpty else { throw .malformed }
        return message
    }

    private static let uuidLength = 16

    private static func bytes(_ id: UUID) -> Data { withUnsafeBytes(of: id.uuid) { Data($0) } }

    /// `bytes` holds exactly `uuidLength` bytes.
    private static func uuid(_ bytes: ArraySlice<UInt8>) -> UUID {
        bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    private static func singleByte(_ payload: [UInt8]) throws(MonitorMessageError) -> UInt8 {
        guard let byte = payload.first else { throw .truncated }
        guard payload.count == 1 else { throw .malformed }
        return byte
    }

    private static func flag(_ payload: [UInt8]) throws(MonitorMessageError) -> Bool {
        let byte = try singleByte(payload)
        guard byte <= 1 else { throw .malformed }
        return byte == 1
    }

    private static func bigEndian(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
