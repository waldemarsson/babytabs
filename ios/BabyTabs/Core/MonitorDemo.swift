#if DEBUG
import BabyTabsCore
import Foundation
import Network

/// The other iPhone, played by this one, for UI tests and screenshots (SWF-156): no Bonjour, microphone or
/// speaker. `-babytabs-monitor-demo <scenario>`, `quiet` without it.
enum MonitorDemo: String {
    /// A station in a quiet room.
    case quiet
    /// Sound arrives all the time.
    case live
    /// It answers once and is never heard from again.
    case lost
    /// Someone turns it off a few seconds after the parent connects.
    case stopped
    case busy
    /// It runs another version of BabyTabs.
    case update
    /// Its microphone is paused.
    case paused
    case lowBattery, lowVolume
    /// No station.
    case none
    /// Local Network is off.
    case denied

    static var current: MonitorDemo {
        MonitorLaunch.value("-babytabs-monitor-demo").flatMap(MonitorDemo.init) ?? .quiet
    }
}

/// Answers for the household's selected baby, and as a parent that listens when this iPhone is the station.
final class DemoMonitorNetwork: MonitorNetwork {
    private final class Activity: MonitorActivity {
        func cancel() {}
    }

    private let scenario: MonitorDemo
    private let baby: () -> Baby?
    private var hasListener = false
    private var beats = 0

    init(scenario: MonitorDemo, baby: @escaping () -> Baby?) {
        self.scenario = scenario
        self.baby = baby
    }

    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity {
        Task {
            if scenario == .denied { return onFailure(.denied) }
            onReady()
            guard scenario != .none else { return }
            onLink(
                DemoMonitorLink(greeting: [.listen(UUID()), .sensitivity(.medium)]) { $0 == .heartbeat ? [$0] : [] })
        }
        return Activity()
    }

    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity {
        Task {
            switch scenario {
            case .denied: onFailure(.denied)
            case .none: break
            default: onChange([.hostPort(host: "127.0.0.1", port: 1)])
            }
        }
        return Activity()
    }

    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink {
        guard let baby = baby(), !hasListener || scenario != .lost else {
            return DemoMonitorLink(greeting: []) { _ in [] }
        }
        let status = MonitorStationStatus(
            babyId: baby.id, babyName: baby.name,
            battery: MonitorBattery(percent: scenario == .lowBattery ? 14 : 84, isCharging: false),
            isMicrophonePaused: scenario == .paused)
        return DemoMonitorLink(greeting: [.status(status)], isIncompatible: scenario == .update) {
            [weak self] message in
            self?.answer(message) ?? []
        }
    }

    private func answer(_ message: MonitorMessage) -> [MonitorMessage] {
        // Not even when the sheet opens and asks for levels: any answer is contact.
        if scenario == .lost, hasListener { return [] }
        switch message {
        case .listen:
            hasListener = true
            return scenario == .busy ? [.busy] : [.heartbeat]
        case .heartbeat where scenario == .stopped && hasListener:
            beats += 1
            return beats < 4 ? [.heartbeat] : [.stopped]
        case .heartbeat: return [.heartbeat]
        case .levels(true): return [.level(scenario == .live ? -24 : -56)]
        case .listenNow(true): return [.audio([0])]
        // Confirming a piece of sound brings the next, so it never goes quiet.
        case .audioReceived: return [.audio([0])]
        case .sensitivity where scenario == .live: return [.audio([0])]
        default: return []
        }
    }
}

private final class DemoMonitorLink: MonitorLink {
    var onEvent: (MonitorLinkEvent) -> Void = { _ in }
    private let greeting: [MonitorMessage]
    private let isIncompatible: Bool
    private let answer: (MonitorMessage) -> [MonitorMessage]
    private var isClosed = false

    init(
        greeting: [MonitorMessage], isIncompatible: Bool = false,
        answer: @escaping (MonitorMessage) -> [MonitorMessage]
    ) {
        self.greeting = greeting
        self.isIncompatible = isIncompatible
        self.answer = answer
    }

    func start() {
        Task {
            if isIncompatible { return onEvent(.incompatible) }
            onEvent(.ready)
            deliver(greeting)
        }
    }

    func send(_ message: MonitorMessage) {
        let answers = answer(message)
        guard !isClosed, !answers.isEmpty else { return }
        Task {
            // Slow enough for the app to be idle in between.
            if answers == [.audio([0])] { try? await Task.sleep(for: .milliseconds(500)) }
            deliver(answers)
        }
    }

    func close() {
        isClosed = true
        onEvent = { _ in }
    }

    private func deliver(_ messages: [MonitorMessage]) {
        for message in messages where !isClosed { onEvent(.message(message)) }
    }
}

/// Hears a steady, quiet room and plays nothing.
final class DemoMonitorAudio: MonitorAudioBackend {
    var onEvent: (MonitorAudioEvent) -> Void = { _ in }
    var onCapture: ([Float]) -> Void = { _ in }
    let outputVolume: Float
    private var capture: Task<Void, Never>?

    init(scenario: MonitorDemo) { outputVolume = scenario == .lowVolume ? 0.2 : 0.8 }

    func requestMicrophone() async -> Bool { MonitorLaunch.value("-babytabs-monitor-microphone") != "denied" }

    func startCapture() throws {
        capture?.cancel()
        capture = Task { [weak self] in
            while !Task.isCancelled {
                self?.onCapture([Float](repeating: 0.0016, count: MonitorSoundTrigger.sampleRate / 10))
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func startPlayback() throws {}
    func play(_ samples: [Int16]) {}
    func setAlarm(_ isOn: Bool) {}
    func setDucking(_ isOn: Bool) {}

    func stop() {
        capture?.cancel()
        capture = nil
    }
}
#endif
