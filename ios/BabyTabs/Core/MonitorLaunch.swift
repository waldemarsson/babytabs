#if DEBUG
import BabyTabsCore
import Foundation
import Network

/// Debug-only launch arguments that run the baby monitor without screens or a microphone, e.g. between two
/// simulators whose stores hold the same household (SWF-155):
/// - `-babytabs-monitor baby|parent` starts that role; the parent listens to the first station it finds.
/// - `-babytabs-monitor-battery <0...100>` is this iPhone's battery (simulators report none).
/// - `-babytabs-monitor-port <port>` meets on 127.0.0.1 instead of over Bonjour, which macOS withholds from
///   simulator apps until someone at the Mac allows Local Network access.
enum MonitorLaunch {
    /// Launch runs its start twice (`AppLaunch.start`); the role starts once.
    fileprivate static var hasStarted = false

    static var isRequested: Bool { value("-babytabs-monitor") != nil }

    static var battery: MonitorBattery? {
        value("-babytabs-monitor-battery").flatMap(Int.init).map { MonitorBattery(percent: $0, isCharging: false) }
    }

    static var network: (any MonitorNetwork)? {
        value("-babytabs-monitor-port").flatMap(NWEndpoint.Port.init).map(FixedPortMonitorNetwork.init)
    }

    static func value(_ name: String, in arguments: [String] = ProcessInfo.processInfo.arguments) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

extension BabyMonitor {
    func startFromLaunchArguments(_ arguments: [String], babyId: UUID?) async {
        guard MonitorLaunch.isRequested, !MonitorLaunch.hasStarted else { return }
        MonitorLaunch.hasStarted = true
        switch MonitorLaunch.value("-babytabs-monitor", in: arguments) {
        case "baby":
            if let babyId { await startStation(babyId: babyId) }
        case "parent":
            startSearching()
            // Long enough to see that the look alone brought the name and battery.
            while parent == nil, let finder {
                try? await Task.sleep(for: .seconds(2))
                if let station = finder.stations.first(where: { $0.status != nil }) { listen(to: station) }
            }
        default: break
        }
    }
}

/// The real connection on a port both simulators know. The station always counts as found, so finding out
/// whether it is there is up to the look.
private final class FixedPortMonitorNetwork: MonitorNetwork {
    private final class Browsing: MonitorActivity {
        func cancel() {}
    }

    private let endpoint: NWEndpoint

    init(port: NWEndpoint.Port) { endpoint = .hostPort(host: "127.0.0.1", port: port) }

    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity {
        let parameters = BonjourMonitorNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = endpoint
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return Browsing() }
        return ListenerActivity(listener, onReady: { _ in onReady() }, onFailure: onFailure, onLink: onLink)
    }

    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity {
        Task { onChange([endpoint]) }
        return Browsing()
    }

    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink {
        TLSMonitorLink(NWConnection(to: endpoint, using: BonjourMonitorNetwork.parameters(key: key)))
    }
}

/// A nursery made of numbers: 10 s of quiet, then 3 s of a loud tone, over and over. Playback is real.
final class SyntheticMonitorAudioBackend: MonitorAudioBackend {
    var onEvent: (MonitorAudioEvent) -> Void {
        get { playback.onEvent }
        set { playback.onEvent = newValue }
    }
    var onCapture: ([Float]) -> Void = { _ in }
    var outputVolume: Float { playback.outputVolume }

    private let playback: AVMonitorAudioBackend
    private var capture: Task<Void, Never>?

    init(playback: AVMonitorAudioBackend) { self.playback = playback }

    func requestMicrophone() async -> Bool { true }

    func startCapture() throws {
        capture?.cancel()
        capture = Task { [weak self] in
            let count = MonitorSoundTrigger.sampleRate / 10
            var buffer = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self else { return }
                let isLoud = buffer % 130 >= 100
                onCapture((0..<count).map { isLoud ? 0.3 * sin(Float($0) * 2 * .pi * 440 / 16_000) : 0 })
                buffer += 1
            }
        }
    }

    func startPlayback() throws { try playback.startPlayback() }
    func play(_ samples: [Int16]) { playback.play(samples) }
    func setAlarm(_ isOn: Bool) { playback.setAlarm(isOn) }
    func setDucking(_ isOn: Bool) { playback.setDucking(isOn) }

    func stop() {
        capture?.cancel()
        capture = nil
        playback.stop()
    }
}
#endif
