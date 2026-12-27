import AVFoundation
import BabyTabsCore
import Foundation
import Observation

/// Something the audio system or the Lock Screen asked of the sound player.
nonisolated enum NoiseAudioEvent: Equatable {
    /// A call or alarm took the audio session.
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// Headphones or a speaker went away: never carry on through the iPhone speaker.
    case routeLost
    /// The engine couldn't restart after the hardware changed.
    case failed
    case remotePlay, remotePause, remoteToggle

    /// `AVAudioSession.didBecomeInactiveNotification` (iOS 27's interruption "began"): only the
    /// system taking the session counts; the app's own stop doesn't.
    @available(iOS 27.0, *)
    static func deactivation(_ source: AVAudioSession.DeactivationSource?) -> NoiseAudioEvent? {
        source == .system ? .interruptionBegan : nil
    }

    /// `AVAudioSession.resumptionRecommendationNotification` (iOS 27's interruption "ended").
    @available(iOS 27.0, *)
    static func resumption(_ recommendation: AVAudioSession.ResumptionRecommendation?) -> NoiseAudioEvent {
        .interruptionEnded(shouldResume: recommendation == .shouldResume)
    }

    /// Reads `AVAudioSession.interruptionNotification`, which iOS 27 replaced with the two above. Without
    /// options an ended interruption isn't a recommendation to resume.
    static func interruption(type: UInt?, options: UInt?) -> NoiseAudioEvent? {
        switch type.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) {
        case .began: .interruptionBegan
        case .ended:
            .interruptionEnded(
                shouldResume: AVAudioSession.InterruptionOptions(rawValue: options ?? 0).contains(.shouldResume))
        default: nil
        }
    }

    /// Reads `AVAudioSession.routeChangeNotification`'s reason.
    static func routeChange(reason: UInt?) -> NoiseAudioEvent? {
        reason.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)) == .oldDeviceUnavailable ? .routeLost : nil
    }
}

/// The audio engine, session and Now Playing controls behind the sound player, so tests can fake them.
protocol NoiseAudioBackend: AnyObject {
    var onEvent: (NoiseAudioEvent) -> Void { get set }
    /// Activates the audio session and starts the engine with `parameters`; while still running (a
    /// stop fading out) it only takes the new parameters, so the ramp reverses.
    func start(_ parameters: NoiseParameters) throws
    /// Hands new parameters to the render thread; the generator ramps toward them.
    func update(_ parameters: NoiseParameters)
    /// Halts the engine and deactivates the session so other audio can resume.
    func stop()
    /// Lock Screen and Control Center; `nil` clears it.
    func setNowPlaying(title: String?, isPlaying: Bool)
}

/// Plays nothing: unit tests, and UI tests (`-babytabs-ui-test`) on runners without audio hardware.
final class SilentNoiseAudioBackend: NoiseAudioBackend {
    var onEvent: (NoiseAudioEvent) -> Void = { _ in }
    func start(_ parameters: NoiseParameters) throws {}
    func update(_ parameters: NoiseParameters) {}
    func stop() {}
    func setNowPlaying(title: String?, isPlaying: Bool) {}
}

/// The built-in white, pink and brown noise player (SWF-74). Owned by `AppSession`, so sound and its
/// sleep timer carry on when sheets close or the screen locks.
@Observable
final class NoisePlayer {
    enum Status: Equatable {
        case stopped, playing
        /// A call or alarm took the audio; it comes back only if iOS says so.
        case interrupted
    }

    /// How long a manual stop fades before the engine halts (the generator's 400 ms ramp, plus margin).
    static let haltDelay = Duration.milliseconds(450)

    static let duckGain = 0.1

    private(set) var status = Status.stopped
    /// The running sleep timer; `nil` while stopped or set to Off.
    private(set) var timer: NoiseTimer?
    /// Whole seconds left on the sleep timer, for the countdown.
    private(set) var remaining: Int?
    /// The last Play failed to start audio; the sheet shows a calm error.
    private(set) var startFailed = false

    /// This iPhone is the baby station (SWF-155): nothing plays, Lock Screen play included.
    private(set) var isBlocked = false
    /// Baby audio or a monitor alarm is playing on this iPhone, so the sound steps back.
    @ObservationIgnored var isDucked = false {
        didSet { if isPlaying { backend.update(parameters(playing: true)) } }
    }

    var settings: NoiseSettings { profile.noise }
    var isPlaying: Bool { status == .playing }

    @ObservationIgnored private let backend: any NoiseAudioBackend
    @ObservationIgnored private let profile: LocalProfileStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: (Duration) async -> Void
    @ObservationIgnored private let tickInterval: Duration?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var haltGeneration = 0
    /// The pending engine halt after a stop's fade; tests await it.
    @ObservationIgnored private(set) var haltTask: Task<Void, Never>?

    /// `tickInterval` paces the timer fade and countdown; `nil` (UI tests) leaves the app idle.
    init(
        backend: any NoiseAudioBackend, profile: LocalProfileStore, now: @escaping () -> Date = { .now },
        tickInterval: Duration? = .milliseconds(250),
        wait: @escaping (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.backend = backend
        self.profile = profile
        self.now = now
        self.tickInterval = tickInterval
        self.wait = wait
        backend.onEvent = { [weak self] in self?.handle($0) }
    }

    // MARK: - Controls

    func toggle() { isPlaying ? stop() : play() }

    /// Starts the chosen sound with a fresh sleep timer.
    func play() {
        guard !isPlaying, !isBlocked else { return }
        timer = settings.timer == .off ? nil : NoiseTimer(option: settings.timer, from: now())
        begin()
    }

    /// Fades out over 400 ms, then halts the engine and releases the audio session.
    func stop() {
        let wasPlaying = isPlaying
        // Read before `end()` drops the timer: a stop at or during the timer's fade keeps its faded level
        // instead of swelling back to full while the stop ramp runs (review H1).
        let stopping = parameters(playing: false)
        end()
        guard wasPlaying else { return }
        backend.update(stopping)
        haltGeneration += 1
        let generation = haltGeneration
        haltTask = Task { [weak self, wait] in
            await wait(Self.haltDelay)
            // Play again mid-fade keeps the engine: that ramp reversed instead.
            guard let self, generation == haltGeneration, !isPlaying else { return }
            backend.stop()
        }
    }

    /// Stops at once, without the fade: the microphone needs the audio session.
    func block() {
        isBlocked = true
        haltGeneration += 1
        end()
        backend.stop()
    }

    func unblock() { isBlocked = false }

    func setType(_ type: NoiseType) {
        update { $0.type = type }
        if isPlaying { publishNowPlaying() }
    }

    func setVolume(_ volume: Double) { update { $0.volume = volume } }

    /// While playing, a new timer starts now (Off cancels the deadline and its fade).
    func setTimer(_ option: NoiseTimerOption) {
        update { $0.timer = option }
        guard isPlaying else { return }
        timer = option == .off ? nil : NoiseTimer(option: option, from: now())
        refresh()
        startTicking()
    }

    func setStopWithSleep(_ stops: Bool) { update { $0.stopWithSleep = stops } }

    /// A sleep was stopped on this iPhone.
    func sleepStopped() {
        guard settings.stopWithSleep else { return }
        stop()
    }

    /// Advances the sleep timer: updates the fade and countdown, and stops at zero.
    func tick() {
        guard isPlaying else { return }
        if let timer, timer.isExpired(at: now()) {
            stop()
        } else {
            refresh()
        }
    }

    // MARK: - Internals

    private func update(_ change: (inout NoiseSettings) -> Void) {
        var settings = profile.noise
        change(&settings)
        profile.setNoise(settings)
        if isPlaying { backend.update(parameters(playing: true)) }
    }

    private func begin() {
        haltGeneration += 1
        do {
            try backend.start(parameters(playing: true))
        } catch {
            end()
            startFailed = true
            backend.stop()
            return
        }
        status = .playing
        startFailed = false
        refresh()
        startTicking()
        publishNowPlaying()
    }

    /// Back to stopped without touching the engine.
    private func end() {
        if status != .stopped { backend.setNowPlaying(title: nil, isPlaying: false) }
        status = .stopped
        timer = nil
        remaining = nil
        tickTask?.cancel()
        tickTask = nil
    }

    private func refresh() {
        let left = timer?.remaining(at: now()).map { Int($0.rounded(.up)) }
        if left != remaining { remaining = left }
        backend.update(parameters(playing: true))
    }

    private func parameters(playing: Bool) -> NoiseParameters {
        NoiseParameters(
            type: settings.type, gain: settings.gain * (isDucked ? Self.duckGain : 1),
            fade: timer?.fadeGain(at: now()) ?? 1, playing: playing)
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = nil
        guard let tickInterval, timer != nil else { return }
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: tickInterval)
                guard !Task.isCancelled, let self else { return }
                tick()
            }
        }
    }

    private func publishNowPlaying() {
        let language = profile.language.code
        let bundle = Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        backend.setNowPlaying(title: Self.title(settings.type, bundle: bundle), isPlaying: true)
    }

    static func title(_ type: NoiseType, bundle: Bundle = .main) -> String {
        switch type {
        case .white: String(localized: "White noise", bundle: bundle)
        case .pink: String(localized: "Pink noise", bundle: bundle)
        case .brown: String(localized: "Brown noise", bundle: bundle)
        }
    }

    private func handle(_ event: NoiseAudioEvent) {
        switch event {
        case .interruptionBegan:
            guard isPlaying else { return }
            let keptTimer = timer
            end()
            timer = keptTimer
            status = .interrupted
            backend.stop()
        case .interruptionEnded(let shouldResume):
            guard status == .interrupted else { return }
            // The timer kept running through the call; past its deadline there's nothing to resume.
            if shouldResume, !(timer?.isExpired(at: now()) ?? false) {
                begin()
            } else {
                end()
            }
        case .routeLost:
            guard isPlaying else { return }
            end()
            backend.update(parameters(playing: false))
            backend.stop()
        case .failed:
            guard status != .stopped else { return }
            end()
            startFailed = true
            backend.stop()
        case .remotePlay: play()
        case .remotePause: stop()
        case .remoteToggle: toggle()
        }
    }
}
