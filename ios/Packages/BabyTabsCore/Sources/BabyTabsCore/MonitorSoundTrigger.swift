import Foundation

/// How loud the baby's room must get before the monitor sends sound (SWF-154). The raw value is the wire value.
public enum MonitorSensitivity: UInt8, Sendable, CaseIterable {
    case low, medium, high

    /// RMS threshold relative to digital full scale. Starting points, to be tuned on real iPhones.
    public var thresholdDBFS: Double {
        switch self {
        case .low: -30
        case .medium: -40
        case .high: -50
        }
    }
}

/// Decides on the baby station which microphone audio to send (SWF-154): nothing while the room is
/// quiet, then the second before the trigger and everything until 8 s after the last sound.
///
/// Time is counted in samples, so it never drifts from the audio. A value type with no actor, made for
/// a microphone tap's queue; it allocates, so not for a real-time render callback. After a microphone
/// pause, start a new one so audio from before the gap can't end up in the pre-roll.
public struct MonitorSoundTrigger: Sendable {
    /// Mono input and output rate.
    public static let sampleRate = 16_000
    /// Sound must stay above the threshold this long, so a click doesn't trigger.
    public static let attack = 0.3
    public static let preRoll = 1.0
    public static let hold = 8.0
    /// The level of digital silence.
    public static let silenceDBFS = -100

    /// The level is measured over 10 ms windows, which is also the precision of every duration above.
    private static let windowLength = sampleRate / 100
    private static func windows(_ seconds: Double) -> Int { Int((seconds * 100).rounded()) }

    public var sensitivity: MonitorSensitivity
    /// Sends everything, whatever the level.
    public var listenNow: Bool
    /// The latest measured level, for the parent's meter.
    public private(set) var levelDBFS = silenceDBFS

    private var window: [Int16] = []
    /// The latest second that hasn't been sent, so no audio is ever sent twice.
    private var unsent: [Int16] = []
    private var loudWindows = 0
    private var holdWindows = 0

    public init(sensitivity: MonitorSensitivity, listenNow: Bool = false) {
        self.sensitivity = sensitivity
        self.listenNow = listenNow
    }

    /// Takes the next microphone samples (`-1...1`, any count) and returns the audio to send now, often none.
    public mutating func process(_ samples: some Sequence<Float>) -> [Int16] {
        var output: [Int16] = []
        for sample in samples {
            let safe = sample.isFinite ? min(max(sample, -1), 1) : 0
            window.append(Int16((safe * Float(Int16.max)).rounded()))
            if window.count == Self.windowLength { finishWindow(into: &output) }
        }
        return output
    }

    private mutating func finishWindow(into output: inout [Int16]) {
        let level = Self.level(of: window)
        levelDBFS = Int(level.rounded())

        let isLoud = level > sensitivity.thresholdDBFS
        loudWindows = isLoud ? loudWindows + 1 : 0
        let wasOpen = holdWindows > 0
        if isLoud, wasOpen || loudWindows >= Self.windows(Self.attack) {
            holdWindows = Self.windows(Self.hold)
        } else if wasOpen {
            holdWindows -= 1
        }

        // Listen now is live from this moment: a pre-roll would only make the parent hear the room late.
        if listenNow, !wasOpen, holdWindows == 0 { unsent.removeAll(keepingCapacity: true) }
        unsent += window
        unsent.removeFirst(max(0, unsent.count - Self.windows(Self.preRoll) * Self.windowLength))
        if listenNow || wasOpen || holdWindows > 0 {
            output += unsent
            unsent.removeAll(keepingCapacity: true)
        }
        window.removeAll(keepingCapacity: true)
    }

    private static func level(of window: [Int16]) -> Double {
        let sum = window.reduce(0.0) { $0 + Double($1) * Double($1) }
        let fullScale = Double(Int16.max)
        return max(10 * log10(sum / Double(window.count) / (fullScale * fullScale)), Double(silenceDBFS))
    }
}
