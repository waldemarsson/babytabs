import AVFoundation
import BabyTabsCore
import Synchronization

/// `AVAudioEngine` behind `MonitorAudioBackend` (SWF-155): a microphone tap on the baby station, a source
/// node on the parent station. A new engine per start, so a route change or a media services reset
/// can't leave a stale one behind.
final class AVMonitorAudioBackend: MonitorAudioBackend {
    private enum Role { case capture, playback }

    var onEvent: (MonitorAudioEvent) -> Void = { _ in }
    var onCapture: ([Float]) -> Void = { _ in }
    var outputVolume: Float { AVAudioSession.sharedInstance().outputVolume }

    private let session: SharedAudioSession
    private var role: Role?
    private var engine: AVAudioEngine?
    private var queue = MonitorPlaybackQueue()
    private let alarm = MonitorAlarmSwitch()
    private var isDucking = false
    private var configurationObserver: (any NSObjectProtocol)?
    private var resetObserver: (any NSObjectProtocol)?

    init(session: SharedAudioSession) {
        self.session = session
        session.observe { [weak self] event in
            guard let self, role != nil else { return }
            switch event {
            case .interruptionBegan: onEvent(.interrupted)
            // Whatever iOS recommends: a monitor that stays silent is worse than one that comes back.
            case .interruptionEnded: onEvent(.mayResume)
            // Headphones went away: the engine restarts on the speaker (`restart`).
            default: break
            }
        }
        resetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
    }

    func requestMicrophone() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    func startCapture() throws {
        try start(.capture) { engine in
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw MonitorAudioError.noInput }
            try Self.installTap(on: input, format: format) { [weak self, weak engine] samples in
                // The main queue keeps the buffers in order, which separate tasks wouldn't promise.
                // `engine` is weak because it owns this tap.
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.captured(samples, from: engine) } }
            }
        }
    }

    func startPlayback() throws {
        queue = MonitorPlaybackQueue()
        try start(.playback) { engine in
            let rate = Double(MonitorSoundTrigger.sampleRate)
            guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
                engine.outputNode.outputFormat(forBus: 0).sampleRate > 0
            else { throw MonitorAudioError.noOutput }
            let source = Self.makeSourceNode(format: format, queue: queue, alarm: alarm)
            engine.attach(source)
            if #available(iOS 27.0, *) {
                try engine.connectNode(source, to: engine.mainMixerNode, format: format)
            } else {
                engine.connect(source, to: engine.mainMixerNode, format: format)
            }
        }
    }

    func play(_ samples: [Int16]) { queue.append(samples) }

    func setAlarm(_ isOn: Bool) { alarm.isOn.store(isOn, ordering: .relaxed) }

    func setDucking(_ isOn: Bool) {
        guard isOn != isDucking else { return }
        isDucking = isOn
        guard role == .playback, let engine else { return }
        do {
            if !isOn, AVAudioSession.sharedInstance().isOtherAudioPlaying, !session.isUsedBySounds {
                engine.pause()
                session.deactivateBriefly()
            }
            try session.activate(.monitor, for: use(.playback))
            if !engine.isRunning { try engine.start() }
        } catch {
            onEvent(.interrupted)
        }
    }

    func stop() {
        role = nil
        tearDown()
        setAlarm(false)
        isDucking = false
        session.release(.monitor)
    }

    // MARK: Engine

    private func use(_ role: Role) -> SharedAudioSession.Use {
        switch role {
        case .capture: .record
        case .playback: isDucking ? .playDucking : .playMixed
        }
    }

    private func start(_ role: Role, build: (AVAudioEngine) throws -> Void) throws {
        self.role = role
        tearDown()
        try session.activate(.monitor, for: use(role))
        let engine = AVAudioEngine()
        self.engine = engine
        do {
            try build(engine)
            try engine.start()
        } catch {
            tearDown()
            throw error
        }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restart() }
        }
    }

    private func tearDown() {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        engine?.stop()
        engine = nil
    }

    /// Headphones, Bluetooth or a sample-rate switch stopped the engine: rebuild it for the new route.
    private func restart() {
        do {
            switch role {
            case .capture: try startCapture()
            case .playback: try startPlayback()
            case nil: break
            }
        } catch {
            onEvent(.interrupted)
        }
    }

    private func captured(_ samples: [Float], from engine: AVAudioEngine?) {
        if let engine, engine === self.engine { onCapture(samples) }
    }

    // MARK: Audio threads

    /// Built outside the main actor so the tap block isn't main-actor isolated.
    private nonisolated static func installTap(
        on input: AVAudioInputNode, format: AVAudioFormat, deliver: @escaping @Sendable ([Float]) -> Void
    ) throws {
        let rate = Double(MonitorSoundTrigger.sampleRate)
        guard let output = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
            let converter = AVAudioConverter(from: format, to: output)
        else { throw MonitorAudioError.noInput }
        let bufferSize = AVAudioFrameCount(format.sampleRate / 10)
        if #available(iOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: bufferSize, format: format) { buffer, _ in
                let samples = convert(AVAudioPCMBuffer(copying: buffer), with: converter)
                if !samples.isEmpty { deliver(samples) }
            }
        } else {
            // Raises instead of throwing when `format` isn't the hardware's, so read it again right here.
            let current = input.outputFormat(forBus: 0)
            guard current.sampleRate == format.sampleRate, current.channelCount == format.channelCount else {
                throw MonitorAudioError.noInput
            }
            input.installTap(onBus: 0, bufferSize: bufferSize, format: format) { buffer, _ in
                let samples = convert(buffer, with: converter)
                if !samples.isEmpty { deliver(samples) }
            }
        }
    }

    nonisolated static func convert(_ input: AVAudioPCMBuffer, with converter: AVAudioConverter) -> [Float] {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount((Double(input.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else {
            return []
        }
        var pending: AVAudioPCMBuffer? = input
        converter.convert(to: output, error: nil) { _, status in
            // `noDataNow`, not the end of the stream: the converter keeps its state for the next buffer.
            status.pointee = pending == nil ? .noDataNow : .haveData
            defer { pending = nil }
            return pending
        }
        guard let data = output.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }

    /// Built outside the main actor so the render block isn't main-actor isolated. The block never
    /// allocates or locks: audio and the alarm switch reach it through atomics.
    private nonisolated static func makeSourceNode(
        format: AVAudioFormat, queue: MonitorPlaybackQueue, alarm: MonitorAlarmSwitch
    ) -> AVAudioSourceNode {
        let tone = MonitorAlarmRenderer(sampleRate: format.sampleRate)
        return AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList in
            let isAlarming = alarm.isOn.load(ordering: .relaxed)
            for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let samples = UnsafeMutableBufferPointer(start: data, count: Int(frameCount))
                queue.render(into: samples)
                tone.mix(into: samples, isOn: isAlarming)
            }
            return noErr
        }
    }
}

nonisolated enum MonitorAudioError: Error {
    case noInput, noOutput
}

/// Written by the main actor, read by the render thread.
nonisolated final class MonitorAlarmSwitch: Sendable {
    let isOn = Atomic<Bool>(false)
}

/// The alarm's position, which only the render thread mutates (one call at a time, by Core Audio's
/// contract). `@unchecked Sendable` because a lock there would risk audio glitches.
private nonisolated final class MonitorAlarmRenderer: @unchecked Sendable {
    private var tone: MonitorAlarmTone

    init(sampleRate: Double) { tone = MonitorAlarmTone(sampleRate: sampleRate) }

    func mix(into buffer: UnsafeMutableBufferPointer<Float>, isOn: Bool) {
        for index in buffer.indices {
            buffer[index] = min(max(buffer[index] + tone.next(isOn: isOn), -1), 1)
        }
    }
}
