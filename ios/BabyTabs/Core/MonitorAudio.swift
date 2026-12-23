import BabyTabsCore
import Foundation
import Synchronization

nonisolated enum MonitorAudioEvent {
    /// iOS took the audio (a call, an alarm), or the engine couldn't restart.
    case interrupted
    /// The interruption ended.
    case mayResume
}

/// The microphone and speaker behind the baby monitor (SWF-155), so tests can fake them. One role at a
/// time: capture on the baby station, playback on the parent station.
protocol MonitorAudioBackend: AnyObject {
    var onEvent: (MonitorAudioEvent) -> Void { get set }
    /// Microphone audio at `MonitorSoundTrigger.sampleRate`, about every 100 ms.
    var onCapture: ([Float]) -> Void { get set }
    /// The iPhone's volume, `0...1`.
    var outputVolume: Float { get }
    /// Asks iOS once; `false` when the microphone is off for BabyTabs.
    func requestMicrophone() async -> Bool
    func startCapture() throws
    /// Plays silence until there is audio or an alarm, which keeps the app running with the screen locked.
    func startPlayback() throws
    func play(_ samples: [Int16])
    func setAlarm(_ isOn: Bool)
    /// Makes other apps quieter while baby audio or an alarm plays.
    func setDucking(_ isOn: Bool)
    func stop()
}

/// Does nothing: UI tests, and unit tests that don't care about audio.
final class SilentMonitorAudioBackend: MonitorAudioBackend {
    var onEvent: (MonitorAudioEvent) -> Void = { _ in }
    var onCapture: ([Float]) -> Void = { _ in }
    let outputVolume: Float = 1
    func requestMicrophone() async -> Bool { true }
    func startCapture() throws {}
    func startPlayback() throws {}
    func play(_ samples: [Int16]) {}
    func setAlarm(_ isOn: Bool) {}
    func setDucking(_ isOn: Bool) {}
    func stop() {}
}

/// Received audio on its way to the speaker: written by the main actor, read by the render thread, with
/// no lock between them. Never holds the room more than a second back.
///
/// `@unchecked Sendable` because the two atomics order access to `samples`: the writer only touches slots
/// outside `read..<written`, the reader only those inside. `isPrimed` belongs to the render thread.
nonisolated final class MonitorPlaybackQueue: @unchecked Sendable {
    static let limit = MonitorSoundTrigger.sampleRate
    /// Collected before playback starts, so uneven arrival doesn't stutter.
    static let lead = MonitorSoundTrigger.sampleRate * 3 / 20
    private static let capacity = 4 * limit

    private let samples = UnsafeMutablePointer<Int16>.allocate(capacity: capacity)
    private let written = Atomic<Int>(0)
    private let read = Atomic<Int>(0)
    private var isPrimed = false

    init() { samples.initialize(repeating: 0, count: Self.capacity) }

    deinit { samples.deallocate() }

    func append(_ new: [Int16]) {
        let start = written.load(ordering: .relaxed)
        // Full only when nothing is being rendered; then nobody can hear it anyway.
        guard start + new.count - read.load(ordering: .acquiring) <= Self.capacity else { return }
        for (offset, sample) in new.enumerated() { samples[(start + offset) % Self.capacity] = sample }
        written.store(start + new.count, ordering: .releasing)
    }

    /// Render thread only.
    func render(into buffer: UnsafeMutableBufferPointer<Float>) {
        let end = written.load(ordering: .acquiring)
        var position = max(read.load(ordering: .relaxed), end - Self.limit)
        if !isPrimed { isPrimed = end - position >= Self.lead }
        for index in buffer.indices {
            if isPrimed, position < end {
                buffer[index] = Float(samples[position % Self.capacity]) / Float(Int16.max)
                position += 1
            } else {
                isPrimed = false
                buffer[index] = 0
            }
        }
        read.store(position, ordering: .releasing)
    }
}
