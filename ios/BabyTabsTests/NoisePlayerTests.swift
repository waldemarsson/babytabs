import AVFoundation
import BabyTabsCore
import Foundation
import Testing

@testable import BabyTabs

/// Records what `NoisePlayer` asks of the audio system; `failStart` makes the next start throw.
final class FakeNoiseBackend: NoiseAudioBackend {
    enum Call: Equatable {
        case start(NoiseParameters)
        case stop
    }

    var onEvent: (NoiseAudioEvent) -> Void = { _ in }
    private(set) var calls: [Call] = []
    private(set) var current: NoiseParameters?
    private(set) var running = false
    private(set) var nowPlaying: (title: String?, isPlaying: Bool)?
    var failStart = false

    struct StartError: Error {}

    func start(_ parameters: NoiseParameters) throws {
        if failStart { throw StartError() }
        calls.append(.start(parameters))
        current = parameters
        running = true
    }

    func update(_ parameters: NoiseParameters) { current = parameters }

    func stop() {
        calls.append(.stop)
        running = false
    }

    func setNowPlaying(title: String?, isPlaying: Bool) { nowPlaying = (title, isPlaying) }

    var starts: Int { calls.filter { if case .start = $0 { true } else { false } }.count }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
final class NoisePlayerTests {
    private var clock = APIDate.parse("2026-07-30T20:00:00Z")!
    private let backend = FakeNoiseBackend()
    private let defaults = UserDefaults(suiteName: "babytabs-noise-\(UUID().uuidString)")!
    private lazy var profile: LocalProfileStore = {
        let profile = LocalProfileStore(defaults: defaults)
        profile.language.setLanguage("en")
        return profile
    }()
    private lazy var player = NoisePlayer(
        backend: backend, profile: profile, now: { [unowned self] in clock }, tickInterval: nil, wait: { _ in })

    private func advance(_ seconds: TimeInterval) {
        clock = clock.addingTimeInterval(seconds)
        player.tick()
    }

    private func settleHalt() async { await player.haltTask?.value }

    // MARK: Play, stop, settings

    @Test func playStartsTheChosenSoundWithATimer() throws {
        player.play()
        #expect(player.status == .playing)
        #expect(backend.calls == [.start(NoiseParameters(type: .brown, gain: NoiseSettings().gain, playing: true))])
        #expect(player.timer?.endDate == clock.addingTimeInterval(30 * 60))
        #expect(player.remaining == 30 * 60)
        #expect(backend.nowPlaying?.title == "Brown noise" && backend.nowPlaying?.isPlaying == true)
    }

    @Test func stopFadesThenHaltsTheEngine() async {
        player.play()
        player.stop()
        #expect(player.status == .stopped)
        #expect(backend.current?.playing == false, "fade-out requested")
        await settleHalt()
        #expect(backend.calls.last == .stop)
        #expect(backend.nowPlaying?.title == nil)
        #expect(player.timer == nil && player.remaining == nil)
    }

    @Test func playAgainDuringTheFadeKeepsTheEngine() async {
        var release: CheckedContinuation<Void, Never>?
        let slow = NoisePlayer(
            backend: backend, profile: profile, now: { [unowned self] in clock }, tickInterval: nil,
            wait: { _ in await withCheckedContinuation { release = $0 } })
        slow.play()
        slow.stop()
        await Task.yield()
        slow.play()
        release?.resume()
        await slow.haltTask?.value
        #expect(!backend.calls.contains(.stop), "stale stop never kills a restarted session")
        #expect(backend.current?.playing == true)
        #expect(slow.status == .playing)
    }

    @Test func toggleAlternates() async {
        player.toggle()
        #expect(player.isPlaying)
        player.toggle()
        #expect(!player.isPlaying)
    }

    @Test func switchingSoundWhilePlayingUpdatesAndSaves() {
        player.play()
        player.setType(.pink)
        #expect(backend.current?.type == .pink)
        #expect(backend.starts == 1, "no restart: the generator crossfades")
        #expect(LocalProfileStore(defaults: defaults).noise.type == .pink)
        #expect(backend.nowPlaying?.title == "Pink noise")
    }

    @Test func volumeIsSquaredAndZeroKeepsPlaying() {
        player.play()
        player.setVolume(0.5)
        #expect(backend.current?.gain == 0.25)
        player.setVolume(0)
        #expect(backend.current?.gain == 0)
        #expect(player.isPlaying)
        #expect(LocalProfileStore(defaults: defaults).noise.volume == 0)
    }

    @Test func settingsPersistAcrossLaunches() {
        player.setType(.white)
        player.setTimer(.sixty)
        player.setVolume(0.7)
        player.setStopWithSleep(false)
        #expect(
            LocalProfileStore(defaults: defaults).noise
                == NoiseSettings(type: .white, timer: .sixty, volume: 0.7, stopWithSleep: false))
    }

    @Test func corruptStoredSettingsFallBack() {
        defaults.set("violet", forKey: LocalProfileStore.noiseTypeKey)
        defaults.set(45, forKey: LocalProfileStore.noiseTimerKey)
        defaults.set(7.5, forKey: LocalProfileStore.noiseVolumeKey)
        defaults.set("yes", forKey: LocalProfileStore.noiseStopWithSleepKey)
        #expect(
            LocalProfileStore(defaults: defaults).noise
                == NoiseSettings(type: .brown, timer: .thirty, volume: 1, stopWithSleep: true))
    }

    // MARK: Sleep timer

    @Test func timerFadesOverTheLastMinuteAndStops() async {
        player.setTimer(.fifteen)
        player.play()
        advance(14 * 60)
        #expect(backend.current?.fade == 1)
        #expect(player.remaining == 60)
        advance(30)
        #expect(abs((backend.current?.fade ?? 0) - 0.5) < 0.01)
        #expect(player.isPlaying)
        advance(30)
        #expect(player.status == .stopped)
        #expect(backend.current?.fade == 0, "H1: the stop ramp swells the faded sound back up")
        #expect(backend.current?.playing == false)
        await settleHalt()
        #expect(backend.calls.last == .stop)
    }

    @Test func stopDuringTheTimerFadeHoldsTheFadedLevel() {
        player.setTimer(.fifteen)
        player.play()
        advance(14 * 60 + 45)
        let faded = backend.current?.fade ?? 1
        #expect(faded < 0.2)
        player.stop()
        #expect(backend.current?.playing == false)
        #expect((backend.current?.fade ?? 1) <= faded, "H1: a manual stop mid-fade swells back up")
    }

    @Test func offPlaysUntilStopped() {
        player.setTimer(.off)
        player.play()
        #expect(player.timer == nil && player.remaining == nil)
        advance(5 * 3600)
        #expect(player.isPlaying)
        #expect(backend.current?.fade == 1)
    }

    @Test func switchingToOffDuringTheFadeCancelsIt() {
        player.setTimer(.fifteen)
        player.play()
        advance(14 * 60 + 40)
        #expect((backend.current?.fade ?? 1) < 0.5)
        player.setTimer(.off)
        #expect(player.timer == nil)
        #expect(backend.current?.fade == 1, "the generator ramps back up")
        advance(120)
        #expect(player.isPlaying)
    }

    @Test func switchingFromOffStartsADeadlineNow() {
        player.setTimer(.off)
        player.play()
        advance(600)
        player.setTimer(.fifteen)
        #expect(player.timer?.endDate == clock.addingTimeInterval(15 * 60))
        #expect(player.remaining == 15 * 60)
        #expect(backend.starts == 1, "audio isn't interrupted")
    }

    @Test func changingTheTimerWhileStoppedOnlySaves() {
        player.setTimer(.sixty)
        #expect(player.timer == nil)
        #expect(backend.calls.isEmpty)
    }

    // MARK: Interruptions, routes, failures

    @Test func interruptionPausesAndResumesWhenAllowed() {
        player.play()
        let deadline = player.timer?.endDate
        backend.onEvent(.interruptionBegan)
        #expect(player.status == .interrupted)
        #expect(backend.calls.last == .stop)
        clock = clock.addingTimeInterval(120)
        backend.onEvent(.interruptionEnded(shouldResume: true))
        #expect(player.status == .playing)
        #expect(backend.starts == 2)
        #expect(player.timer?.endDate == deadline, "the timer kept its wall-clock deadline")
    }

    @Test func interruptionWithoutShouldResumeStaysStopped() {
        player.play()
        backend.onEvent(.interruptionBegan)
        backend.onEvent(.interruptionEnded(shouldResume: false))
        #expect(player.status == .stopped)
        #expect(backend.starts == 1)
    }

    @Test func interruptionOutlastingTheTimerDoesNotResume() {
        player.setTimer(.fifteen)
        player.play()
        backend.onEvent(.interruptionBegan)
        clock = clock.addingTimeInterval(20 * 60)
        backend.onEvent(.interruptionEnded(shouldResume: true))
        #expect(player.status == .stopped)
    }

    @Test func interruptionEndedWhileStoppedIsIgnored() {
        _ = player
        backend.onEvent(.interruptionEnded(shouldResume: true))
        #expect(player.status == .stopped)
        #expect(backend.calls.isEmpty)
    }

    @Test func lostRouteHaltsAtOnce() {
        player.play()
        backend.onEvent(.routeLost)
        #expect(player.status == .stopped)
        #expect(backend.calls.last == .stop, "no fade through the iPhone speaker")
    }

    @Test func failedStartRevertsAndShowsAnError() {
        backend.failStart = true
        player.play()
        #expect(player.status == .stopped)
        #expect(player.startFailed)
        #expect(backend.calls == [.stop], "session released")
        backend.failStart = false
        player.play()
        #expect(player.isPlaying)
        #expect(!player.startFailed)
    }

    @Test func engineFailureAfterAHardwareChangeStops() {
        player.play()
        backend.onEvent(.failed)
        #expect(player.status == .stopped)
        #expect(player.startFailed)
    }

    @Test func remoteCommandsControlPlayback() async {
        _ = player  // subscribes to the backend's events
        backend.onEvent(.remotePlay)
        #expect(player.isPlaying)
        backend.onEvent(.remotePause)
        #expect(!player.isPlaying)
        backend.onEvent(.remoteToggle)
        #expect(player.isPlaying)
    }

    @available(iOS 27.0, *)
    @Test func parsesInterruptionNotifications() {
        typealias Event = NoiseAudioEvent
        #expect(Event.deactivation(.system) == .interruptionBegan)
        #expect(Event.deactivation(.app) == nil, "our own stop isn't an interruption")
        #expect(Event.deactivation(nil) == nil)
        #expect(Event.resumption(.shouldResume) == .interruptionEnded(shouldResume: true))
        #expect(Event.resumption(.shouldNotResume) == .interruptionEnded(shouldResume: false))
        #expect(Event.resumption(nil) == .interruptionEnded(shouldResume: false))
    }

    /// `AVAudioSession.interruptionNotification`, which iOS 18 to 26 send.
    @Test func parsesInterruptionNotificationsBeforeIOS27() {
        typealias Event = NoiseAudioEvent
        let began = AVAudioSession.InterruptionType.began.rawValue
        let ended = AVAudioSession.InterruptionType.ended.rawValue
        let shouldResume = AVAudioSession.InterruptionOptions.shouldResume.rawValue
        #expect(Event.interruption(type: began, options: nil) == .interruptionBegan)
        #expect(Event.interruption(type: ended, options: shouldResume) == .interruptionEnded(shouldResume: true))
        #expect(Event.interruption(type: ended, options: 0) == .interruptionEnded(shouldResume: false))
        #expect(Event.interruption(type: ended, options: nil) == .interruptionEnded(shouldResume: false))
        #expect(Event.interruption(type: ended, options: 1 << 7) == .interruptionEnded(shouldResume: false))
        #expect(Event.interruption(type: nil, options: shouldResume) == nil)
        #expect(Event.interruption(type: 99, options: shouldResume) == nil)
    }

    /// iOS 27 has its own notifications, so there the old one must not count a second time.
    @Test func theSharedSessionHearsInterruptionsBeforeIOS27() {
        let session = SharedAudioSession()
        var events: [NoiseAudioEvent] = []
        session.observe { events.append($0) }
        let post = { (info: [AnyHashable: Any]) in
            NotificationCenter.default.post(
                name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: info)
        }
        post([AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        post([
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
        ])
        if #available(iOS 27.0, *) {
            #expect(events.isEmpty)
        } else {
            #expect(events == [.interruptionBegan, .interruptionEnded(shouldResume: true)])
        }
    }

    @Test func parsesRouteChangeNotifications() {
        typealias Event = NoiseAudioEvent
        #expect(Event.routeChange(reason: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue) == .routeLost)
        #expect(Event.routeChange(reason: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue) == nil)
        #expect(Event.routeChange(reason: nil) == nil)
    }

    @Test func nowPlayingTitlesAreLocalized() {
        let sv = Bundle.main.path(forResource: "sv", ofType: "lproj").flatMap(Bundle.init(path:))!
        #expect(NoisePlayer.title(.white, bundle: sv) == "Vitt brus")
        #expect(NoisePlayer.title(.brown, bundle: sv) == "Brunt brus")
    }

    @Test func silentBackendNeverThrows() throws {
        let silent = NoisePlayer(backend: SilentNoiseAudioBackend(), profile: profile, tickInterval: nil)
        silent.play()
        #expect(silent.isPlaying)
    }
}

/// "Stop sound when sleep stops" and household teardown through `AppSession` (AC4).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct NoiseSleepIntegrationTests {
    private let backend = FakeNoiseBackend()

    private func env() throws -> (LocalTestEnv, AppSession) {
        let env = try LocalTestEnv()
        let noise = NoisePlayer(backend: backend, profile: env.profile, tickInterval: nil, wait: { _ in })
        return (env, AppSession(store: env.store, profile: env.profile, noise: noise))
    }

    @Test func stoppingSleepStopsTheSoundWhenEnabled() async throws {
        let (env, session) = try env()
        let baby = try env.seedBaby()
        let sleep = try await session.startSleep(babyId: baby.id)
        session.noise.play()
        _ = try await session.stopSleep(eventId: sleep.id)
        #expect(session.noise.status == .stopped)
        await session.noise.haltTask?.value
        #expect(backend.calls.last == .stop)
    }

    @Test func stoppingSleepLeavesTheSoundWhenDisabled() async throws {
        let (env, session) = try env()
        let baby = try env.seedBaby()
        session.noise.setStopWithSleep(false)
        let sleep = try await session.startSleep(babyId: baby.id)
        session.noise.play()
        _ = try await session.stopSleep(eventId: sleep.id)
        #expect(session.noise.isPlaying)
    }

    @Test func failedStopLeavesTheSoundPlaying() async throws {
        let (_, session) = try env()
        session.noise.play()
        await #expect(throws: FlowError.self) { _ = try await session.stopSleep(eventId: UUID().uuidString) }
        #expect(session.noise.isPlaying)
    }

    @Test func startingSleepDoesNotTouchTheSound() async throws {
        let (env, session) = try env()
        let baby = try env.seedBaby()
        session.noise.play()
        _ = try await session.startSleep(babyId: baby.id)
        #expect(session.noise.isPlaying)
        #expect(backend.starts == 1)
    }

    @Test func deletingTheHouseholdStopsTheSound() async throws {
        let (env, session) = try env()
        try env.seedBaby()
        session.noise.play()
        try await session.deleteHousehold()
        #expect(session.noise.status == .stopped)
    }

    @Test func leavingASharedHouseholdStopsTheSound() throws {
        let (env, session) = try env()
        try env.seedBaby()
        session.noise.play()
        session.leaveSharedHousehold()
        #expect(session.noise.status == .stopped)
    }
}
