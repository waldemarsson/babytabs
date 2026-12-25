import Foundation

/// A baby station battery level that sounds the alarm.
public enum MonitorBatteryWarning: Int, Sendable, CaseIterable {
    case low = 20
    case critical = 10
}

/// Fires each battery warning once until the phone has been charged above it again.
struct MonitorBatteryAlarm: Sendable {
    /// A rise this large proves charging that happened out of contact; less may be a wobbling reading.
    private static let unseenChargeRise = 5

    private var fired: Set<MonitorBatteryWarning> = []

    /// Returns the most urgent warning that fires now, so starting at 8% gives one alarm.
    mutating func update(_ battery: MonitorBattery) -> MonitorBatteryWarning? {
        guard let percent = battery.percent else { return nil }
        let margin = battery.isCharging ? 0 : Self.unseenChargeRise
        fired = fired.filter { percent <= $0.rawValue + margin }
        guard !battery.isCharging else { return nil }
        let due = MonitorBatteryWarning.allCases.filter { percent <= $0.rawValue && !fired.contains($0) }
        fired.formUnion(due)
        return due.min { $0.rawValue < $1.rawValue }
    }
}

/// The parent station's view of one monitoring session (SWF-154): what to show, when to alarm and
/// whether to play the sound that arrives. Start a new value per session; it begins unmuted.
///
/// Pass every message to `receive` once the station has accepted this parent (its first heartbeat; `busy`
/// before that), and call `tick` about once a second. Times are seconds from any
/// steady clock that keeps running while the iPhone sleeps.
public struct MonitorSession: Sendable {
    public enum State: Equatable, Sendable {
        case connecting, quiet, live
        /// Contact has been gone for a moment: the room isn't heard, but it is too early to alarm.
        case reconnecting
        case lost
        case ended(EndReason)
    }

    public enum EndReason: Sendable {
        /// The baby station was stopped on purpose.
        case stopped
        /// Another parent was already listening when this one tried to connect.
        case busy
    }

    /// An alarm that keeps sounding while its cause lasts.
    public enum Alarm: Sendable {
        case connectionLost, microphonePaused
    }

    /// Without contact for this long: look for the station. Two missed heartbeats, so a late one changes nothing.
    public static let reconnectDelay: TimeInterval = 4
    /// Without contact for this long: alarm.
    public static let alarmDelay: TimeInterval = 15
    /// With the microphone paused for this long: alarm. The connection works then, so nothing may heal by waiting.
    public static let microphoneAlarmDelay: TimeInterval = 8
    /// Audio stops without a message, so the room counts as quiet when none has come for this long.
    public static let liveTimeout: TimeInterval = 1

    /// Silences sound-triggered audio only, never an alarm.
    public var isMuted = false
    /// The parent asked to hear the room whatever its level, which also overrides mute.
    public var listenNow = false
    /// The latest status, `nil` until the station has sent one.
    public private(set) var station: MonitorStationStatus?

    // Elapsed time rather than timestamps: a clock that jumps back adds nothing, so it can't cause an
    // alarm, and counting carries on from there, so it can't hold one back either.
    private var now: TimeInterval
    private var sinceContact: TimeInterval = 0
    private var sinceAudio = TimeInterval.infinity
    private var sincePause: TimeInterval = 0
    private var hasConnected = false
    private var endReason: EndReason?
    private var batteryAlarm = MonitorBatteryAlarm()

    public init(at time: TimeInterval) {
        now = time
    }

    public var state: State {
        if let endReason { return .ended(endReason) }
        if sinceContact >= Self.alarmDelay { return .lost }
        if !hasConnected { return .connecting }
        if sinceContact >= Self.reconnectDelay { return .reconnecting }
        return sinceAudio < Self.liveTimeout ? .live : .quiet
    }

    public var alarm: Alarm? {
        if endReason != nil { return nil }
        if state == .lost { return .connectionLost }
        return sincePause >= Self.microphoneAlarmDelay ? .microphonePaused : nil
    }

    /// Whether audio arriving now should be heard.
    public var playsAudio: Bool { listenNow || !isMuted }

    public mutating func tick(at time: TimeInterval) {
        let elapsed = max(0, time - now)
        now = time
        sinceContact += elapsed
        sinceAudio += elapsed
        if station?.isMicrophonePaused == true { sincePause += elapsed }
    }

    /// Returns a battery warning that should sound once, now.
    public mutating func receive(_ message: MonitorMessage, at time: TimeInterval) -> MonitorBatteryWarning? {
        guard endReason == nil else { return nil }
        tick(at: time)
        switch message {
        case .status(let status):
            confirmContact()
            station = status
            if !status.isMicrophonePaused { sincePause = 0 }
            return batteryAlarm.update(status.battery)
        case .audio:
            confirmContact()
            sinceAudio = 0
        case .heartbeat, .level:
            confirmContact()
        case .stopped:
            endReason = .stopped
        case .busy:
            // While reconnecting, the station may still hold this iPhone's old connection. Ending then
            // would silence the alarm, so only a first attempt ends here.
            if !hasConnected { endReason = .busy }
        case .hello, .listen, .audioReceived, .sensitivity, .listenNow, .levels:
            // A hello may be followed by busy, so it doesn't prove that anyone is monitoring.
            break
        }
        return nil
    }

    private mutating func confirmContact() {
        hasConnected = true
        sinceContact = 0
    }
}
