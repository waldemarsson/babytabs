import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

/// SWF-155: the iPhone in the nursery, on a fake clock and network.
@MainActor
@Suite(.timeLimit(.minutes(1)))
final class BabyStationTests {
    private let clock = TestClock()
    private let network = FakeMonitorNetwork()
    private let audio = FakeMonitorAudio()
    private var battery = MonitorBattery(percent: 62, isCharging: false)
    private lazy var station = BabyStation(
        baby: Baby(id: UUID(), name: "Elsa", birthDate: "2026-06-01", avatarColor: .sage), network: network,
        audio: audio, key: MonitorKey(householdId: UUID()), battery: { [unowned self] in battery },
        now: { [clock] in clock.time })

    private func connect(listening: Bool = true) -> FakeMonitorLink {
        let link = FakeMonitorLink()
        network.onLink(link)
        link.onEvent(.ready)
        if listening { link.receive(.listen(UUID())) }
        return link
    }

    private func pausedReports(_ link: FakeMonitorLink) -> [Bool] {
        link.sent.compactMap { if case .status(let status) = $0 { status.isMicrophonePaused } else { nil } }
    }

    @Test func listensOnlyOnceParentsCanFindIt() {
        station.start()
        #expect(!station.isRunning && audio.role == nil)
        network.onAdvertiseFailure(.denied)
        #expect(station.isNetworkDenied && !station.isRunning && audio.role == nil)
        // The person taps Allow after all.
        network.onReady()
        #expect(station.isRunning && !station.isNetworkDenied && audio.role == .capture)
        #expect(station.isMicrophonePaused, "until sound really arrives")
        audio.hear(0, seconds: 0.1)
        #expect(!station.isMicrophonePaused)
    }

    /// Seen where nobody answers the Local Network question: no error, just no registration.
    @Test func aStationNobodyCanFindSaysSo() {
        station.start()
        for _ in 0..<9 {
            clock.time += 1
            station.tick()
        }
        #expect(!station.isNetworkDenied)
        clock.time += 1
        station.tick()
        #expect(station.isNetworkDenied && !station.isRunning && audio.role == nil)
        network.onReady()
        #expect(!station.isNetworkDenied && station.isRunning)
    }

    @Test func aCallPausesTheMicrophoneAndSaysSo() {
        station.start()
        network.onReady()
        audio.hear(0, seconds: 0.1)
        let link = connect()
        link.clearSent()

        audio.refuses = true
        audio.onEvent(.interrupted)
        #expect(station.isMicrophonePaused && pausedReports(link) == [true])
        for _ in 0..<20 {
            clock.time += 1
            link.receive(.heartbeat)
            station.tick()
        }
        #expect(pausedReports(link) == [true] && link.sent.filter { $0 == .heartbeat }.count >= 9, "still in contact")

        audio.refuses = false
        audio.onEvent(.mayResume)
        #expect(station.isMicrophonePaused)
        audio.hear(0, seconds: 0.1)
        #expect(!station.isMicrophonePaused && pausedReports(link) == [true, false])
    }

    @Test func aRefusedMicrophoneIsRetriedAndStartsWhenOpened() {
        audio.refuses = true
        station.start()
        network.onReady()
        #expect(station.isRunning && station.isMicrophonePaused)
        audio.refuses = false
        clock.time += 5
        station.tick()
        #expect(audio.role == .capture)

        audio.onEvent(.interrupted)
        let starts = audio.starts
        station.becameActive()
        #expect(audio.starts == starts + 1)
    }

    @Test func aMicrophoneThatGoesSilentCountsAsPaused() {
        station.start()
        network.onReady()
        audio.hear(0, seconds: 0.1)
        let starts = audio.starts
        clock.time += 3
        station.tick()
        #expect(station.isMicrophonePaused)
        clock.time += 5
        station.tick()
        #expect(audio.starts == starts + 1, "and is started again")
    }

    @Test func soundFromBeforeAPauseIsNeverSent() {
        station.start()
        network.onReady()
        let link = connect()
        audio.hear(0.001, seconds: 1)
        audio.onEvent(.interrupted)
        audio.onEvent(.mayResume)
        link.clearSent()
        audio.hear(0.3, seconds: 0.3)
        let sent = link.sent.reduce(0) { if case .audio(let samples) = $1 { $0 + samples.count } else { $0 } }
        #expect(sent == 4_800, "the 300 ms since the restart, not a second of pre-roll")
    }

    @Test func batteryAndNameChangesReachEveryoneConnected() {
        station.start()
        network.onReady()
        let look = connect(listening: false)
        look.clearSent()
        station.tick()
        #expect(look.sent.isEmpty, "nothing changed")
        battery = MonitorBattery(percent: 20, isCharging: false)
        station.tick()
        station.rename("Elsa Maria")
        let statuses = look.sent.compactMap { if case .status(let status) = $0 { status } else { nil } }
        #expect(statuses.map(\.battery.percent) == [20, 20] && statuses.last?.babyName == "Elsa Maria")
    }

    @Test func aParentThatWentSilentFreesTheSlot() {
        station.start()
        network.onReady()
        let gone = connect()
        #expect(station.hasListener)
        clock.time += 14
        station.tick()
        #expect(!gone.isClosed, "as long as the parent waits before it alarms")
        clock.time += 1
        station.tick()
        #expect(gone.isClosed && !station.hasListener)
        #expect(connect().sent.contains(.heartbeat))
    }

    @Test func theNextListenerStartsWithoutTheLastOnesSwitches() {
        station.start()
        network.onReady()
        let first = connect()
        first.receive(.listenNow(true), .levels(true))
        audio.hear(0, seconds: 0.1)
        #expect(first.sent.contains(.level(-100)))
        first.onEvent(.closed)
        let second = connect()
        second.clearSent()
        audio.hear(0, seconds: 1)
        #expect(second.sent.isEmpty)
    }

    @Test func aFailedListenerIsReplacedWithoutDroppingTheParent() {
        station.start()
        network.onReady()
        let link = connect()
        network.onAdvertiseFailure(.failed)
        #expect(station.isRunning && !link.isClosed)
        station.tick()
        #expect(network.advertisers.count == 2)
        let starts = audio.starts
        network.onReady()
        #expect(audio.starts == starts, "the microphone carries on")
    }
}
