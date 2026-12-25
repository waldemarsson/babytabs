import BabyTabsCore
import Foundation
import Network
import Testing

@testable import BabyTabs

/// SWF-155: two iPhones talking over the real TLS connection on 127.0.0.1.
@MainActor
@Suite(.timeLimit(.minutes(1)), .serialized)
final class MonitorLoopbackTests {
    private let key = MonitorKey(householdId: UUID())
    private let network = LoopbackMonitorNetwork()
    private let audio = FakeMonitorAudio()
    private let clock = TestClock()
    private let baby = Baby(id: UUID(), name: "Elsa", birthDate: "2026-06-01", avatarColor: .sage)
    private lazy var station = BabyStation(
        baby: baby, network: network, audio: audio, key: key,
        battery: { MonitorBattery(percent: 62, isCharging: false) }, now: { [clock] in clock.time })

    /// A running station that hears a quiet room.
    private func startStation() async {
        station.start()
        await eventually("the station never got ready") { self.station.isRunning }
        audio.hear(0, seconds: 0.1)
    }

    private func connect(_ key: MonitorKey? = nil) throws -> RecordingLink {
        RecordingLink(network.connect(to: try #require(network.endpoint), key: key ?? self.key))
    }

    private let parentId = UUID()

    private func listen(as id: UUID? = nil) async throws -> RecordingLink {
        let parent = try connect()
        await eventually("no status") { !parent.statuses.isEmpty }
        parent.link.send(.listen(id ?? parentId))
        await eventually("no answer to listen") {
            parent.messages.contains(.heartbeat) || parent.messages.contains(.busy)
        }
        return parent
    }

    // MARK: AC1, AC2

    @Test func aLookBringsNameAndBatteryWithoutTakingTheSlot() async throws {
        await startStation()
        let look = try connect()
        await eventually("no status") { !look.statuses.isEmpty }
        #expect(look.statuses.last?.babyName == "Elsa")
        #expect(look.statuses.last?.babyId == baby.id)
        #expect(look.statuses.last?.battery.percent == 62)
        #expect(!station.hasListener)

        let parent = try await listen()
        #expect(parent.messages.contains(.heartbeat) && station.hasListener)
        #expect(!parent.messages.contains(.busy), "the look must not count as a listener")
        #expect(!look.messages.contains(.heartbeat), "only the listener gets heartbeats")
    }

    @Test func anotherHouseholdLearnsNothing() async throws {
        await startStation()
        let stranger = try connect(MonitorKey(householdId: UUID()))
        await eventually("the stranger was never turned away") { stranger.events.contains(.closed) }
        #expect(stranger.events == [.closed], "neither ready nor any message")
        // The station still works for its own household.
        let parent = try await listen()
        #expect(parent.messages.contains(.heartbeat))
    }

    @Test func aSecondListenerIsToldTheStationIsInUse() async throws {
        await startStation()
        let first = try await listen()
        let second = try await listen(as: UUID())
        #expect(second.messages.contains(.busy) && !second.messages.contains(.heartbeat))
        #expect(station.hasListener)
        second.link.send(.listenNow(true))
        audio.hear(0, seconds: 0.5)
        clock.time += 2
        station.tick()
        await eventually("the first listener lost its slot") {
            first.messages.filter { $0 == .heartbeat }.count == 2
        }
        #expect(second.audioCount == 0 && first.audioCount == 0, "a refused parent can't switch anything")
    }

    @Test func theSameIPhoneReconnectingReplacesItsOldConnection() async throws {
        await startStation()
        let id = UUID()
        let old = try await listen(as: id)
        let new = try await listen(as: id)
        #expect(new.messages.contains(.heartbeat) && !new.messages.contains(.busy))
        await eventually("the old connection stayed open") { old.events.last == .closed }
        #expect(station.hasListener)
    }

    // MARK: AC3

    @Test func audioFlowsOnlyAfterATriggerOrOnListenNow() async throws {
        await startStation()
        let parent = try await listen()

        audio.hear(0.001, seconds: 20)
        parent.link.send(.levels(false))
        await settle(parent)
        #expect(parent.audioCount == 0, "no audio while the room is quiet")
        #expect(parent.levelCount == 0, "no levels unless asked")

        for _ in 0..<10 {
            audio.hear(0.3, seconds: 0.1)
            await settle(parent)
        }
        #expect(parent.audioCount >= 10, "a second of crying opens the audio, with its pre-roll")

        // The hold runs out 8 s after the last sound.
        audio.hear(0, seconds: 9)
        await settle(parent)
        // Twice: the held-back half second follows only once the parent has confirmed the first.
        await settle(parent)
        let afterHold = parent.audioCount
        audio.hear(0, seconds: 5)
        await settle(parent)
        #expect(parent.audioCount == afterHold, "quiet again")

        parent.link.send(.listenNow(true))
        await settle(parent)
        audio.hear(0, seconds: 0.5)
        await settle(parent)
        #expect(parent.audioCount == afterHold + 5, "Listen now sends whatever the level")
        parent.link.send(.listenNow(false))
        await settle(parent)
        audio.hear(0, seconds: 1)
        await settle(parent)
        #expect(parent.audioCount == afterHold + 5)
    }

    @Test func levelsAreSentOnlyWhileAskedFor() async throws {
        await startStation()
        let parent = try await listen()
        parent.link.send(.levels(true))
        await settle(parent)
        audio.hear(0.001, seconds: 1)
        await settle(parent)
        #expect(parent.levelCount == 10)
        parent.link.send(.levels(false))
        await settle(parent)
        audio.hear(0.001, seconds: 1)
        await settle(parent)
        #expect(parent.levelCount == 10 && parent.audioCount == 0)
    }

    /// A round trip: asking for the slot it already has brings a heartbeat back, after everything sent
    /// before it in either direction.
    private func settle(_ parent: RecordingLink) async {
        let beats = parent.messages.filter { $0 == .heartbeat }.count
        parent.link.send(.listen(parentId))
        await eventually("no round trip") { parent.messages.filter { $0 == .heartbeat }.count > beats }
    }

    // MARK: Slow network

    @Test func aParentThatFallsBehindGetsNoOldAudio() async throws {
        await startStation()
        let parent = try await listen()
        parent.confirmsAudio = false
        parent.link.send(.listenNow(true))
        await settle(parent)
        audio.hear(0, seconds: 10)
        await settle(parent)
        #expect(parent.audioCount == 5, "half a second under way, the rest held back")
        for _ in 0..<5 { parent.link.send(.audioReceived) }
        await eventually("held audio never followed") { parent.audioCount == 10 }
        await settle(parent)
        #expect(parent.audioCount == 10, "only the latest half second; 9 s were dropped")
    }

    // MARK: AC4

    @Test func sensitivityFromTheParentReachesTheStationWithinASecond() async throws {
        await startStation()
        let env = try parentEnv()
        env.finder.start()
        await eventually("no station found") { env.finder.stations.first?.status != nil }
        let found = try #require(env.finder.stations.first)
        let link = try #require(env.finder.take(found))
        try env.parent(found).start(on: link)
        await eventually("not listening") { env.current?.state == .quiet }

        // −46 dBFS: below Medium, above High.
        audio.hear(0.007, seconds: 1)
        #expect(env.audio.played.isEmpty)
        let sentAt = ContinuousClock.now
        env.current?.setSensitivity(.high)
        await eventually("the new sensitivity never took effect", within: .seconds(1)) {
            self.audio.hear(0.007, seconds: 0.1)
            return !env.audio.played.isEmpty
        }
        #expect(ContinuousClock.now - sentAt < .seconds(1))
        #expect(LocalProfileStore(defaults: env.defaults).monitorSensitivity == .high, "remembered")
    }

    // MARK: Taking over (SWF-179)

    /// Over the real connection: the station is heard on the new one, and closes the old one itself.
    @Test func aSilentParentConnectionIsTakenOverWithoutAnAlarm() async throws {
        await startStation()
        let env = try parentEnv()
        env.finder.start()
        await eventually("no station found") { env.finder.stations.first?.status != nil }
        let found = try #require(env.finder.stations.first)
        let old = SilencedLink(try #require(env.finder.take(found)))
        env.finder.stop()
        let parent = try env.parent(found)
        try parent.start(on: old)
        parent.setListenNow(true)
        await eventually("not listening") { parent.state == .quiet }

        old.isSilent = true
        for _ in 0..<4 {
            clock.time += 1
            parent.tick()
        }
        #expect(parent.state == .reconnecting && !old.isClosed)
        await eventually("the new connection never took over") { parent.state == .quiet }
        #expect(old.isClosed && station.hasListener && !env.audio.isAlarming)
        await eventually("Listen now didn't carry over") {
            self.audio.hear(0, seconds: 0.1)
            return !env.audio.played.isEmpty
        }
    }

    /// Lets nothing through from the other side once silent, like a stalled network.
    @MainActor
    private final class SilencedLink: MonitorLink {
        var onEvent: (MonitorLinkEvent) -> Void = { _ in }
        var isSilent = false
        private(set) var isClosed = false
        private let link: any MonitorLink

        init(_ link: any MonitorLink) {
            self.link = link
            link.onEvent = { [weak self] event in
                if let self, !isSilent { onEvent(event) }
            }
        }

        func start() { link.start() }
        func send(_ message: MonitorMessage) { link.send(message) }
        func close() {
            isClosed = true
            onEvent = { _ in }
            link.close()
        }
    }

    @MainActor
    private final class ParentEnv {
        let audio = FakeMonitorAudio()
        let defaults = UserDefaults(suiteName: "babytabs-monitor-\(UUID().uuidString)")!
        let finder: StationFinder
        let clock: TestClock
        private(set) var current: ParentStation?

        init(network: any MonitorNetwork, key: MonitorKey, clock: TestClock) {
            self.clock = clock
            finder = StationFinder(network: network, key: key, now: { clock.time })
        }

        func parent(_ station: StationFinder.Station) throws -> ParentStation {
            let profile = LocalProfileStore(defaults: defaults)
            let parent = ParentStation(
                status: try #require(station.status), finder: finder, audio: audio,
                notifier: MonitorNotifier(center: nil, language: { "en" }), profile: profile,
                now: { [clock] in clock.time }, onDucking: { _ in })
            current = parent
            return parent
        }
    }

    private func parentEnv() throws -> ParentEnv { ParentEnv(network: network, key: key, clock: clock) }

    // MARK: Versions and garbage

    /// Reads until the other side closes.
    @MainActor
    private final class Reader {
        private(set) var isDone = false

        init(_ connection: NWConnection) { read(connection) }

        private func read(_ connection: NWConnection) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4_096) { _, _, isComplete, error in
                MainActor.assumeIsolated {
                    if isComplete || error != nil { self.isDone = true } else { self.read(connection) }
                }
            }
        }
    }

    /// Speaks to the station byte by byte, over the household's own TLS.
    private func send(_ bytes: [UInt8]) async throws -> NWConnection {
        let connection = NWConnection(
            to: try #require(network.endpoint), using: BonjourMonitorNetwork.parameters(key: key))
        connection.send(content: Data(bytes), completion: .idempotent)
        connection.start(queue: .main)
        return connection
    }

    @Test(
        arguments: [
            [0, 0, 0, 3, 1, 0, 2],  // another version's hello
            [0, 0, 0, 1, 3],  // a heartbeat before the hello
            [0xFF, 0xFF, 0xFF, 0xFF],  // an impossible length
            [0, 0, 0, 3, 1, 0, 1, 0, 0, 0, 2, 200, 0],  // an unknown message after the hello
        ] as [[UInt8]])
    func whatIsNotTheProtocolClosesTheConnection(bytes: [UInt8]) async throws {
        await startStation()
        let connection = try await send(bytes)
        let reader = Reader(connection)
        await eventually("the station kept talking") { reader.isDone }
        connection.cancel()
        let parent = try await listen()
        #expect(parent.messages.contains(.heartbeat), "and it still serves its household")
    }

    @Test func anotherVersionIsReportedAsSuch() async throws {
        // A "station" from the future: accepts the connection and greets with version 2.
        let parameters = BonjourMonitorNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        var held: [NWConnection] = []
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated {
                held.append(connection)
                connection.start(queue: .main)
                connection.send(content: Data([0, 0, 0, 3, 1, 0, 2]), completion: .idempotent)
            }
        }
        listener.start(queue: .main)
        await eventually("no port") { listener.port.map { $0.rawValue != 0 } ?? false }
        let port = try #require(listener.port)
        let look = RecordingLink(network.connect(to: .hostPort(host: "127.0.0.1", port: port), key: key))
        await eventually("no answer") { !look.events.isEmpty }
        #expect(look.events == [.incompatible])
        listener.cancel()
    }

    // MARK: Ending

    /// A connection that is never cancelled stays alive in Network.framework and may connect much later.
    @Test func aLinkThatNeverConnectedIsCancelled() async throws {
        // Port 1 refuses; the other accepts the connection but never answers the TLS greeting.
        let mute = try NWListener(using: .tcp)
        mute.newConnectionHandler = { _ in }
        mute.start(queue: .main)
        defer { mute.cancel() }
        await eventually("no port") { mute.port.map { $0.rawValue != 0 } ?? false }
        let refused = NWConnection(
            to: .hostPort(host: "127.0.0.1", port: 1), using: BonjourMonitorNetwork.parameters(key: key))
        let unanswered = NWConnection(
            to: .hostPort(host: "127.0.0.1", port: try #require(mute.port)),
            using: BonjourMonitorNetwork.parameters(key: key))

        let startedAt = ContinuousClock.now
        let link = RecordingLink(TLSMonitorLink(refused))
        await eventually("the refusal was never reported") { link.events == [.closed] }
        #expect(ContinuousClock.now - startedAt >= TLSMonitorLink.waitingGrace, "it may still get through")
        await eventually("still open after a refusal", within: .seconds(2)) { refused.state == .cancelled }

        let look = RecordingLink(TLSMonitorLink(unanswered))
        await eventually("never tried") { unanswered.state == .preparing }
        look.link.close()
        await eventually("still open after giving up", within: .seconds(2)) { unanswered.state == .cancelled }
    }

    @Test func aWaitingConnectionThatGetsThroughInTimeCarriesOn() async throws {
        // A port that refuses until the station takes it.
        let probe = try NWListener(using: .tcp)
        probe.newConnectionHandler = { _ in }
        probe.start(queue: .main)
        await eventually("no port") { probe.port.map { $0.rawValue != 0 } ?? false }
        let port = try #require(probe.port)
        probe.cancel()
        await eventually("the port is still taken") { probe.state == .cancelled }

        let connection = NWConnection(
            to: .hostPort(host: "127.0.0.1", port: port), using: BonjourMonitorNetwork.parameters(key: key))
        let link = RecordingLink(TLSMonitorLink(connection))
        await eventually("never refused") { if case .waiting = connection.state { true } else { false } }

        let parameters = BonjourMonitorNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        parameters.allowLocalEndpointReuse = true
        var accepted: [RecordingLink] = []
        let listener = ListenerActivity(
            try NWListener(using: parameters), onReady: { _ in connection.restart() }, onFailure: { _ in },
            onLink: { accepted.append(RecordingLink($0)) })
        defer { listener.cancel() }
        await eventually("never got through") { link.events == [.ready] }
        try await Task.sleep(for: TLSMonitorLink.waitingGrace + .milliseconds(200))
        #expect(link.events == [.ready], "the grace period ended with the wait")
        accepted.first?.link.send(.heartbeat)
        await eventually("nothing arrives") { link.messages == [.heartbeat] }
    }

    @Test func stoppingTheStationTellsTheParent() async throws {
        await startStation()
        let parent = try await listen()
        station.end()
        await eventually("no goodbye") { parent.events.last == .closed }
        #expect(parent.messages.last == .stopped)
        #expect(audio.role == nil)
    }
}
