import Foundation

/// The built-in sleep sounds (SWF-74), all synthesized on the iPhone by `NoiseGenerator`.
public enum NoiseType: String, CaseIterable, Sendable {
    case white, pink, brown
}

/// How long a sound plays before it fades out over its last minute; `off` plays until stopped.
public enum NoiseTimerOption: Int, CaseIterable, Sendable {
    case fifteen = 15
    case thirty = 30
    case sixty = 60
    case off = 0

    public var minutes: Int? { self == .off ? nil : rawValue }
}

/// The sound player's per-iPhone choices (never synced): last sound, timer, volume and whether a
/// stopped sleep stops the sound.
public struct NoiseSettings: Equatable, Sendable {
    public var type: NoiseType
    public var timer: NoiseTimerOption
    /// Player volume `0...1`; the generator hears `gain` (`volume²`), which gives fine control near silence.
    public var volume: Double
    public var stopWithSleep: Bool

    public static let defaultType = NoiseType.brown
    public static let defaultTimer = NoiseTimerOption.thirty
    public static let defaultVolume = 0.4

    public init(
        type: NoiseType = defaultType, timer: NoiseTimerOption = defaultTimer, volume: Double = defaultVolume,
        stopWithSleep: Bool = true
    ) {
        self.type = type
        self.timer = timer
        self.volume = Self.clampedVolume(volume)
        self.stopWithSleep = stopWithSleep
    }

    /// Reads stored values; anything absent, unknown or out of range falls back to its default.
    public init(storedType: String?, timerMinutes: Int?, volume: Double?, stopWithSleep: Bool?) {
        self.init(
            type: storedType.flatMap(NoiseType.init(rawValue:)) ?? Self.defaultType,
            timer: timerMinutes.flatMap(NoiseTimerOption.init(rawValue:)) ?? Self.defaultTimer,
            volume: volume ?? Self.defaultVolume,
            stopWithSleep: stopWithSleep ?? true)
    }

    public var gain: Double { volume * volume }

    private static func clampedVolume(_ volume: Double) -> Double {
        volume.isFinite ? min(max(volume, 0), 1) : defaultVolume
    }
}

/// A sleep timer's wall-clock deadline, so time spent locked or in the background still counts.
public struct NoiseTimer: Equatable, Sendable {
    /// The sound fades to silence over the timer's last minute.
    public static let fadeDuration: TimeInterval = 60

    public let endDate: Date?

    public init(option: NoiseTimerOption, from now: Date) {
        endDate = option.minutes.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
    }

    /// Seconds left, never negative; `nil` without a timer.
    public func remaining(at now: Date) -> TimeInterval? {
        endDate.map { max(0, $0.timeIntervalSince(now)) }
    }

    public func isExpired(at now: Date) -> Bool { remaining(at: now) == 0 }

    /// `1` until the last minute, then an S-curve down to `0` at the deadline.
    public func fadeGain(at now: Date) -> Double {
        guard let remaining = remaining(at: now) else { return 1 }
        let x = min(remaining / Self.fadeDuration, 1)
        return x * x * (3 - 2 * x)
    }
}
