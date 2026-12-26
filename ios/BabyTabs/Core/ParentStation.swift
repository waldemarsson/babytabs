import BabyTabsCore
import Foundation
import Observation
import os

/// The parent's iPhone (SWF-155): plays what the baby station sends, and alarms when it stops hearing
/// from it. Reconnects by itself to whichever station monitors the same baby, keeping a silent connection
/// meanwhile: the first of the two that is heard carries on.
@Observable
final class ParentStation {
    enum State: Equatable {
        case connecting, quiet, live, reconnecting, lost
        case ended(EndReason)
    }

    nonisolated enum EndReason {
        /// Someone stopped the baby station.
        case stopped
        /// Another parent was already listening.
        case busy
        /// The household or the baby is gone from this iPhone.
        case household
    }

    /// Below this volume an alarm may not wake anyone; an app can't raise it.
    static let lowVolume: Float = 0.3
    /// Longer than this between two ticks means that iOS held the app back, and messages may be waiting.
    static let lateTick: TimeInterval = 2
    /// How long a battery warning sounds.
    static let batteryAlarmLength: TimeInterval = 5

    /// The baby this session is about, whichever one Today shows.
    let babyId: UUID
    private(set) var state = State.connecting
    /// The station's latest name, battery and microphone state.
    private(set) var station: MonitorStationStatus
    /// The room's level in dBFS, only while `showsLevels`.
    private(set) var level: Int?
    /// When the room was last heard from. Set once, as contact is lost: messages come every 2 s, and following
    /// them would redraw Today as often.
    private(set) var lostSince = AppClock.now()
    /// When sound last opened the audio by itself.
    private(set) var lastSoundAt: Date?
    /// What the alarm is about, sounding or dismissed, for as long as the cause lasts.
    private(set) var alarm: MonitorSession.Alarm?
    private(set) var isAlarmSounding = false
    private(set) var isMuted = false
    private(set) var listenNow = false
    private(set) var showsLevels = false
    /// A call took this iPhone's audio: nothing can be heard until it ends.
    private(set) var isPaused = false
    private(set) var hasLowVolume = false
    /// Notifications are off, so a closed app can't alert.
    private(set) var isNotificationsDenied = false

    var sensitivity: MonitorSensitivity { profile.monitorSensitivity }
    /// While reconnecting: Local Network was turned off, or the station now runs another version.
    var isNetworkDenied: Bool { finder.isDenied }
    var needsUpdate: Bool { finder.stations.contains { $0.needsUpdate } }

    @ObservationIgnored private let finder: StationFinder
    @ObservationIgnored private let audio: any MonitorAudioBackend
    @ObservationIgnored private let notifier: MonitorNotifier
    @ObservationIgnored private let profile: LocalProfileStore
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let onDucking: (Bool) -> Void
    /// The connection to the station, `nil` once it has closed.
    @ObservationIgnored private var link: (any MonitorLink)?
    /// The station gave this iPhone the listening slot on the current link.
    @ObservationIgnored private var isAccepted = false
    /// A new connection that has asked for the listening slot; it becomes `link` when the station accepts.
    @ObservationIgnored private var candidate: Candidate?
    /// When it began to look for the station, until it is heard again.
    @ObservationIgnored private var lookingSince: TimeInterval?
    /// When `candidate` was last tried.
    @ObservationIgnored private var triedAt = -TimeInterval.infinity
    @ObservationIgnored private var tickedAt: TimeInterval
    @ObservationIgnored private var skippedLateTick = false
    @ObservationIgnored private var session: MonitorSession
    /// Time spent paused, which `session` must not count as silence.
    @ObservationIgnored private var pausedTime: TimeInterval = 0
    @ObservationIgnored private var pausedAt: TimeInterval = 0
    @ObservationIgnored private var heardAt: TimeInterval
    @ObservationIgnored private var beatAt: TimeInterval = 0
    @ObservationIgnored private var retryAt: TimeInterval = 0
    @ObservationIgnored private var batteryAlarmUntil: TimeInterval = 0
    @ObservationIgnored private var isDismissed = false
    @ObservationIgnored private var isDucking = false
    /// Stopped here or ended by others: nothing plays, reconnects or notifies any more.
    @ObservationIgnored private(set) var isEnded = false

    private struct Candidate {
        let link: any MonitorLink
        var status: MonitorStationStatus
    }

    init(
        status: MonitorStationStatus, finder: StationFinder, audio: any MonitorAudioBackend, notifier: MonitorNotifier,
        profile: LocalProfileStore, now: @escaping () -> TimeInterval, onDucking: @escaping (Bool) -> Void
    ) {
        babyId = status.babyId
        station = status
        self.finder = finder
        self.audio = audio
        self.notifier = notifier
        self.profile = profile
        self.now = now
        self.onDucking = onDucking
        session = MonitorSession(at: now())
        heardAt = now()
        tickedAt = now()
    }

    /// Throws when iOS gives no audio, e.g. during a call; nothing has started then.
    func start(on link: any MonitorLink) throws {
        try audio.startPlayback()
        audio.onEvent = { [weak self] event in
            switch event {
            case .interrupted: self?.pause()
            case .mayResume: self?.resume()
            }
        }
        finder.onChange = { [weak self] in self?.reconnect() }
        notifier.clearAll()
        notifier.contact(at: now())
        self.link = link
        heardAt = now()
        listen(on: link)
        refresh()
        Task { isNotificationsDenied = !(await notifier.requestAuthorization()) }
    }

    /// The parent stops listening, on purpose.
    func stop() {
        guard !isEnded else { return }
        close()
        notifier.clearAll()
        MonitorLog.log.info("Parent stopped")
    }

    /// The household or the baby left this iPhone.
    func householdLeft() { end(.household) }

    // MARK: Controls

    /// Silences sound-triggered audio, never an alarm.
    func setMuted(_ muted: Bool) {
        isMuted = muted
        session.isMuted = muted
        refresh()
    }

    func setListenNow(_ isOn: Bool) {
        listenNow = isOn
        session.listenNow = isOn
        send(.listenNow(isOn))
        refresh()
    }

    /// Remembered on this iPhone.
    func setSensitivity(_ sensitivity: MonitorSensitivity) {
        profile.setMonitorSensitivity(sensitivity)
        send(.sensitivity(sensitivity))
    }

    /// On only while the level is on screen: it costs both iPhones battery.
    func setShowsLevels(_ isOn: Bool) {
        showsLevels = isOn
        if !isOn { level = nil }
        send(.levels(isOn))
    }

    /// To the new connection as well: it asked with the settings of that moment.
    private func send(_ message: MonitorMessage) {
        link?.send(message)
        candidate?.link.send(message)
    }

    /// Silences the current alarm; its cause stays visible, and a new cause sounds again.
    func dismissAlarm() {
        isDismissed = true
        batteryAlarmUntil = 0
        notifier.clearAlarm()
        refresh()
    }

    // MARK: Time

    /// Once a second.
    func tick() {
        guard !isEnded else { return }
        let time = now()
        if isPaused, time >= retryAt { resume() }
        let lowVolume = audio.outputVolume < Self.lowVolume
        if lowVolume != hasLowVolume { hasLowVolume = lowVolume }
        if time - beatAt >= MonitorTiming.heartbeat {
            beatAt = time
            link?.send(.heartbeat)
        }
        let isLate = time - tickedAt > Self.lateTick
        tickedAt = time
        skippedLateTick = isLate && !skippedLateTick
        // Whatever arrived meanwhile is read before the next tick, which decides.
        if skippedLateTick { return }
        if link == nil || time - heardAt >= MonitorSession.reconnectDelay { look() }
        session.tick(at: sessionTime)
        refresh()
    }

    func becameActive() async {
        if isPaused { resume() }
        isNotificationsDenied = !(await notifier.isAuthorized())
    }

    private var sessionTime: TimeInterval { (isPaused ? pausedAt : now()) - pausedTime }

    // MARK: Audio interruptions

    /// Nothing can be heard now, so the backup is left to fire if this lasts.
    private func pause() {
        guard !isEnded else { return }
        let time = now()
        retryAt = time + (isPaused ? MonitorTiming.audioRetry : 0)
        guard !isPaused else { return }
        pausedAt = time
        isPaused = true
        MonitorLog.log.info("Playback paused")
        refresh()
    }

    private func resume() {
        guard !isEnded, isPaused else { return }
        do {
            try audio.startPlayback()
        } catch {
            return pause()
        }
        pausedTime += now() - pausedAt
        isPaused = false
        notifier.cancelBackup()
        // Until the station is heard again, this covers an app that ends right here. The connection alarm
        // has already told the parent.
        if alarm != .connectionLost { notifier.contact(at: now()) }
        MonitorLog.log.info("Playback resumed")
        refresh()
    }

    // MARK: Connection

    private func listen(on link: any MonitorLink) {
        let id = ObjectIdentifier(link)
        link.onEvent = { [weak self] in self?.handle($0, from: id) }
        link.send(.listen(profile.monitorParentId))
        link.send(.sensitivity(sensitivity))
        link.send(.listenNow(listenNow))
        link.send(.levels(showsLevels))
    }

    /// Looks for the station until it is heard again. A connection that is still open stays.
    private func look() {
        let time = now()
        if lookingSince == nil {
            lookingSince = time
            MonitorLog.log.notice(
                "Looking for the station: connection \(self.link == nil ? "closed" : "silent", privacy: .public), \(time - self.heardAt, format: .fixed(precision: 1), privacy: .public) s since last contact"
            )
        }
        if candidate != nil {
            guard time - triedAt >= MonitorSession.reconnectDelay else { return }
            // It answered a moment ago and went silent too.
            dropCandidate()
        }
        finder.start()
        finder.tick()
        reconnect()
    }

    /// Asks the first station that monitors this baby for the listening slot, a while after the last attempt.
    private func reconnect() {
        guard !isEnded, lookingSince != nil, candidate == nil, now() >= triedAt + StationFinder.retryDelay,
            let match = finder.stations.first(where: { $0.status?.babyId == babyId }), let status = match.status,
            let link = finder.take(match)
        else { return }
        finder.stop()
        triedAt = now()
        candidate = Candidate(link: link, status: status)
        MonitorLog.log.info("Reconnecting")
        listen(on: link)
    }

    private func dropCandidate() {
        candidate?.link.close()
        candidate = nil
    }

    private func isCandidate(_ id: ObjectIdentifier) -> Bool { candidate.map { ObjectIdentifier($0.link) } == id }

    private func handle(_ event: MonitorLinkEvent, from id: ObjectIdentifier) {
        guard !isEnded else { return }
        switch event {
        case .ready: break
        case .closed, .incompatible: closed(id)
        case .message(let message): receive(message, from: id)
        }
        refresh()
    }

    private func closed(_ id: ObjectIdentifier) {
        if isCandidate(id) {
            dropCandidate()
        } else {
            link?.close()
            link = nil
            isAccepted = false
        }
        // The station closes the old connection when it accepts the new one, which is then still to be heard.
        if candidate == nil { look() }
    }

    private func receive(_ message: MonitorMessage, from id: ObjectIdentifier) {
        switch message {
        case .busy:
            _ = session.receive(.busy, at: sessionTime)
            // While reconnecting the slot may come free again; try after a moment.
            if session.state != .ended(.busy) { closed(id) }
            return
        case .stopped:
            _ = session.receive(.stopped, at: sessionTime)
            return
        case .status(let status):
            if isCandidate(id) { candidate?.status = status } else { station = status }
        case .heartbeat where isCandidate(id) || !isAccepted: accept(id)
        default: break
        }
        // What a station says to anyone who looks proves nothing about listening.
        guard isAccepted, !isCandidate(id) else { return }
        contact()
        hear(message)
        switch message {
        case .audio(let samples):
            link?.send(.audioReceived)
            if state != .live {
                if !listenNow { lastSoundAt = AppClock.now() }
                MonitorLog.log.info("Audio arriving")
            }
            if session.playsAudio, !isPaused { audio.play(samples) }
        case .level(let level): self.level = level
        default: break
        }
    }

    /// The station gave this iPhone the listening slot on this connection.
    private func accept(_ id: ObjectIdentifier) {
        if let candidate, isCandidate(id) {
            link?.close()
            link = candidate.link
            station = candidate.status
            self.candidate = nil
        }
        isAccepted = true
        MonitorLog.log.info("Listening")
        hear(.status(station))
    }

    /// The station was heard on `link`, so nothing else is needed.
    private func contact() {
        let time = now()
        if let lookingSince {
            MonitorLog.log.notice(
                "In contact again: looked for \(time - lookingSince, format: .fixed(precision: 1), privacy: .public) s, \(time - self.heardAt, format: .fixed(precision: 1), privacy: .public) s since last contact"
            )
            self.lookingSince = nil
            dropCandidate()
            finder.stop()
        }
        heardAt = time
        if !isPaused { notifier.contact(at: time) }
    }

    private func hear(_ message: MonitorMessage) {
        guard let warning = session.receive(message, at: sessionTime) else { return }
        batteryAlarmUntil = now() + Self.batteryAlarmLength
        notifier.battery(percent: station.battery.percent ?? warning.rawValue, babyName: station.babyName)
        MonitorLog.log.info("Battery alarm at \(warning.rawValue, privacy: .public)%")
    }

    // MARK: State

    /// Makes what is shown, played and notified follow the session.
    private func refresh() {
        guard !isEnded else { return }
        switch session.state {
        case .ended(.stopped): return end(.stopped)
        case .ended(.busy): return end(.busy)
        case .connecting: set(.connecting)
        case .quiet: set(.quiet)
        case .live: set(.live)
        case .reconnecting: set(.reconnecting)
        case .lost: set(.lost)
        }
        if session.alarm != alarm {
            alarm = session.alarm
            isDismissed = false
            if let alarm {
                // From here this app does the telling; the backup would only repeat it.
                if alarm == .connectionLost { notifier.cancelBackup() }
                notifier.alarm(alarm, babyName: station.babyName)
            } else {
                notifier.clearAlarm()
            }
        }
        let sounds = !isPaused && (alarm != nil && !isDismissed || now() < batteryAlarmUntil)
        if sounds != isAlarmSounding {
            isAlarmSounding = sounds
            audio.setAlarm(sounds)
            MonitorLog.log.info("Alarm \(sounds ? "sounding" : "silent", privacy: .public)")
        }
        let ducks = sounds || !isPaused && state == .live && session.playsAudio
        if ducks != isDucking {
            isDucking = ducks
            audio.setDucking(ducks)
            onDucking(ducks)
        }
    }

    private func set(_ new: State) {
        guard new != state else { return }
        if new == .lost { lostSince = AppClock.now().addingTimeInterval(heardAt - now()) }
        state = new
        // It says nothing about the room any more.
        if new == .reconnecting || new == .lost { level = nil }
        MonitorLog.log.info("Parent state: \(String(describing: new), privacy: .public)")
    }

    private func end(_ reason: EndReason) {
        guard !isEnded else { return }
        close()
        set(.ended(reason))
        notifier.clearAll()
        // Busy is the answer to a tap a moment ago; the rest may come in the middle of the night.
        if reason != .busy { notifier.ended(byHousehold: reason == .household) }
    }

    private func close() {
        isEnded = true
        link?.close()
        link = nil
        dropCandidate()
        finder.stop()
        finder.onChange = {}
        audio.onEvent = { _ in }
        audio.stop()
        alarm = nil
        isAlarmSounding = false
        level = nil
        if isDucking { onDucking(false) }
        isDucking = false
    }
}
