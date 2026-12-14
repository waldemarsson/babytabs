import Foundation

/// What the audio thread should play, packed into one `UInt64` so the app can hand it over through a
/// single lock-free atomic.
public struct NoiseParameters: Equatable, Sendable {
    public var type: NoiseType
    /// Volume gain `0...1` (already `volume²`).
    public var gain: Double
    /// Sleep-timer fade gain `0...1`.
    public var fade: Double
    public var playing: Bool

    public init(type: NoiseType, gain: Double, fade: Double = 1, playing: Bool) {
        self.type = type
        self.gain = gain
        self.fade = fade
        self.playing = playing
    }

    private static let scale = Double(UInt16.max)

    public var packed: UInt64 {
        func fixed(_ value: Double) -> UInt64 { UInt64((min(max(value, 0), 1) * Self.scale).rounded()) }
        let typeBits: UInt64 =
            switch type {
            case .white: 0
            case .pink: 1
            case .brown: 2
            }
        return fixed(gain) | fixed(fade) << 16 | typeBits << 32 | (playing ? 1 : 0) << 34
    }

    public init(packed: UInt64) {
        gain = Double(packed & 0xFFFF) / Self.scale
        fade = Double(packed >> 16 & 0xFFFF) / Self.scale
        type =
            switch packed >> 32 & 0b11 {
            case 1: .pink
            case 2: .brown
            default: .white
            }
        playing = packed >> 34 & 1 == 1
    }
}

/// Synthesizes white, pink and brown noise sample by sample (SWF-74). A value type with no
/// allocations, locks or system calls in `render`, so it can run on the real-time audio thread.
///
/// Every change is ramped so nothing clicks: 400 ms in and out, a 150 ms equal-power crossfade
/// between sounds, ~20 ms volume smoothing and ~400 ms smoothing of the sleep-timer fade.
public struct NoiseGenerator: Sendable {
    public static let startStopRamp = 0.4
    public static let crossfade = 0.15
    public static let volumeSmoothing = 0.02
    public static let fadeSmoothing = 0.4
    /// Every sound is calibrated to this RMS before volume, so switching sounds keeps the loudness.
    public static let targetRMS: Float = 0.22

    public let sampleRate: Double

    private var rng: UInt64
    // White: one-pole low-pass at ~9 kHz takes the edge off the hiss.
    private let whiteCoefficient: Float
    private var white: Float = 0
    // Pink: Paul Kellet's refined filter (−3 dB/octave), then the same DC blocker as brown.
    private var pink: Float = 0
    private var pinkInput: Float = 0
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    // Brown: leaky integrator (−6 dB/octave) then a ~25 Hz high-pass so neither drifts off zero.
    private let brownLeak: Float
    private let dcBlock: Float
    private var integrator: Float = 0
    private var dcInput: Float = 0
    private var brown: Float = 0
    private var calibration: (white: Float, pink: Float, brown: Float)

    /// White, pink, brown mix weights; each ramps toward 1 (the chosen sound) or 0.
    private var weights: (Float, Float, Float)
    private var running: Float = 0
    private var volume: Float = 0
    private var fade: Float = 1

    private let rampStep: Float
    private let crossfadeStep: Float
    private let volumeCoefficient: Float
    private let fadeCoefficient: Float

    public init(sampleRate: Double, type: NoiseType = NoiseSettings.defaultType, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        self.init(sampleRate: sampleRate, type: type, seed: seed, calibration: (1, 1, 1))
        calibration = Self.calibrate(sampleRate: sampleRate)
    }

    private init(
        sampleRate: Double, type: NoiseType, seed: UInt64, calibration: (white: Float, pink: Float, brown: Float)
    ) {
        self.sampleRate = sampleRate
        rng = seed == 0 ? 1 : seed
        whiteCoefficient = Float(1 - exp(-2 * Double.pi * 9_000 / sampleRate))
        brownLeak = Float(exp(-2 * Double.pi * 5 / sampleRate))
        dcBlock = Float(exp(-2 * Double.pi * 25 / sampleRate))
        self.calibration = calibration
        weights = (type == .white ? 1 : 0, type == .pink ? 1 : 0, type == .brown ? 1 : 0)
        rampStep = Float(1 / (Self.startStopRamp * sampleRate))
        crossfadeStep = Float(1 / (Self.crossfade * sampleRate))
        volumeCoefficient = Float(1 - exp(-1 / (Self.volumeSmoothing * sampleRate)))
        fadeCoefficient = Float(1 - exp(-1 / (Self.fadeSmoothing * sampleRate)))
    }

    /// Runs one second of each raw sound and scales it to `targetRMS`, so the match holds at any sample rate.
    private static func calibrate(sampleRate: Double) -> (white: Float, pink: Float, brown: Float) {
        var probe = NoiseGenerator(sampleRate: sampleRate, type: .white, seed: 0xC0FF_EE00, calibration: (1, 1, 1))
        let count = Int(sampleRate * 2)
        var sums: (Double, Double, Double) = (0, 0, 0)
        for index in 0..<count + Int(sampleRate / 2) {
            let raw = probe.nextRaw()
            // Skip the first half second while the filters settle.
            guard index >= Int(sampleRate / 2) else { continue }
            sums.0 += Double(raw.white * raw.white)
            sums.1 += Double(raw.pink * raw.pink)
            sums.2 += Double(raw.brown * raw.brown)
        }
        func scale(_ sum: Double) -> Float { targetRMS / Float(sqrt(sum / Double(count))) }
        return (scale(sums.0), scale(sums.1), scale(sums.2))
    }

    /// The overall gain right now (start/stop ramp × volume × timer fade), for tests and the stop handshake.
    public var envelope: Float { running * volume * fade }

    /// Faded all the way out after a stop: the engine can halt without a click.
    public var isSilent: Bool { running == 0 }

    public var mixWeights: (white: Float, pink: Float, brown: Float) { weights }

    /// Fills `buffer` with the next samples, ramping toward `parameters`.
    public mutating func render(into buffer: UnsafeMutableBufferPointer<Float>, parameters: NoiseParameters) {
        for index in buffer.indices { buffer[index] = next(parameters) }
    }

    /// The next sample, strictly inside `[-1, 1]`.
    @inline(__always)
    public mutating func next(_ parameters: NoiseParameters) -> Float {
        let target = parameters.type
        let raw = nextRaw()

        let runTarget: Float = parameters.playing ? 1 : 0
        running = running < runTarget ? min(running + rampStep, runTarget) : max(running - rampStep, runTarget)
        volume += (Float(parameters.gain) - volume) * volumeCoefficient
        fade += (Float(parameters.fade) - fade) * fadeCoefficient
        weights.0 = step(weights.0, toward: target == .white)
        weights.1 = step(weights.1, toward: target == .pink)
        weights.2 = step(weights.2, toward: target == .brown)

        // Uncorrelated sounds add in power, so √weight keeps the loudness flat through a crossfade.
        let mix =
            raw.white * calibration.white * weights.0.squareRoot() + raw.pink * calibration.pink
            * weights.1.squareRoot() + raw.brown * calibration.brown * weights.2.squareRoot()
        return Self.softClip(mix * running * volume * fade)
    }

    @inline(__always)
    private func step(_ weight: Float, toward on: Bool) -> Float {
        on ? min(weight + crossfadeStep, 1) : max(weight - crossfadeStep, 0)
    }

    /// Passes the signal untouched below 0.75 and bends the rare peaks above it smoothly under 1.
    @inline(__always)
    static func softClip(_ x: Float) -> Float {
        let knee: Float = 0.75
        let magnitude = abs(x)
        guard magnitude > knee else { return x }
        let bent = knee + (1 - knee) * tanh((magnitude - knee) / (1 - knee))
        return x < 0 ? -min(bent, 0.999_999) : min(bent, 0.999_999)
    }

    @inline(__always)
    private mutating func nextRaw() -> (white: Float, pink: Float, brown: Float) {
        // Each sound gets its own random stream: uncorrelated sounds keep the equal-power crossfade flat.
        white += (nextUniform() - white) * whiteCoefficient

        let w = nextUniform()

        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        let pinkRaw = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
        b6 = w * 0.115926
        pink = pinkRaw - pinkInput + dcBlock * pink
        pinkInput = pinkRaw

        integrator = brownLeak * integrator + nextUniform()
        brown = integrator - dcInput + dcBlock * brown
        dcInput = integrator

        return (white, pink, brown)
    }

    /// xorshift64*: deterministic and allocation-free; uniform in `[-1, 1)`.
    @inline(__always)
    private mutating func nextUniform() -> Float {
        rng ^= rng >> 12
        rng ^= rng << 25
        rng ^= rng >> 27
        return Float((rng &* 0x2545_F491_4F6C_DD1D) >> 40) / Float(1 << 23) - 1
    }
}
