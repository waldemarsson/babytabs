import BabyTabsCore
import Foundation
import Observation
import os

/// The iPhone in the nursery (SWF-155): listens to the room and sends sound to the one parent that
/// listens, only once the room is loud enough or the parent asks. Anyone in the household may look at its
/// status.
@Observable
final class BabyStation {
    let babyId: UUID
    private(set) var babyName: String
    /// Findable and listening to the room; until then it is still starting.
    private(set) var isRunning = false
    /// Local Network is off for BabyTabs (or iOS is still asking), so no parent can find it.
    private(set) var isNetworkDenied = false
    /// iOS took the microphone, e.g. for a call.
    private(set) var isMicrophonePaused = false
    /// No sound can get out: the parent has to do something about this iPhone.
    var isNotHeard: Bool { isMicrophonePaused || isNetworkDenied }
    private(set) var hasListener = false
    private(set) var battery: MonitorBattery
    /// The room's level in dBFS.
    private(set) var level = MonitorSoundTrigger.silenceDBFS
    /// As set by the parent that listens.
    private(set) var sensitivity = MonitorSensitivity.medium
    /// Sound is on its way to the parent.
    private(set) var isSending = false

    private struct Client {
        let link: any MonitorLink
        var isReady = false
        var heardAt: TimeInterval
        /// Set once it has asked to listen and got the slot.
        var parentId: UUID?
    }

    /// The tap delivers about ten buffers a second; without any for this long the microphone has stalled.
    static let captureTimeout: TimeInterval = 3
    /// Without Local Network access iOS may never say no: the service just doesn't get registered.
    static let advertiseTimeout: TimeInterval = 10

    @ObservationIgnored private let network: any MonitorNetwork
    @ObservationIgnored private let audio: any MonitorAudioBackend
    @ObservationIgnored private let key: MonitorKey
    @ObservationIgnored private let readBattery: () -> MonitorBattery
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var advertiser: (any MonitorActivity)?
    @ObservationIgnored private var clients: [ObjectIdentifier: Client] = [:]
    @ObservationIgnored private var trigger = MonitorSoundTrigger(sensitivity: .medium)
    @ObservationIgnored private var outbox = MonitorAudioOutbox()
    @ObservationIgnored private var sendsLevels = false
    @ObservationIgnored private var advertisedAt: TimeInterval = 0
    @ObservationIgnored private var capturedAt: TimeInterval = 0
    @ObservationIgnored private var retryAt: TimeInterval = 0
    @ObservationIgnored private var beatAt: TimeInterval = 0
    @ObservationIgnored private var isEnded = false

    init(
        baby: Baby, network: any MonitorNetwork, audio: any MonitorAudioBackend, key: MonitorKey,
        battery: @escaping () -> MonitorBattery, now: @escaping () -> TimeInterval
    ) {
        babyId = baby.id
        babyName = baby.name
        self.network = network
        self.audio = audio
        self.key = key
        readBattery = battery
        self.battery = battery()
        self.now = now
    }

    func start() {
        audio.onCapture = { [weak self] in self?.captured($0) }
        advertisedAt = now()
        audio.onEvent = { [weak self] event in
            guard let self, isRunning else { return }
            switch event {
            case .interrupted: pauseMicrophone()
            case .mayResume: resumeMicrophone()
            }
        }
        advertise()
    }

    /// Tells everyone that this was on purpose, then closes.
    func end() {
        isEnded = true
        advertiser?.cancel()
        advertiser = nil
        for client in clients.values {
            if client.isReady { client.link.send(.stopped) }
            client.link.close()
        }
        clients = [:]
        hasListener = false
        isRunning = false
        audio.onCapture = { _ in }
        audio.onEvent = { _ in }
        audio.stop()
        MonitorLog.log.info("Station ended")
    }

    func rename(_ name: String) {
        guard name != babyName else { return }
        babyName = name
        broadcastStatus()
    }

    /// Once a second.
    func tick() {
        guard !isEnded else { return }
        let time = now()
        if advertiser == nil { advertise() }
        let battery = readBattery()
        if battery != self.battery {
            self.battery = battery
            broadcastStatus()
        }
        for (id, client) in clients where time - client.heardAt >= MonitorTiming.silence {
            client.link.close()
            forget(id)
        }
        if time - beatAt >= MonitorTiming.heartbeat {
            beatAt = time
            listener?.link.send(.heartbeat)
        }
        guard isRunning else {
            if time - advertisedAt >= Self.advertiseTimeout, !isNetworkDenied { isNetworkDenied = true }
            return
        }
        if !isMicrophonePaused, time - capturedAt >= Self.captureTimeout { pauseMicrophone() }
        if isMicrophonePaused, time >= retryAt { resumeMicrophone() }
    }

    /// BabyTabs came to the foreground, where iOS may allow what it refused while locked.
    func becameActive() {
        if isRunning, isMicrophonePaused { resumeMicrophone() }
    }

    // MARK: Microphone

    private func pauseMicrophone() {
        retryAt = now() + MonitorTiming.audioRetry
        guard !isMicrophonePaused else { return }
        isMicrophonePaused = true
        level = MonitorSoundTrigger.silenceDBFS
        isSending = false
        MonitorLog.log.info("Microphone paused")
        broadcastStatus()
    }

    private func resumeMicrophone() {
        do {
            try audio.startCapture()
        } catch {
            return pauseMicrophone()
        }
        capturedAt = now()
        // Audio from before the gap must not end up in the pre-roll.
        trigger = MonitorSoundTrigger(sensitivity: trigger.sensitivity, listenNow: trigger.listenNow)
        retryAt = now() + MonitorTiming.audioRetry
        // Reported as running only when sound arrives (`captured`).
    }

    private func captured(_ samples: [Float]) {
        guard isRunning else { return }
        capturedAt = now()
        if isMicrophonePaused {
            isMicrophonePaused = false
            MonitorLog.log.info("Microphone running")
            broadcastStatus()
        }
        let audio = trigger.process(samples)
        if level != trigger.levelDBFS { level = trigger.levelDBFS }
        let link = listener?.link
        let sends = link != nil && !audio.isEmpty
        if sends != isSending { isSending = sends }
        guard let link else { return }
        if sendsLevels { link.send(.level(level)) }
        if !audio.isEmpty { for message in outbox.add(audio) { link.send(message) } }
    }

    // MARK: Connections

    private func advertise() {
        advertiser = network.advertise(
            key: key,
            onReady: { [weak self] in
                guard let self, !isEnded else { return }
                isNetworkDenied = false
                MonitorLog.log.info("Station ready")
                guard !isRunning else { return }
                isRunning = true
                // Paused until the first sound arrives, so a refused microphone never looks like a quiet room.
                isMicrophonePaused = true
                resumeMicrophone()
            },
            onFailure: { [weak self] failure in
                guard let self, !isEnded else { return }
                switch failure {
                case .denied: isNetworkDenied = true
                case .failed:
                    // `tick` starts a new one; open links carry on.
                    advertiser?.cancel()
                    advertiser = nil
                }
            },
            onLink: { [weak self] in self?.accept($0) })
    }

    private func accept(_ link: any MonitorLink) {
        guard !isEnded else { return link.close() }
        let id = ObjectIdentifier(link)
        clients[id] = Client(link: link, heardAt: now())
        link.onEvent = { [weak self] in self?.handle($0, from: id) }
        link.start()
    }

    private var listener: Client? { clients.values.first { $0.parentId != nil } }

    private func handle(_ event: MonitorLinkEvent, from id: ObjectIdentifier) {
        guard let client = clients[id] else { return }
        clients[id]?.heardAt = now()
        switch event {
        case .ready:
            clients[id]?.isReady = true
            client.link.send(status)
        case .closed, .incompatible: forget(id)
        case .message(.listen(let parentId)): listen(id, parentId: parentId)
        case .message(let message):
            guard client.parentId != nil else { return }
            switch message {
            case .sensitivity(let sensitivity):
                self.sensitivity = sensitivity
                trigger.sensitivity = sensitivity
            case .listenNow(let isOn): trigger.listenNow = isOn
            case .levels(let isOn): sendsLevels = isOn
            case .audioReceived: for message in outbox.confirm() { client.link.send(message) }
            default: break
            }
        }
    }

    private func listen(_ id: ObjectIdentifier, parentId: UUID) {
        guard let client = clients[id] else { return }
        if let current = clients.first(where: { $0.value.parentId != nil }), current.key != id {
            guard current.value.parentId == parentId else {
                client.link.send(.busy)
                MonitorLog.log.info("Station busy: second listener refused")
                return
            }
            current.value.link.close()
            forget(current.key)
        }
        client.link.send(.heartbeat)
        guard client.parentId == nil else { return }
        clients[id]?.parentId = parentId
        hasListener = true
        outbox = MonitorAudioOutbox()
        MonitorLog.log.info("Station has a listener")
    }

    private func forget(_ id: ObjectIdentifier) {
        guard let client = clients.removeValue(forKey: id), client.parentId != nil else { return }
        hasListener = false
        sendsLevels = false
        trigger.listenNow = false
        MonitorLog.log.info("Listener left")
    }

    private var status: MonitorMessage {
        .status(
            MonitorStationStatus(
                babyId: babyId, babyName: babyName, battery: battery, isMicrophonePaused: isMicrophonePaused))
    }

    private func broadcastStatus() {
        for client in clients.values where client.isReady { client.link.send(status) }
    }
}
