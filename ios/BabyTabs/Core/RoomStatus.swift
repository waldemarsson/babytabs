import BabyTabsCore
import Foundation

/// The Room button beside the bar (SWF-175): whether a sound or the monitor runs, the sound timer, and a dot
/// for trouble only.
nonisolated struct RoomStatus: Equatable {
    enum Trouble { case reconnecting, notHeard }

    var isLit: Bool
    /// The sound timer's seconds; `nil` without one.
    var remaining: Int?
    var trouble: Trouble?

    /// `condition` is this iPhone's as the parent station; `station` is how it does as the baby station.
    init(isPlaying: Bool, remaining: Int?, condition: MonitorCondition?, station: StationState?) {
        isLit = isPlaying || station != nil || (condition.map { $0 != .ended } ?? false)
        self.remaining = isPlaying ? remaining : nil
        trouble = condition?.trouble ?? (station == .notHeard ? .notHeard : nil)
    }

    enum StationState { case fine, notHeard }
}

extension RoomStatus {
    init(player: NoisePlayer, monitor: BabyMonitor) {
        self.init(
            isPlaying: player.isPlaying, remaining: player.remaining, condition: monitor.parent?.condition,
            station: monitor.station.map { $0.isMicrophonePaused || $0.isNetworkDenied ? .notHeard : .fine })
    }
}

nonisolated extension MonitorCondition {
    /// Connecting isn't trouble yet: it ends in contact or in reconnecting.
    var trouble: RoomStatus.Trouble? {
        switch self {
        case .reconnecting: .reconnecting
        case .ended, .lost, .paused, .microphonePaused: .notHeard
        case .connecting, .listeningNow, .live, .quiet: nil
        }
    }
}

extension TodayFormat {
    nonisolated func roomLabel(_ status: RoomStatus) -> String { status.remaining.map(soundTimeLeft) ?? t("Room") }

    /// VoiceOver's value for the Room button: what runs, in words.
    func roomValue(player: NoisePlayer, monitor: BabyMonitor) -> String {
        var parts: [String] = []
        if player.isPlaying {
            parts.append(soundStatus(player.settings.type, status: player.status, remaining: player.remaining))
        }
        if let parent = monitor.parent {
            parts.append(monitorStatus(parent.condition))
        } else if let station = monitor.station {
            parts.append(stationStatus(station))
        }
        return parts.joined(separator: ", ")
    }
}
