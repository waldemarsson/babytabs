import BabyTabsCore
import Foundation
import OSLog
import Observation
import UIKit

nonisolated enum MonitorTiming {
    /// Slightly under `MonitorMessage.heartbeatInterval`, so a one-second tick that comes a little early still sends.
    static let heartbeat = MonitorMessage.heartbeatInterval - 0.5
    /// A baby station lets go of a silent connection, as long as the parent waits before it alarms.
    static let silence = MonitorSession.alarmDelay
    /// Between attempts to get the microphone or speaker back from iOS.
    static let audioRetry: TimeInterval = 5

    private static let origin = ContinuousClock.now

    /// Seconds from a clock that keeps running while the iPhone sleeps.
    static func now() -> TimeInterval { origin.duration(to: .now) / .seconds(1) }
}

/// Never log a household, baby or caregiver here, nor anything derived from the household's key.
nonisolated enum MonitorLog {
    static let log = Logger(subsystem: "com.narvallabs.babytabs", category: "Monitor")
}

/// The baby monitor (SWF-155). Owned by `AppSession`, so it carries on when sheets close or the screen
/// locks. This iPhone is the baby station, the parent station, or neither; nothing restarts by itself
/// after a relaunch.
@Observable
final class BabyMonitor {
    /// Why a role didn't start, or ended by itself on the baby station.
    enum Problem {
        case microphoneDenied
        /// iOS gave no audio, e.g. during a call.
        case audioUnavailable
        /// The household or the baby is gone from this iPhone.
        case householdLeft
    }

    /// This iPhone listens to the room.
    private(set) var station: BabyStation?
    /// This iPhone plays the room; kept after it ends, to say why, until `stop`.
    private(set) var parent: ParentStation?
    /// Looking for baby stations to listen to.
    private(set) var finder: StationFinder?
    private(set) var problem: Problem?

    /// Neither a role nor a search, nor a session that ended and still has to say why.
    var isIdle: Bool { station == nil && parent == nil && finder == nil }
    /// The household or the baby left this iPhone during a session, until `stop`.
    var lostHousehold: Bool { problem == .householdLeft || parent?.state == .ended(.household) }

    @ObservationIgnored let notifier: MonitorNotifier
    @ObservationIgnored private let network: any MonitorNetwork
    @ObservationIgnored private let audio: any MonitorAudioBackend
    @ObservationIgnored private let noise: NoisePlayer
    @ObservationIgnored private let profile: LocalProfileStore
    @ObservationIgnored private let battery: () -> MonitorBattery
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let tickInterval: Duration?
    @ObservationIgnored private var household: Household?
    /// Runs while this iPhone has a role or searches.
    @ObservationIgnored private(set) var ticking: Task<Void, Never>?
    /// Tells a start that waited for a permission whether it is still wanted.
    @ObservationIgnored private var generation = 0

    /// `tickInterval` paces heartbeats and alarms; `nil` (unit tests) leaves `tick` to the caller.
    init(
        network: any MonitorNetwork, audio: any MonitorAudioBackend, notifications: (any NotificationCenterClient)?,
        noise: NoisePlayer, profile: LocalProfileStore, battery: @escaping () -> MonitorBattery = { deviceBattery() },
        now: @escaping () -> TimeInterval = MonitorTiming.now, tickInterval: Duration? = .seconds(1)
    ) {
        self.network = network
        self.audio = audio
        self.noise = noise
        self.profile = profile
        self.battery = battery
        self.now = now
        self.tickInterval = tickInterval
        notifier = MonitorNotifier(center: notifications, language: { profile.language.code })
    }

    // MARK: Roles

    /// Makes this iPhone the baby station for `babyId`. Stops Sounds and blocks it until `stop`. Searching
    /// goes on until the microphone is allowed, so a refusal leaves the role picker working.
    func startStation(babyId: UUID) async {
        generation += 1
        problem = nil
        let wanted = generation
        guard await audio.requestMicrophone() else {
            if wanted == generation { problem = .microphoneDenied }
            return
        }
        // The baby may have been deleted while iOS asked.
        guard wanted == generation, let household, let baby = household.babies.first(where: { $0.id == babyId })
        else { return }
        stop()
        noise.block()
        UIDevice.current.isBatteryMonitoringEnabled = true
        let station = BabyStation(
            baby: baby, network: network, audio: audio, key: MonitorKey(householdId: household.id), battery: battery,
            now: now)
        self.station = station
        station.start()
        startTicking()
    }

    /// Looks for the household's baby stations (`finder`), without listening to any.
    func startSearching() {
        stop()
        guard let household else { return }
        let finder = StationFinder(network: network, key: MonitorKey(householdId: household.id), now: now)
        self.finder = finder
        finder.start()
        startTicking()
    }

    /// Makes this iPhone the parent station of a station that `finder` found and that has answered.
    func listen(to station: StationFinder.Station) {
        guard let finder, let status = station.status, let link = finder.openLink(to: station) else { return }
        problem = nil
        let parent = ParentStation(
            status: status, finder: finder, audio: audio, notifier: notifier, profile: profile, now: now,
            onDucking: { [noise] in noise.isDucked = $0 })
        do {
            try parent.start(on: link)
        } catch {
            // The finder keeps the link, so the parent can try again.
            audio.stop()
            problem = .audioUnavailable
            return
        }
        finder.take(station)
        finder.stop()
        self.finder = nil
        self.parent = parent
    }

    /// Ends whatever this iPhone does, on purpose, and clears what it said.
    func stop() {
        generation += 1
        ticking?.cancel()
        ticking = nil
        problem = nil
        finder?.stop()
        finder = nil
        parent?.stop()
        parent = nil
        endStation()
    }

    /// The monitor's sheet closed: searching has no use without it, and a session that ended has been seen,
    /// unless losing the household is what closed it.
    func sheetClosed() {
        if finder != nil || parent?.isEnded == true && !lostHousehold { stop() }
    }

    private func endStation() {
        guard let station else { return }
        station.end()
        self.station = nil
        UIDevice.current.isBatteryMonitoringEnabled = false
        noise.unblock()
    }

    // MARK: Following the app

    /// The household as this iPhone has it now, `nil` when there is none. Leaving, deleting or switching
    /// it, or deleting the monitored baby, ends the session.
    func householdChanged(_ household: Household?) {
        let old = self.household
        self.household = household
        if let station {
            if let baby = household?.babies.first(where: { $0.id == station.babyId }), household?.id == old?.id {
                station.rename(baby.name)
            } else {
                endStation()
                problem = .householdLeft
            }
        }
        if let parent, household?.id != old?.id || household?.babies.contains(where: { $0.id == parent.babyId }) != true
        {
            parent.householdLeft()
        }
        if finder != nil, household?.id != old?.id { stop() }
    }

    /// Back in the foreground, where iOS may allow what it refused while locked.
    func becameActive() async {
        station?.becameActive()
        await parent?.becameActive()
    }

    func tick() {
        station?.tick()
        finder?.tick()
        parent?.tick()
    }

    private func startTicking() {
        guard let tickInterval else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: tickInterval)
                guard !Task.isCancelled, let self else { return }
                tick()
                // A role can end by itself.
                if station == nil, finder == nil, parent?.isEnded != false { return }
            }
        }
    }

    /// Unknown until `isBatteryMonitoringEnabled`, and always in the simulator.
    static func deviceBattery() -> MonitorBattery {
        let device = UIDevice.current
        return MonitorBattery(
            percent: Int((device.batteryLevel * 100).rounded()),
            isCharging: device.batteryState == .charging || device.batteryState == .full)
    }
}
