import BabyTabsCore
import Foundation
import Network
import Observation
import os

/// Finds the household's baby stations and asks each for its baby and battery (SWF-155). Such a look
/// doesn't take the station's listening slot; `take` hands the open link to whoever starts listening.
@Observable
final class StationFinder {
    struct Station: Identifiable, Equatable {
        /// Where it answers; new each time the station starts.
        let id: NWEndpoint
        /// `nil` until it has answered.
        var status: MonitorStationStatus?
        /// It runs another version of BabyTabs, so the two can't talk.
        var needsUpdate = false
    }

    /// Between the starts of two looks at the same address.
    static let retryDelay: TimeInterval = 2
    static let answerTimeout: TimeInterval = 8

    private(set) var stations: [Station] = []
    /// Local Network is off for BabyTabs (or iOS is still asking).
    private(set) var isDenied = false
    /// A station appeared, answered or left.
    @ObservationIgnored var onChange: () -> Void = {}

    private struct Look {
        var link: (any MonitorLink)?
        var isReady = false
        var startedAt: TimeInterval
    }

    @ObservationIgnored private let network: any MonitorNetwork
    @ObservationIgnored private let key: MonitorKey
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var browser: (any MonitorActivity)?
    @ObservationIgnored private var looks: [NWEndpoint: Look] = [:]
    /// Where the last station that was taken answered. A new search tries it at once: Bonjour starts cold.
    @ObservationIgnored private var lastTaken: NWEndpoint?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var beatAt: TimeInterval = 0

    init(network: any MonitorNetwork, key: MonitorKey, now: @escaping () -> TimeInterval) {
        self.network = network
        self.key = key
        self.now = now
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        if let lastTaken {
            stations = [Station(id: lastTaken)]
            connect(to: lastTaken)
        }
        browse()
    }

    func stop() {
        isRunning = false
        browser?.cancel()
        browser = nil
        for look in looks.values { look.link?.close() }
        looks = [:]
        stations = []
    }

    /// The open link to `station`, which stays the finder's until `take`.
    func openLink(to station: Station) -> (any MonitorLink)? {
        guard let look = looks[station.id], look.isReady else { return nil }
        return look.link
    }

    /// The open link to `station`, which then belongs to the caller.
    @discardableResult
    func take(_ station: Station) -> (any MonitorLink)? {
        guard let link = openLink(to: station) else { return nil }
        looks[station.id] = nil
        lastTaken = station.id
        return link
    }

    /// Once a second: keeps looks alive and retries what failed.
    func tick() {
        guard isRunning else { return }
        if browser == nil { browse() }
        let time = now()
        let beats = time - beatAt >= MonitorTiming.heartbeat
        if beats { beatAt = time }
        for (endpoint, look) in looks {
            if let link = look.link, look.isReady {
                if beats { link.send(.heartbeat) }
            } else if look.link == nil, time - look.startedAt >= Self.retryDelay, !needsUpdate(endpoint) {
                connect(to: endpoint)
            } else if let link = look.link, time - look.startedAt >= Self.answerTimeout {
                link.close()
                looks[endpoint]?.link = nil
            }
        }
    }

    private func needsUpdate(_ endpoint: NWEndpoint) -> Bool {
        stations.first { $0.id == endpoint }?.needsUpdate == true
    }

    private func browse() {
        browser = network.browse(
            key: key, onChange: { [weak self] in self?.found($0) },
            onFailure: { [weak self] failure in
                guard let self else { return }
                switch failure {
                case .denied: isDenied = true
                case .failed:
                    // `tick` starts a new one.
                    browser?.cancel()
                    browser = nil
                }
            })
    }

    private func found(_ endpoints: [NWEndpoint]) {
        isDenied = false
        // Bonjour may not have heard of the last station yet, or have lost it in the same drop.
        let endpoints = endpoints + [lastTaken].compactMap { $0 }.filter { !endpoints.contains($0) }
        for (endpoint, look) in looks where !endpoints.contains(endpoint) {
            look.link?.close()
            looks[endpoint] = nil
        }
        stations.removeAll { !endpoints.contains($0.id) }
        for endpoint in endpoints where looks[endpoint] == nil {
            if !stations.contains(where: { $0.id == endpoint }) { stations.append(Station(id: endpoint)) }
            connect(to: endpoint)
        }
        onChange()
    }

    private func connect(to endpoint: NWEndpoint) {
        let link = network.connect(to: endpoint, key: key)
        looks[endpoint] = Look(link: link, startedAt: now())
        link.onEvent = { [weak self] in self?.handle($0, from: endpoint) }
        link.start()
    }

    private func handle(_ event: MonitorLinkEvent, from endpoint: NWEndpoint) {
        switch event {
        case .ready:
            looks[endpoint]?.isReady = true
        case .message(.status(let status)):
            update(endpoint) { $0.status = status }
            MonitorLog.log.info(
                "Look: station answered, battery \(status.battery.percent ?? -1, privacy: .public)%, name \(status.babyName.isEmpty ? "missing" : "received", privacy: .public)"
            )
        case .message: break
        case .incompatible:
            ended(endpoint)
            update(endpoint) { $0.needsUpdate = true }
        case .closed:
            ended(endpoint)
            update(endpoint) { $0.status = nil }
        }
    }

    private func ended(_ endpoint: NWEndpoint) {
        looks[endpoint]?.link = nil
        looks[endpoint]?.isReady = false
    }

    private func update(_ endpoint: NWEndpoint, _ change: (inout Station) -> Void) {
        guard let index = stations.firstIndex(where: { $0.id == endpoint }) else { return }
        var station = stations[index]
        change(&station)
        guard station != stations[index] else { return }
        stations[index] = station
        onChange()
    }
}
