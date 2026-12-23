import AVFoundation
import BabyTabsCore
import Foundation
import Network
import Testing
import UserNotifications

@testable import BabyTabs

/// SWF-155: the monitor inside `AppSession`: roles, Sounds, the household and notification taps.
@MainActor
@Suite(.timeLimit(.minutes(1)))
final class BabyMonitorTests {
    private let clock = TestClock()
    private let network = FakeMonitorNetwork()
    private let audio = FakeMonitorAudio()
    private let center = FakeNotificationCenter()
    private let noiseBackend = FakeNoiseBackend()
    private let env: LocalTestEnv
    private let noise: NoisePlayer
    private let session: AppSession
    private let baby: Baby

    private var monitor: BabyMonitor { session.monitor }

    init() throws {
        env = try LocalTestEnv()
        noise = NoisePlayer(backend: noiseBackend, profile: env.profile, tickInterval: nil, wait: { _ in })
        let monitor = BabyMonitor(
            network: network, audio: audio, notifications: center, noise: noise, profile: env.profile,
            battery: { MonitorBattery(percent: 62, isCharging: false) }, now: { [clock] in clock.time },
            tickInterval: nil)
        session = AppSession(
            store: env.store, profile: env.profile, notifications: center, noise: noise, monitor: monitor)
        baby = try env.seedBaby(name: "Elsa")
        session.refreshHousehold()
    }

    private func startStation() async {
        await monitor.startStation(babyId: baby.id)
        network.onReady()
        audio.hear(0, seconds: 0.1)
    }

    @discardableResult
    private func startParent() throws -> FakeMonitorLink {
        monitor.startSearching()
        network.onBrowse([FakeMonitorNetwork.endpoint("station")])
        let link = try #require(network.links.last)
        link.onEvent(.ready)
        link.receive(
            .status(
                MonitorStationStatus(
                    babyId: baby.id, babyName: "Elsa", battery: MonitorBattery(percent: 62, isCharging: false),
                    isMicrophonePaused: false)))
        monitor.listen(to: try #require(monitor.finder?.stations.first))
        link.receive(.heartbeat)
        return link
    }

    // MARK: Roles

    @Test func searchingShowsStationsAndListeningTakesOne() throws {
        monitor.startSearching()
        let endpoint = FakeMonitorNetwork.endpoint("station")
        network.onBrowse([endpoint])
        #expect(monitor.finder?.stations == [StationFinder.Station(id: endpoint)])
        try startParent()
        #expect(monitor.parent?.state == .quiet && monitor.finder == nil)
        #expect(monitor.parent?.station.battery.percent == 62)
        #expect(network.browsers.allSatisfy { $0.isCancelled }, "no searching while connected")
        monitor.stop()
        #expect(monitor.parent == nil && audio.role == nil)
    }

    @Test func theFinderReportsDeniedAccessOtherVersionsAndStationsThatLeave() {
        monitor.startSearching()
        network.onBrowseFailure(.denied)
        #expect(monitor.finder?.isDenied == true)
        let (a, b) = (FakeMonitorNetwork.endpoint("a"), FakeMonitorNetwork.endpoint("b"))
        network.onBrowse([a, b])
        #expect(monitor.finder?.isDenied == false)
        network.links[1].onEvent(.incompatible)
        #expect(monitor.finder?.stations.map(\.needsUpdate) == [false, true])
        for _ in 0..<12 {
            clock.time += 1
            monitor.tick()
        }
        #expect(network.links.count == 3 && network.links[0].isClosed, "a is asked again; b can't answer")
        network.onBrowse([])
        #expect(monitor.finder?.stations.isEmpty == true)
    }

    @Test func aRefusedMicrophoneStartsNothing() async {
        noise.play()
        audio.microphoneAllowed = false
        await monitor.startStation(babyId: baby.id)
        #expect(monitor.station == nil && monitor.problem == .microphoneDenied)
        #expect(network.advertisers.isEmpty && noise.isPlaying && !noise.isBlocked)
    }

    @Test func noAudioMeansNoParentStation() throws {
        audio.refuses = true
        try startParent()
        #expect(monitor.parent == nil && monitor.problem == .audioUnavailable)
        #expect(network.links.last?.isClosed == false, "the station stays within reach")

        audio.refuses = false
        monitor.listen(to: try #require(monitor.finder?.stations.first))
        network.links.last?.receive(.heartbeat)
        #expect(monitor.parent?.state == .quiet && monitor.problem == nil, "a second tap works")
        #expect(network.links.count == 1 && network.links[0].isClosed == false)
    }

    // MARK: Sounds (AC8)

    @Test func theBabyStationStopsAndBlocksSounds() async {
        noise.play()
        await startStation()
        #expect(!noise.isPlaying && noise.isBlocked && !noiseBackend.running)
        noise.play()
        noise.toggle()
        noiseBackend.onEvent(.remotePlay)
        noiseBackend.onEvent(.remoteToggle)
        noiseBackend.onEvent(.interruptionEnded(shouldResume: true))
        #expect(!noise.isPlaying && !noiseBackend.running)
        #expect(audio.role == .capture)

        monitor.stop()
        #expect(!noise.isBlocked)
        noise.play()
        #expect(noise.isPlaying)
    }

    @Test func soundsAndTheParentStationLeaveEachOtherAlone() async throws {
        try startParent()
        noise.setTimer(.thirty)
        noise.play()
        noise.stop()
        await noise.haltTask?.value
        #expect(monitor.parent?.state == .quiet && audio.role == .playback)
        noise.play()
        monitor.stop()
        #expect(noise.isPlaying && noiseBackend.running)
    }

    @Test func babyAudioTurnsSoundsDown() throws {
        noise.play()
        let full = try #require(noiseBackend.current?.gain)
        let link = try startParent()
        link.receive(.audio([1]))
        #expect((noiseBackend.current?.gain ?? 1) < full / 2)
        clock.time += 2
        monitor.tick()
        #expect(noiseBackend.current?.gain == full)
        link.receive(.audio([1]))
        monitor.stop()
        #expect(noiseBackend.current?.gain == full)
    }

    // MARK: Household

    @Test func deletingTheMonitoredBabyEndsTheStation() async throws {
        _ = try env.seedBaby(name: "Rowan")
        session.refreshHousehold()
        await startStation()
        let link = FakeMonitorLink()
        network.onLink(link)
        link.onEvent(.ready)
        try await session.removeBaby(id: baby.id)
        #expect(monitor.station == nil && monitor.problem == .householdLeft)
        #expect(link.sent.last == .stopped && audio.role == nil && !noise.isBlocked, "the parent is told")
    }

    @Test func nothingTicksOnceARoleHasEnded() async throws {
        let monitor = BabyMonitor(
            network: network, audio: audio, notifications: center, noise: noise, profile: env.profile,
            battery: { MonitorBattery(percent: 62, isCharging: false) }, now: { [clock] in clock.time },
            tickInterval: .milliseconds(1))
        let household = try #require(session.household)
        monitor.householdChanged(household)
        await monitor.startStation(babyId: baby.id)
        let ticking = try #require(monitor.ticking)
        monitor.householdChanged(nil)
        // Never returns (time limit) if it goes on.
        await ticking.value
        #expect(monitor.station == nil && !ticking.isCancelled)
    }

    @Test func deletingTheHouseholdEndsTheParentStation() async throws {
        let link = try startParent()
        try await session.deleteHousehold()
        await monitor.notifier.settle()
        #expect(monitor.parent?.state == .ended(.household))
        #expect(link.isClosed && audio.role == nil && !audio.isAlarming)
        #expect(center.pendingIds == [MonitorNotifier.endedId])
    }

    @Test func switchingHouseholdEndsEitherRole() async throws {
        let other = Household(id: UUID(), inviteCode: "", babies: [baby])
        await startStation()
        monitor.householdChanged(other)
        #expect(monitor.station == nil && monitor.problem == .householdLeft)
        session.refreshHousehold()
        try startParent()
        monitor.householdChanged(other)
        #expect(monitor.parent?.state == .ended(.household))
        monitor.startSearching()
        session.refreshHousehold()
        #expect(monitor.finder == nil)
    }

    @Test func otherChangesKeepTheSession() async throws {
        await startStation()
        let rowan = try env.seedBaby(name: "Rowan")
        session.openBaby(rowan.id)
        session.refreshHousehold()
        #expect(monitor.station?.babyId == baby.id, "the baby it started with, whatever Today shows")
        try await session.updateBaby(
            id: baby.id, NewBaby(name: "Elsa Maria", birthDate: "2026-06-01", dueDate: nil, avatarColor: .sage))
        #expect(monitor.station?.babyName == "Elsa Maria" && monitor.station?.isRunning == true)
    }

    // MARK: Notification taps

    @Test func aTappedMonitorNotificationAsksForTheMonitor() async throws {
        let content = UNMutableNotificationContent()
        content.userInfo = [MonitorNotifier.userInfoKey: true]
        let action = try #require(
            ReminderAction(actionIdentifier: UNNotificationDefaultActionIdentifier, content: content))
        await session.handleReminder(action)
        #expect(session.openBabyRequest == nil)
        #expect(session.takeOpenMonitorRequest() && !session.takeOpenMonitorRequest())
        #expect(ReminderAction(actionIdentifier: UNNotificationDismissActionIdentifier, content: content) == nil)
    }
}

/// SWF-155: one owner for the audio session, so Sounds and the monitor can't silence each other.
@MainActor
struct SharedAudioSessionTests {
    private final class Client: AudioSessionClient {
        private(set) var category: AVAudioSession.Category?
        private(set) var options: AVAudioSession.CategoryOptions = []
        private(set) var isActive = false
        private(set) var deactivations = 0
        var refuses = false

        func setCategory(_ category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions) throws {
            (self.category, self.options) = (category, options)
        }

        func setActive(_ active: Bool) throws {
            if active, refuses { throw CocoaError(.featureUnsupported) }
            if !active { deactivations += 1 }
            isActive = active
        }
    }

    private let client = Client()
    private let session: SharedAudioSession

    init() { session = SharedAudioSession(client: client) }

    @Test func stoppingSoundsKeepsTheMonitorPlaying() throws {
        try session.activate(.monitor, for: .playMixed)
        #expect(client.category == .playback && client.options == .mixWithOthers)
        try session.activate(.sounds, for: .play)
        #expect(client.options == [], "Sounds alone stops other apps, as before")
        try session.activate(.monitor, for: .playDucking)
        #expect(client.options == [])
        session.release(.sounds)
        #expect(client.isActive && client.deactivations == 0 && client.options == .duckOthers)
        session.release(.monitor)
        #expect(!client.isActive)
    }

    @Test func stoppingTheMonitorKeepsSoundsPlaying() throws {
        try session.activate(.sounds, for: .play)
        try session.activate(.monitor, for: .playMixed)
        session.release(.monitor)
        #expect(client.isActive && client.deactivations == 0 && client.options == [])
        session.release(.sounds)
        #expect(client.deactivations == 1)
        session.release(.sounds)
        #expect(client.deactivations == 1, "nothing left to release")
    }

    @Test func theBabyStationRecords() throws {
        try session.activate(.monitor, for: .record)
        #expect(client.category == .record && client.isActive)
    }

    @Test func aRefusedStartHoldsNothing() throws {
        try session.activate(.sounds, for: .play)
        client.refuses = true
        #expect(throws: CocoaError.self) { try session.activate(.monitor, for: .playMixed) }
        #expect(client.options == [] && client.deactivations == 0, "Sounds keeps what it had")
    }
}

/// SWF-155: what the render thread and the microphone tap do with samples.
struct MonitorAudioPathTests {
    private func render(_ queue: MonitorPlaybackQueue, _ count: Int) -> [Float] {
        var output = [Float](repeating: 9, count: count)
        output.withUnsafeMutableBufferPointer { queue.render(into: $0) }
        return output
    }

    @Test func playsInOrderAfterAShortLead() {
        let queue = MonitorPlaybackQueue()
        #expect(render(queue, 160).allSatisfy { $0 == 0 }, "silence while waiting")
        queue.append([Int16](repeating: .max, count: MonitorPlaybackQueue.lead - 1))
        #expect(render(queue, 160).allSatisfy { $0 == 0 }, "collects a little first")
        queue.append([Int16](repeating: .max, count: 1))
        #expect(render(queue, MonitorPlaybackQueue.lead).allSatisfy { $0 == 1 })
        #expect(render(queue, 160).allSatisfy { $0 == 0 })
    }

    @Test func neverMoreThanASecondBehind() {
        let queue = MonitorPlaybackQueue()
        for second in 1...3 { queue.append([Int16](repeating: Int16(second * 10_000), count: 16_000)) }
        let first = render(queue, 1)[0]
        #expect(abs(first - 30_000 / Float(Int16.max)) < 0.001, "two old seconds are skipped")
    }

    @Test func survivesAReaderThatStopsForGood() {
        let queue = MonitorPlaybackQueue()
        for _ in 0..<1_000 { queue.append([Int16](repeating: 1, count: 1_600)) }
        #expect(render(queue, 16_000).allSatisfy { $0 > 0 })
    }

    /// The tap's sample-rate conversion keeps length and pitch across buffers.
    @Test(arguments: [48_000.0, 44_100, 24_000])
    func microphoneAudioIsConvertedTo16kHz(rate: Double) throws {
        let input = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let output = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let converter = try #require(AVAudioConverter(from: input, to: output))
        var samples: [Float] = []
        let frames = Int(rate / 10)
        for index in 0..<10 {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(frames)))
            buffer.frameLength = AVAudioFrameCount(frames)
            for frame in 0..<frames {
                let time = Double(index * frames + frame) / rate
                buffer.floatChannelData?[0][frame] = Float(0.5 * sin(2 * .pi * 440 * time))
            }
            samples += AVMonitorAudioBackend.convert(buffer, with: converter)
        }
        #expect(abs(samples.count - 16_000) < 200)
        let crossings = zip(samples, samples.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
        #expect(abs(crossings - 440) < 8)
    }
}
