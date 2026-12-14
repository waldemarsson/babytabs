import AVFoundation
import BabyTabsCore
import MediaPlayer
import Synchronization

/// `AVAudioEngine` + `AVAudioSourceNode` behind `NoiseAudioBackend` (SWF-74). The main actor hands
/// parameters to the render thread through one lock-free atomic; the render block reads it once per
/// buffer and never allocates, locks or touches the main actor.
final class AVAudioNoiseBackend: NoiseAudioBackend {
    var onEvent: (NoiseAudioEvent) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private let parameters = NoiseRenderParameters()
    private var source: AVAudioSourceNode?
    private var observers: [any NSObjectProtocol] = []
    private var remoteCommandsRegistered = false

    init() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers = [
            center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: session, queue: .main) {
                [weak self] note in
                let context =
                    note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                let event = NoiseAudioEvent.deactivation(context?.source)
                MainActor.assumeIsolated { if let event { self?.onEvent(event) } }
            },
            center.addObserver(
                forName: AVAudioSession.resumptionRecommendationNotification, object: session, queue: .main
            ) { [weak self] note in
                let context = note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                let event = NoiseAudioEvent.resumption(context?.recommendation)
                MainActor.assumeIsolated { self?.onEvent(event) }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) {
                [weak self] note in
                let event = NoiseAudioEvent.routeChange(
                    reason: note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                MainActor.assumeIsolated { if let event { self?.onEvent(event) } }
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.configurationChanged() }
            },
        ]
    }

    func start(_ parameters: NoiseParameters) throws {
        self.parameters.store(parameters)
        guard !engine.isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        do {
            try connect(type: parameters.type)
            try engine.start()
        } catch {
            stop()
            throw error
        }
        registerRemoteCommands()
    }

    func update(_ parameters: NoiseParameters) { self.parameters.store(parameters) }

    func stop() {
        engine.stop()
        if let source {
            engine.detach(source)
            self.source = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setNowPlaying(title: String?, isPlaying: Bool) {
        let info = MPNowPlayingInfoCenter.default()
        guard let title else {
            info.nowPlayingInfo = nil
            return
        }
        info.nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
    }

    /// A new source node at the hardware's current sample rate, starting with `type` so it doesn't
    /// crossfade in from another sound.
    private func connect(type: NoiseType) throws {
        if let source { engine.detach(source) }
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        else { throw NoiseAudioError.noOutput }
        let node = Self.makeSourceNode(format: format, type: type, parameters: parameters)
        engine.attach(node)
        try engine.connectNode(node, to: engine.mainMixerNode, format: format)
        source = node
    }

    /// Built outside the main actor so the render block isn't main-actor isolated.
    private nonisolated static func makeSourceNode(
        format: AVAudioFormat, type: NoiseType, parameters: NoiseRenderParameters
    ) -> AVAudioSourceNode {
        let generator = NoiseRenderGenerator(NoiseGenerator(sampleRate: format.sampleRate, type: type))
        return AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let current = parameters.load()
            for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                generator.render(into: UnsafeMutableBufferPointer(start: data, count: Int(frameCount)), current)
            }
            return noErr
        }
    }

    /// AirPlay, Bluetooth or a sample-rate switch stopped the engine: rebuild at the new rate.
    private func configurationChanged() {
        guard source != nil else { return }
        let current = parameters.load()
        do {
            try connect(type: current.type)
            try engine.start()
        } catch {
            onEvent(.failed)
        }
    }

    private func registerRemoteCommands() {
        guard !remoteCommandsRegistered else { return }
        remoteCommandsRegistered = true
        let commands = MPRemoteCommandCenter.shared()
        let handlers: [(MPRemoteCommand, NoiseAudioEvent)] = [
            (commands.playCommand, .remotePlay), (commands.pauseCommand, .remotePause),
            (commands.togglePlayPauseCommand, .remoteToggle),
        ]
        for (command, event) in handlers {
            command.isEnabled = true
            command.addTarget { [weak self] _ in
                MainActor.assumeIsolated { self?.onEvent(event) }
                return .success
            }
        }
    }
}

enum NoiseAudioError: Error {
    case noOutput
}

/// `NoiseParameters` packed into one atomic word, written by the main actor and read by the render thread.
nonisolated final class NoiseRenderParameters: Sendable {
    private let word = Atomic<UInt64>(0)

    func store(_ parameters: NoiseParameters) { word.store(parameters.packed, ordering: .relaxed) }
    func load() -> NoiseParameters { NoiseParameters(packed: word.load(ordering: .relaxed)) }
}

/// The generator's state, which only the render thread mutates (one call at a time, by Core Audio's
/// contract). `@unchecked Sendable` because a lock there would risk audio glitches.
nonisolated final class NoiseRenderGenerator: @unchecked Sendable {
    private var generator: NoiseGenerator

    init(_ generator: NoiseGenerator) { self.generator = generator }

    func render(into buffer: UnsafeMutableBufferPointer<Float>, _ parameters: NoiseParameters) {
        generator.render(into: buffer, parameters: parameters)
    }
}
