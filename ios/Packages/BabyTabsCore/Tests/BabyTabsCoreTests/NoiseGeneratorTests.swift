import Foundation
import Testing

@testable import BabyTabsCore

@Suite struct NoiseGeneratorTests {
    private static func playing(_ type: NoiseType, gain: Double = 1, fade: Double = 1) -> NoiseParameters {
        NoiseParameters(type: type, gain: gain, fade: fade, playing: true)
    }

    /// Renders `seconds` of `parameters` after a settled second of the same sound.
    private static func settled(_ type: NoiseType, sampleRate: Double, seconds: Double) -> [Float] {
        var generator = NoiseGenerator(sampleRate: sampleRate, type: type, seed: 42)
        let parameters = playing(type)
        for _ in 0..<Int(sampleRate) { _ = generator.next(parameters) }
        return (0..<Int(sampleRate * seconds)).map { _ in generator.next(parameters) }
    }

    private static func rms(_ samples: some Collection<Float>) -> Double {
        (samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
    }

    private static func decibels(_ ratio: Double) -> Double { 20 * log10(ratio) }

    /// Power-spectrum slope in dB per octave between 200 Hz and 3.2 kHz (Hann-windowed DFT bins
    /// averaged over many blocks).
    private static func slope(_ samples: [Float], sampleRate: Double) -> Double {
        let size = 2048
        let frequencies = [200.0, 400, 800, 1_600, 3_200]
        let bins = frequencies.map { ($0 * Double(size) / sampleRate).rounded() }
        let window = (0..<size).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(size)) }
        var power = [Double](repeating: 0, count: bins.count)
        var start = 0
        while start + size <= samples.count {
            for (index, bin) in bins.enumerated() {
                var re = 0.0
                var im = 0.0
                for n in 0..<size {
                    let x = Double(samples[start + n]) * window[n]
                    let angle = 2 * Double.pi * bin * Double(n) / Double(size)
                    re += x * cos(angle)
                    im -= x * sin(angle)
                }
                power[index] += re * re + im * im
            }
            start += size
        }
        let xs = bins.map { log2($0 * sampleRate / Double(size)) }
        let ys = power.map { 10 * log10($0) }
        let meanX = xs.reduce(0, +) / Double(xs.count)
        let meanY = ys.reduce(0, +) / Double(ys.count)
        let covariance = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
        let variance = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
        return covariance / variance
    }

    @Test(arguments: [(NoiseType.white, 0.0), (.pink, -3.0), (.brown, -6.0)])
    func spectralTilt(type: NoiseType, expected: Double) {
        let samples = Self.settled(type, sampleRate: 48_000, seconds: 6)
        let measured = Self.slope(samples, sampleRate: 48_000)
        #expect(abs(measured - expected) < 1, "\(type): \(measured) dB/oct, want \(expected)")
    }

    @Test(arguments: [44_100.0, 48_000.0])
    func matchedLoudnessAndBounded(sampleRate: Double) {
        let levels = NoiseType.allCases.map { type in
            let samples = Self.settled(type, sampleRate: sampleRate, seconds: 4)
            #expect(samples.allSatisfy { $0.isFinite && $0 > -1 && $0 < 1 }, "\(type) out of [-1, 1]")
            return Self.rms(samples)
        }
        let spread = Self.decibels(levels.max()! / levels.min()!)
        #expect(spread <= 2, "RMS spread \(spread) dB at \(sampleRate) Hz: \(levels)")
        #expect(levels.allSatisfy { abs(Self.decibels($0 / Double(NoiseGenerator.targetRMS))) < 1 })
    }

    @Test(arguments: NoiseType.allCases)
    func noDCDrift(type: NoiseType) {
        let samples = Self.settled(type, sampleRate: 48_000, seconds: 10)
        let second = 48_000
        for start in stride(from: 0, to: samples.count, by: second) {
            let mean = samples[start..<start + second].reduce(0, +) / Float(second)
            #expect(abs(mean) < 0.02, "\(type) mean \(mean) in second \(start / second)")
        }
    }

    @Test func extremePeaksStayInsideTheRange() {
        #expect(NoiseGenerator.softClip(50) < 1)
        #expect(NoiseGenerator.softClip(-50) > -1)
        #expect(NoiseGenerator.softClip(0.5) == 0.5)
        var generator = NoiseGenerator(sampleRate: 48_000, type: .brown)
        // Gains are capped at 1 but a misbehaving caller still can't push samples out of range.
        let loud = NoiseParameters(type: .brown, gain: 1, playing: true)
        for _ in 0..<96_000 {
            let sample = generator.next(loud)
            #expect(sample.isFinite && abs(sample) < 1)
        }
    }

    @Test func silentUntilPlayedAndAfterStop() {
        var generator = NoiseGenerator(sampleRate: 48_000)
        let stopped = NoiseParameters(type: .brown, gain: 1, playing: false)
        #expect((0..<1_000).allSatisfy { _ in generator.next(stopped) == 0 })
        #expect(generator.isSilent)
        for _ in 0..<48_000 { _ = generator.next(Self.playing(.brown)) }
        #expect(!generator.isSilent)
        for _ in 0..<Int(48_000 * NoiseGenerator.startStopRamp) { _ = generator.next(stopped) }
        #expect(generator.isSilent)
        #expect(generator.next(stopped) == 0)
    }

    /// Start, stop, reverse mid-ramp and volume jumps move the gain by tiny per-sample steps.
    @Test(arguments: [44_100.0, 48_000.0])
    func rampsNeverJump(sampleRate: Double) {
        var generator = NoiseGenerator(sampleRate: sampleRate)
        let rate = Int(sampleRate)
        let script: [(NoiseParameters, Int)] = [
            (Self.playing(.brown, gain: 0.16), rate),  // fade in
            (NoiseParameters(type: .brown, gain: 0.16, playing: false), rate / 10),  // stop mid-way…
            (Self.playing(.brown, gain: 0.16), rate / 10),  // …and play again: reverses, no snap
            (Self.playing(.brown, gain: 1), rate / 2),  // volume jump
            (Self.playing(.brown, gain: 0), rate / 2),  // volume to zero, still playing
            (Self.playing(.brown, gain: 1, fade: 0.1), rate),  // timer fade
            (Self.playing(.brown, gain: 1, fade: 1), rate),  // timer cancelled mid-fade
            (NoiseParameters(type: .brown, gain: 1, playing: false), rate),  // stop
        ]
        var previous = generator.envelope
        var largest: Float = 0
        for (parameters, count) in script {
            for _ in 0..<count {
                _ = generator.next(parameters)
                largest = max(largest, abs(generator.envelope - previous))
                previous = generator.envelope
            }
        }
        // A full-scale 400 ms ramp moves 1/(0.4·rate) per sample; 20 ms smoothing at most ~1/(0.02·rate).
        #expect(largest < Float(1 / (0.02 * sampleRate)) * 1.01, "largest gain step \(largest)")
        #expect(generator.isSilent)
    }

    @Test func playStopPlayReversesFromTheCurrentGain() {
        var generator = NoiseGenerator(sampleRate: 48_000)
        let play = Self.playing(.brown)
        for _ in 0..<4_800 { _ = generator.next(play) }  // 100 ms in: a quarter of the ramp
        let midway = generator.envelope
        _ = generator.next(NoiseParameters(type: .brown, gain: 1, playing: false))
        #expect(generator.envelope < midway && generator.envelope > midway * 0.9)
    }

    @Test(arguments: [(NoiseType.brown, NoiseType.white), (.white, .pink), (.pink, .brown)])
    func modeSwitchCrossfadesWithoutALoudnessJump(from: NoiseType, to: NoiseType) {
        let sampleRate = 48_000.0
        var generator = NoiseGenerator(sampleRate: sampleRate, type: from, seed: 7)
        for _ in 0..<Int(sampleRate) { _ = generator.next(Self.playing(from)) }
        let before = (0..<Int(sampleRate / 2)).map { _ in generator.next(Self.playing(from)) }

        var weightSteps: [Float] = []
        var power: [Float] = []
        var previous = generator.mixWeights
        let during = (0..<Int(sampleRate * NoiseGenerator.crossfade)).map { _ in
            let sample = generator.next(Self.playing(to))
            let weights = generator.mixWeights
            weightSteps.append(abs(weights.white - previous.white) + abs(weights.pink - previous.pink))
            power.append(weights.white + weights.pink + weights.brown)
            previous = weights
            return sample
        }
        let after = (0..<Int(sampleRate / 2)).map { _ in generator.next(Self.playing(to)) }

        #expect(weightSteps.allSatisfy { $0 <= 2 / Float(NoiseGenerator.crossfade * sampleRate) + 1e-6 })
        #expect(power.allSatisfy { abs($0 - 1) < 1e-3 }, "equal-power crossfade")
        #expect(generator.mixWeights == weightsFor(to))
        let levels = [before, during, after].map { Self.rms($0) }
        #expect(Self.decibels(levels.max()! / levels.min()!) <= 2, "loudness through the switch: \(levels)")
    }

    private func weightsFor(_ type: NoiseType) -> (white: Float, pink: Float, brown: Float) {
        (type == .white ? 1 : 0, type == .pink ? 1 : 0, type == .brown ? 1 : 0)
    }

    @Test func sameSeedSameSound() {
        var a = NoiseGenerator(sampleRate: 48_000, type: .pink, seed: 3)
        var b = NoiseGenerator(sampleRate: 48_000, type: .pink, seed: 3)
        #expect((0..<1_000).allSatisfy { _ in a.next(Self.playing(.pink)) == b.next(Self.playing(.pink)) })
    }

    @Test func renderFillsTheBuffer() {
        var generator = NoiseGenerator(sampleRate: 48_000)
        var buffer = [Float](repeating: 2, count: 512)
        buffer.withUnsafeMutableBufferPointer { generator.render(into: $0, parameters: Self.playing(.white)) }
        #expect(buffer.allSatisfy { abs($0) < 1 })
        #expect(buffer.contains { $0 != 0 })
    }

    @Test(arguments: [
        NoiseParameters(type: .white, gain: 0, fade: 1, playing: false),
        NoiseParameters(type: .pink, gain: 0.16, fade: 0.5, playing: true),
        NoiseParameters(type: .brown, gain: 1, fade: 0, playing: true),
    ])
    func parametersRoundTripThroughOneWord(parameters: NoiseParameters) {
        let decoded = NoiseParameters(packed: parameters.packed)
        #expect(decoded.type == parameters.type)
        #expect(decoded.playing == parameters.playing)
        #expect(abs(decoded.gain - parameters.gain) < 1e-4)
        #expect(abs(decoded.fade - parameters.fade) < 1e-4)
    }

    @Test func packingClampsOutOfRangeGains() {
        let decoded = NoiseParameters(packed: NoiseParameters(type: .pink, gain: 3, fade: -1, playing: true).packed)
        #expect(decoded.gain == 1 && decoded.fade == 0)
    }
}
