import BabyTabsCore
import Foundation

/// The one thing to say about a parent station, the most urgent first (SWF-156). The sheet, Today's strip
/// and the sleep drawer's row all read it, so they never disagree.
nonisolated enum MonitorCondition: Equatable {
    case ended(ParentStation.EndReason)
    case lost(since: Date)
    /// This iPhone's audio was taken, e.g. by a call.
    case paused
    /// Contact has been gone for a moment, too short for the alarm; the room isn't heard.
    case reconnecting
    case connecting, microphonePaused, listeningNow, live, quiet

    var isEnded: Bool { if case .ended = self { true } else { false } }

    /// Sound can reach this iPhone.
    var isListening: Bool {
        switch self {
        case .listeningNow, .live, .quiet: true
        default: false
        }
    }
}

extension ParentStation {
    var condition: MonitorCondition {
        switch state {
        case .ended(let reason): .ended(reason)
        case .lost: .lost(since: lostSince)
        case .reconnecting: .reconnecting
        case _ where isPaused: .paused
        case .connecting: .connecting
        case _ where station.isMicrophonePaused: .microphonePaused
        case _ where listenNow: .listeningNow
        case .live: .live
        case .quiet: .quiet
        }
    }

    /// Low enough to have set off the battery alarm, and still not charging.
    var hasLowBattery: Bool {
        guard let percent = station.battery.percent else { return false }
        return !station.battery.isCharging && percent <= MonitorBatteryWarning.low.rawValue
    }
}

/// What this iPhone does in the monitor, in two lines (SWF-176): Today's strip, the row in Room and the sleep
/// drawer, and VoiceOver on the Room button.
nonisolated struct MonitorStatus: Equatable {
    /// The strip's color. The words always change with it.
    enum Tone { case quiet, sound, reconnecting, notHeard }

    var tone: Tone
    var title: String
    var detail: String
}

/// Where a level sits on the room meter: 12 bars from -70 to -10 dBFS, so each sensitivity's threshold falls
/// between two bars and lit bars past the mark mean that the room is loud enough.
nonisolated enum MonitorLevelScale {
    static let bars = 12
    private static let quietest = -70.0
    private static let loudest = -10.0

    /// `0...1` along the meter.
    static func position(_ dBFS: Double) -> Double {
        min(max((dBFS - quietest) / (loudest - quietest), 0), 1)
    }

    static func litBars(_ level: Int) -> Int { Int((position(Double(level)) * Double(bars)).rounded(.up)) }

    static func isAboveLine(_ level: Int, _ sensitivity: MonitorSensitivity) -> Bool {
        Double(level) > sensitivity.thresholdDBFS
    }
}

/// The baby monitor's composed copy.
nonisolated extension TodayFormat {
    /// The parent's iPhone.
    func monitorStatus(_ condition: MonitorCondition, babyName: String, battery: MonitorBattery, muted: Bool)
        -> MonitorStatus
    {
        let tone: MonitorStatus.Tone =
            switch condition.trouble {
            case .reconnecting: .reconnecting
            case .notHeard: .notHeard
            case nil: condition == .live || condition == .listeningNow ? .sound : .quiet
            }
        let title = monitorTitle(condition, babyName: babyName)
        let detail =
            switch condition {
            case .quiet: withBattery(muted ? t("Quiet, muted") : t("Quiet"), battery)
            // The strip's word for it; "Muted" alone is the button.
            case .live: withBattery(muted ? t("monitor.sound.muted") : t("Playing live"), battery)
            // It plays through a mute.
            case .listeningNow: withBattery(t("Playing live"), battery)
            case .connecting: t("You can't hear the room yet")
            case .reconnecting: t("You can't hear the room right now")
            case .lost(let since): t("Since \(Self.clockTime(since)). Check the other iPhone")
            case .paused: t("Something else is using the sound")
            case .microphonePaused: t("Open BabyTabs on the other iPhone")
            case .ended(.stopped): t("It was stopped on the iPhone in the room")
            case .ended(.busy): t("Stop it there first")
            case .ended(.household): t("The household or baby it was monitoring is no longer on this iPhone.")
            }
        return MonitorStatus(tone: tone, title: title, detail: detail)
    }

    private func monitorTitle(_ condition: MonitorCondition, babyName: String) -> String {
        switch condition {
        case .quiet, .listeningNow: t("Listening to \(babyName)")
        case .live: t("Sound in \(babyName)'s room")
        case .connecting: t("Connecting to \(babyName)'s room")
        case .reconnecting: t("Reconnecting to \(babyName)'s room")
        case .lost: t("Lost contact with \(babyName)'s room")
        case .paused: t("Listening is paused")
        case .microphonePaused: t("The microphone in \(babyName)'s room is paused")
        case .ended(.busy): t("Another iPhone is already listening")
        case .ended: t("The baby monitor has ended")
        }
    }

    /// "Quiet, 84% battery in the room, charging"; without the battery while it is unknown.
    private func withBattery(_ words: String, _ battery: MonitorBattery) -> String {
        guard let percent = battery.percent else { return words }
        let room =
            battery.isCharging
            ? t("\(percent)% battery in the room, charging") : t("\(percent)% battery in the room")
        return "\(words), \(room)"
    }

    /// Under the parent sheet's title: "Connected, 84% battery in the room".
    func monitorConnection(_ condition: MonitorCondition, battery: MonitorBattery) -> String {
        let connection =
            switch condition {
            case .ended: t("Not connected")
            case .lost, .reconnecting: t("Trying to reconnect")
            case .connecting: t("Connecting")
            default: t("Connected")
            }
        return condition.isEnded ? connection : withBattery(connection, battery)
    }

    /// The headline of the parent sheet's card: the room when it can be heard, else the strip's title.
    func monitorHeadline(_ condition: MonitorCondition, babyName: String) -> String {
        switch condition {
        case .quiet: t("Quiet right now")
        case .live: t("Sound right now")
        // Everything plays, quiet or not.
        case .listeningNow: t("Playing live")
        default: monitorTitle(condition, babyName: babyName)
        }
    }

    func lastSound(_ at: Date, now: Date) -> String {
        now.timeIntervalSince(at) < 60 ? t("Last sound just now") : t("Last sound \(relativeTime(at, now: now))")
    }

    /// An iPhone in a room that the search found: "Ready, 84% battery".
    func stationReady(_ battery: MonitorBattery) -> String {
        battery.percent.map { t("Ready, \($0)% battery") } ?? t("Ready")
    }

    func monitorSensitivity(_ sensitivity: MonitorSensitivity) -> String {
        switch sensitivity {
        case .low: t("Loud sounds")
        case .medium: t("Normal")
        case .high: t("Small sounds")
        }
    }

    func stationBattery(_ battery: MonitorBattery) -> String {
        guard let percent = battery.percent else { return t("Plug in the charger") }
        return battery.isCharging ? t("\(percent)%, charging") : t("\(percent)%, not charging")
    }
}

extension TodayFormat {
    /// What this iPhone does; `nil` without a role.
    func monitorStatus(_ monitor: BabyMonitor) -> MonitorStatus? {
        if let parent = monitor.parent {
            monitorStatus(
                parent.condition, babyName: parent.station.babyName, battery: parent.station.battery,
                muted: parent.isMuted)
        } else {
            monitor.station.map(stationStatus)
        }
    }

    /// The iPhone in the room: whether someone listens, and its battery.
    private func stationStatus(_ station: BabyStation) -> MonitorStatus {
        let words =
            if station.isNetworkDenied {
                t("The other iPhone can't find it")
            } else if !station.isRunning {
                t("Starting")
            } else if station.isMicrophonePaused {
                t("The microphone is paused")
            } else {
                station.hasListener ? t("Your partner is connected") : t("Waiting for your partner's iPhone")
            }
        return MonitorStatus(
            tone: station.isNotHeard ? .notHeard : .quiet,
            title: t("This iPhone is listening in \(station.babyName)'s room"),
            detail: station.battery.percent.map { "\(words), \(t("\($0)% battery"))" } ?? words)
    }
}
