import BabyTabsCore
import Foundation

/// The one thing to say about a parent station, the most urgent first (SWF-156). The sheet, Today's banner
/// and the sleep drawer's row all read it, so they never disagree.
nonisolated enum MonitorCondition: Equatable {
    case ended, lost
    /// This iPhone's audio was taken, e.g. by a call.
    case paused
    /// Contact has been gone for a moment, too short for the alarm; the room isn't heard.
    case reconnecting
    case connecting, microphonePaused, listeningNow, live, quiet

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
        case .ended: .ended
        case .lost: .lost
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

    static func isAboveTrigger(_ level: Int, _ sensitivity: MonitorSensitivity) -> Bool {
        Double(level) > sensitivity.thresholdDBFS
    }
}

/// The baby monitor's composed copy.
nonisolated extension TodayFormat {
    func nurseryBattery(_ battery: MonitorBattery) -> String? {
        battery.percent.map { battery.isCharging ? t("Nursery \($0)%, charging") : t("Nursery \($0)%") }
    }

    /// Under "Parent station": the connection and the nursery's battery.
    func monitorConnection(_ condition: MonitorCondition, battery: MonitorBattery) -> String {
        let connection =
            switch condition {
            case .ended: t("Not connected")
            case .lost, .reconnecting: t("Trying to reconnect")
            case .connecting: t("Connecting")
            default: t("Connected")
            }
        guard condition != .ended, let percent = battery.percent else { return connection }
        let level = battery.isCharging ? t("nursery battery \(percent)%, charging") : t("nursery battery \(percent)%")
        return "\(connection) · \(level)"
    }

    /// The headline of the sheet's status card.
    func monitorHeadline(_ condition: MonitorCondition) -> String {
        switch condition {
        case .quiet: t("Quiet · Waiting for sound")
        case .live: t("Live · Sound in the room")
        case .listeningNow: t("Live · Listening now")
        default: monitorStatus(condition)
        }
    }

    /// The same in a word or two where space allows, for the banner.
    func monitorStatus(_ condition: MonitorCondition) -> String {
        switch condition {
        case .ended: t("The baby monitor has ended")
        case .lost: t("No contact with the baby station")
        case .reconnecting: t("Trying to reconnect")
        case .paused: t("Paused while something else uses the sound")
        case .connecting: t("Connecting")
        case .microphonePaused: t("The nursery microphone is paused")
        case .listeningNow: t("Listening now")
        case .live: t("Sound in the room")
        case .quiet: t("Quiet")
        }
    }

    /// Today's banner: "Quiet · Nursery 84% · Auto-alerts on sound".
    func monitorBanner(_ condition: MonitorCondition, battery: MonitorBattery, muted: Bool) -> String {
        var parts = [monitorStatus(condition)]
        if let battery = nurseryBattery(battery) { parts.append(battery) }
        if muted {
            parts.append(t("Alerts muted"))
        } else if condition == .quiet {
            parts.append(t("Auto-alerts on sound"))
        }
        return parts.joined(separator: " · ")
    }

    /// The banner's pill; `nil` when the words say it all.
    func monitorPill(_ condition: MonitorCondition, muted: Bool) -> String? {
        switch condition {
        case .lost: t("Lost")
        case .paused, .microphonePaused: t("Paused")
        case .reconnecting, .connecting, .ended: nil
        case .listeningNow: t("Live")
        case .live, .quiet: muted ? t("Muted") : condition == .live ? t("Live") : t("On")
        }
    }

    func monitorEndTitle(_ reason: ParentStation.EndReason) -> String {
        if case .busy = reason { t("The baby station is in use") } else { t("The baby monitor has ended") }
    }

    func monitorEndReason(_ reason: ParentStation.EndReason) -> String {
        switch reason {
        case .stopped: t("The baby station was turned off.")
        case .busy: t("Another iPhone is already listening. Stop it there first.")
        case .household: t("The household or baby it was monitoring is no longer on this iPhone.")
        }
    }

    func lastTrigger(_ at: Date, now: Date) -> String {
        now.timeIntervalSince(at) < 60 ? t("Last trigger just now") : t("Last trigger \(relativeTime(at, now: now))")
    }

    /// A station the role picker found: "Freja's room ready · 84% battery".
    func stationReady(_ status: MonitorStationStatus) -> String {
        let room = t("\(status.babyName)'s room ready")
        return status.battery.percent.map { "\(room) · \(t("\($0)% battery"))" } ?? room
    }

    func monitorSensitivity(_ sensitivity: MonitorSensitivity) -> String {
        switch sensitivity {
        case .low: t("Low")
        case .medium: t("Medium")
        case .high: t("High")
        }
    }

    /// The baby station's room card: "Quiet · Medium sensitivity".
    func stationRoom(isLoud: Bool, sensitivity: MonitorSensitivity) -> String {
        let level =
            switch sensitivity {
            case .low: t("Low sensitivity")
            case .medium: t("Medium sensitivity")
            case .high: t("High sensitivity")
            }
        return "\(isLoud ? t("Sound") : t("Quiet")) · \(level)"
    }

    func stationBattery(_ battery: MonitorBattery) -> String {
        guard let percent = battery.percent else { return t("Plug in for overnight") }
        return "\(percent)% · \(battery.isCharging ? t("Charging") : t("Plug in for overnight"))"
    }
}

extension TodayFormat {
    /// What the baby station is doing, for the banner and the sleep drawer: its listener and this iPhone's battery.
    func stationStatus(_ station: BabyStation) -> String {
        let status =
            if station.isNetworkDenied {
                t("The other iPhone can't find it")
            } else if !station.isRunning {
                t("Starting")
            } else if station.isMicrophonePaused {
                t("The microphone is paused")
            } else {
                station.hasListener ? t("Parent connected") : t("Waiting for the parent station")
            }
        return station.battery.percent.map { "\(status) · \($0)%" } ?? status
    }
}
