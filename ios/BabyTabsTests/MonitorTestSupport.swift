import AVFoundation
import BabyTabsCore
import Foundation
import Network
import Testing

@testable import BabyTabs

/// Records what the monitor asks of the microphone and speaker; tests feed it room sound.
final class FakeMonitorAudio: MonitorAudioBackend {
    enum Role { case capture, playback }

    var onEvent: (MonitorAudioEvent) -> Void = { _ in }
    var onCapture: ([Float]) -> Void = { _ in }
    var outputVolume: Float = 0.8
    var microphoneAllowed = true
    /// Makes starts throw, like iOS during a call.
    var refuses = false
    private(set) var role: Role?
    private(set) var starts = 0
    private(set) var played: [[Int16]] = []
    private(set) var isAlarming = false
    private(set) var isDucking = false

    struct Refused: Error {}

    func requestMicrophone() async -> Bool { microphoneAllowed }
    func startCapture() throws { try start(.capture) }
    func startPlayback() throws { try start(.playback) }
    func play(_ samples: [Int16]) { played.append(samples) }
    func setAlarm(_ isOn: Bool) { isAlarming = isOn }
    func setDucking(_ isOn: Bool) { isDucking = isOn }

    func stop() {
        role = nil
        isAlarming = false
        isDucking = false
    }

    private func start(_ role: Role) throws {
        if refuses { throw Refused() }
        self.role = role
        starts += 1
    }

    /// Room sound in 100 ms buffers, as the microphone delivers it.
    func hear(_ amplitude: Float, seconds: Double) {
        for _ in 0..<Int((seconds * 10).rounded()) {
            onCapture((0..<1_600).map { amplitude * sin(Float($0) * 2 * .pi * 440 / 16_000) })
        }
    }
}

final class FakeMonitorLink: MonitorLink {
    var onEvent: (MonitorLinkEvent) -> Void = { _ in }
    private(set) var sent: [MonitorMessage] = []
    private(set) var isClosed = false

    func start() {}
    func send(_ message: MonitorMessage) { if !isClosed { sent.append(message) } }
    func close() {
        isClosed = true
        onEvent = { _ in }
    }

    func clearSent() { sent = [] }
    func receive(_ messages: MonitorMessage...) { for message in messages { onEvent(.message(message)) } }
}

/// Bonjour and connections without a network: tests decide what is found and who answers.
final class FakeMonitorNetwork: MonitorNetwork {
    final class Activity: MonitorActivity {
        private(set) var isCancelled = false
        func cancel() { isCancelled = true }
    }

    private(set) var links: [FakeMonitorLink] = []
    private(set) var advertisers: [Activity] = []
    private(set) var browsers: [Activity] = []
    private(set) var onReady: () -> Void = {}
    private(set) var onAdvertiseFailure: (MonitorActivityFailure) -> Void = { _ in }
    private(set) var onLink: (any MonitorLink) -> Void = { _ in }
    private(set) var onBrowse: ([NWEndpoint]) -> Void = { _ in }
    private(set) var onBrowseFailure: (MonitorActivityFailure) -> Void = { _ in }

    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity {
        (self.onReady, onAdvertiseFailure, self.onLink) = (onReady, onFailure, onLink)
        let activity = Activity()
        advertisers.append(activity)
        return activity
    }

    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity {
        (onBrowse, onBrowseFailure) = (onChange, onFailure)
        let activity = Activity()
        browsers.append(activity)
        return activity
    }

    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink {
        let link = FakeMonitorLink()
        links.append(link)
        return link
    }

    static func endpoint(_ name: String) -> NWEndpoint {
        .service(name: name, type: BonjourMonitorNetwork.serviceType, domain: "local.", interface: nil)
    }
}

/// The app's real listener, TLS and messages over 127.0.0.1; only Bonjour is replaced.
final class LoopbackMonitorNetwork: MonitorNetwork {
    private(set) var port: NWEndpoint.Port?
    private var watchers: [([NWEndpoint]) -> Void] = []

    func advertise(
        key: MonitorKey, onReady: @escaping @MainActor () -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void,
        onLink: @escaping @MainActor (any MonitorLink) -> Void
    ) -> any MonitorActivity {
        let parameters = BonjourMonitorNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try! NWListener(using: parameters)
        return ListenerActivity(
            listener,
            onReady: { [weak self] port in
                self?.port = port
                onReady()
                self?.announce()
            }, onFailure: onFailure, onLink: onLink)
    }

    func browse(
        key: MonitorKey, onChange: @escaping @MainActor ([NWEndpoint]) -> Void,
        onFailure: @escaping @MainActor (MonitorActivityFailure) -> Void
    ) -> any MonitorActivity {
        watchers.append(onChange)
        Task { announce() }
        return FakeMonitorNetwork.Activity()
    }

    func connect(to endpoint: NWEndpoint, key: MonitorKey) -> any MonitorLink {
        TLSMonitorLink(NWConnection(to: endpoint, using: BonjourMonitorNetwork.parameters(key: key)))
    }

    var endpoint: NWEndpoint? { port.map { .hostPort(host: "127.0.0.1", port: $0) } }

    private func announce() {
        guard let endpoint else { return }
        for watcher in watchers { watcher([endpoint]) }
    }
}

/// A link plus everything it reported, for the tests' side of a connection.
@MainActor
final class RecordingLink {
    let link: any MonitorLink
    private(set) var events: [MonitorLinkEvent] = []
    /// Confirms audio like the parent does.
    var confirmsAudio = true

    init(_ link: any MonitorLink) {
        self.link = link
        link.onEvent = { [weak self] event in
            self?.events.append(event)
            if case .message(.audio) = event, self?.confirmsAudio == true { link.send(.audioReceived) }
        }
        link.start()
    }

    var messages: [MonitorMessage] {
        events.compactMap { if case .message(let message) = $0 { message } else { nil } }
    }
    var audioCount: Int { messages.filter { if case .audio = $0 { true } else { false } }.count }
    var levelCount: Int { messages.filter { if case .level = $0 { true } else { false } }.count }
    var statuses: [MonitorStationStatus] {
        messages.compactMap { if case .status(let status) = $0 { status } else { nil } }
    }
}

@MainActor
final class TestClock {
    var time: TimeInterval = 1_000
}

/// Waits for something real (a loopback connection, a task) to happen.
@MainActor
func eventually(
    _ what: Comment, within limit: Duration = .seconds(10), sourceLocation: SourceLocation = #_sourceLocation,
    _ condition: () -> Bool
) async {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record(what, sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}
