import Foundation

/// The baby monitor's alarm (SWF-155): three rising two-tone beeps and a pause, for as long as it sounds.
/// A value type with no allocations, locks or system calls in `next`, so it can run on the real-time audio thread.
public struct MonitorAlarmTone: Sendable {
    public static let period = 1.5
    static let beep = 0.2
    static let gap = 0.1
    static let beeps = 3
    /// Loud: this is the only thing that wakes a sleeping parent when the connection is gone.
    static let amplitude: Float = 0.8
    /// Softens each beep's edges so it doesn't click.
    private static let ramp = 0.01

    private let sampleRate: Double
    private var position = 0

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
    }

    /// The next sample. Off restarts the pattern, so an alarm always opens with a beep.
    public mutating func next(isOn: Bool) -> Float {
        guard isOn else {
            position = 0
            return 0
        }
        let time = Double(position) / sampleRate
        position = time + 1 / sampleRate >= Self.period ? 0 : position + 1
        let slot = Self.beep + Self.gap
        let index = Int(time / slot)
        let within = time - Double(index) * slot
        guard index < Self.beeps, within < Self.beep else { return 0 }
        let envelope = min(1, min(within, Self.beep - within) / Self.ramp)
        let frequency = within < Self.beep / 2 ? 988.0 : 1_319.0
        return Self.amplitude * Float(envelope * sin(2 * .pi * frequency * within))
    }
}
