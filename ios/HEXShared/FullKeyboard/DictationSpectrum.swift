import Accelerate
import Foundation
import QuartzCore

/// Log-spaced voice spectrum analyzer: a Hann-windowed FFT across 130 Hz...3.5 kHz
/// split into 32 narrow frequency bands so individual vocal harmonics stay crisp.
nonisolated final class DictationSpectrumAnalyzer {
    static let bandCount = 32

    private static let minimumFrequency: Float = 130
    private static let maximumFrequency: Float = 3_500
    private static let floorDecibels: Float = -60
    // 1024 samples at 16 kHz (15.625 Hz bin width) and 2048+ at 48 kHz keep narrow
    // vocal harmonics resolved across all 32 bands while preserving consistent loudness.
    private static let referenceBinWidth = 16_000.0 / 1_024.0
    private static let referenceFFTSize: Float = 512
    // Calibrated for unamplified iPhone capture (measurement mode, no AGC) so normal
    // handheld speech reaches lively bar heights while room silence stays quiet.
    private static let referenceMagnitude: Float = 3.4
    private static let magnitudeFloor: Float = 1e-6

    let sampleRate: Double
    let fftSize: Int

    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    private var magnitudes: [Float]

    init?(sampleRate: Double) {
        guard sampleRate > 0 else { return nil }
        let targetSize = sampleRate / Self.referenceBinWidth
        var log2n = 10
        while log2n < 12, Double(1 << log2n) < targetSize {
            log2n += 1
        }
        guard let setup = vDSP_create_fftsetup(
            vDSP_Length(log2n),
            FFTRadix(kFFTRadix2)
        ) else { return nil }
        let size = 1 << log2n
        self.sampleRate = sampleRate
        self.fftSize = size
        self.log2n = vDSP_Length(log2n)
        self.setup = setup
        window = vDSP.window(
            ofType: Float.self,
            usingSequence: .hanningDenormalized,
            count: size,
            isHalfWindow: false
        )
        windowed = Array(repeating: 0, count: size)
        real = Array(repeating: 0, count: size / 2)
        imaginary = Array(repeating: 0, count: size / 2)
        magnitudes = Array(repeating: 0, count: size / 2)
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// `samples` must hold `fftSize` mono float samples, oldest first.
    func levels(from samples: [Float], bandCount: Int = DictationSpectrumAnalyzer.bandCount) -> [Double] {
        samples.withUnsafeBufferPointer { levels(from: $0, bandCount: bandCount) }
    }

    /// `samples` must hold `fftSize` mono float samples, oldest first.
    func levels(from samples: UnsafeBufferPointer<Float>, bandCount: Int = DictationSpectrumAnalyzer.bandCount) -> [Double] {
        guard samples.count == fftSize, let sampleBase = samples.baseAddress, bandCount > 0 else {
            return Array(repeating: 0, count: max(0, bandCount))
        }
        let halfSize = fftSize / 2
        window.withUnsafeBufferPointer { windowPointer in
            windowed.withUnsafeMutableBufferPointer { windowedPointer in
                vDSP_vmul(
                    sampleBase, 1,
                    windowPointer.baseAddress!, 1,
                    windowedPointer.baseAddress!, 1,
                    vDSP_Length(fftSize)
                )
            }
        }
        real.withUnsafeMutableBufferPointer { realPointer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
                var split = DSPSplitComplex(
                    realp: realPointer.baseAddress!,
                    imagp: imaginaryPointer.baseAddress!
                )
                windowed.withUnsafeBufferPointer { windowedPointer in
                    windowedPointer.baseAddress!.withMemoryRebound(
                        to: DSPComplex.self,
                        capacity: halfSize
                    ) { complexPointer in
                        vDSP_ctoz(complexPointer, 2, &split, 1, vDSP_Length(halfSize))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                magnitudes.withUnsafeMutableBufferPointer { magnitudePointer in
                    vDSP_zvabs(
                        &split, 1,
                        magnitudePointer.baseAddress!, 1,
                        vDSP_Length(halfSize)
                    )
                }
            }
        }

        let reference = Self.referenceMagnitude * Float(fftSize) / Self.referenceFFTSize
        let binWidth = Float(sampleRate) / Float(fftSize)
        let maximumFrequency = min(Float(sampleRate) / 2, Self.maximumFrequency)
        let ratio = maximumFrequency / Self.minimumFrequency
        let lastBin = halfSize - 1

        return (0..<bandCount).map { index in
            let lowFrequency = Self.minimumFrequency * powf(ratio, Float(index) / Float(bandCount))
            let highFrequency = Self.minimumFrequency * powf(ratio, Float(index + 1) / Float(bandCount))
            let lowBin = max(1, Int((lowFrequency / binWidth).rounded(.down)))
            let highBin = min(lastBin, max(lowBin, Int((highFrequency / binWidth).rounded(.down))))
            let binCount = vDSP_Length(highBin - lowBin + 1)
            var rms: Float = 0
            var peak: Float = 0
            magnitudes.withUnsafeBufferPointer { pointer in
                let start = pointer.baseAddress! + lowBin
                vDSP_rmsqv(start, 1, &rms, binCount)
                vDSP_maxv(start, 1, &peak, binCount)
            }
            let energy = 0.55 * rms + 0.45 * peak
            let decibels = 20 * log10f(max(energy, Self.magnitudeFloor) / reference)
            guard decibels.isFinite else { return 0 }
            let level = (decibels - Self.floorDecibels) / -Self.floorDecibels
            return Double(min(1, max(0, level)))
        }
    }
}

/// Maps live voice spectrum bands onto all waveform bars so every bar moves with crisp,
/// natural bar-to-bar variation and a subtle balanced peak nearer the middle.
nonisolated enum DictationWaveformShaper {
    static let bandCount = DictationSpectrumAnalyzer.bandCount

    private static let noiseFloor = 0.38
    private static let bandFloor = 0.14
    private static let topBandCount = 8
    private static let kneeThreshold = 0.25
    private static let driveExponent = 0.65
    private static let driveGain = 1.18
    private static let edgeArchFloor = 0.64
    private static let archExponent = 1.15
    private static let primaryStride = 13
    private static let primaryOffset = 5
    private static let secondaryStride = 7
    private static let secondaryOffset = 19

    /// Computes normalized target bar heights (`0...1`) for `barCount` visual bars.
    static func shape(levels: [Double], barCount: Int, reduceMotion: Bool = false) -> [Double] {
        guard barCount > 0 else { return [] }
        guard !levels.isEmpty else { return Array(repeating: 0, count: barCount) }

        let count = levels.count
        let peak = levels.max() ?? 0
        guard peak > noiseFloor else { return Array(repeating: 0, count: barCount) }

        let gatedPeak = gate(peak, threshold: noiseFloor)
        let activeCount = min(count, topBandCount)
        let topMean = levels.sorted(by: >).prefix(activeCount).reduce(0, +) / Double(activeCount)
        let rawDrive = clamp(gatedPeak * 0.62 + gate(topMean, threshold: noiseFloor * 0.68) * 0.52)
        // Smooth knee right above the room-noise floor, then strong lift for normal speech.
        let knee = rawDrive < kneeThreshold ? (rawDrive * rawDrive / kneeThreshold) : rawDrive
        let voiceEnergy = clamp(pow(knee, driveExponent) * driveGain)

        let normDenominator = max(gate(peak, threshold: bandFloor), 0.18)
        let normalized = levels.map { clamp(gate($0, threshold: bandFloor) / normDenominator) }

        let center = Double(barCount - 1) / 2
        return (0..<barCount).map { index in
            let distance = barCount > 1 ? abs(Double(index) - center) / center : 0
            let arch = edgeArchFloor + (1 - edgeArchFloor) * pow(cos(distance * .pi / 2), archExponent)
            if reduceMotion {
                return clamp(voiceEnergy * arch * 0.78)
            }
            // Coprime strides distribute the real voice spectrum evenly left-to-right so
            // adjacent bars reflect distinct live frequency bands without repeating peaks
            // or lopsided left/right tilt.
            let primary = normalized[(index * primaryStride + primaryOffset) % count]
            let secondary = normalized[(index * secondaryStride + secondaryOffset) % count]
            let mix = 0.72 * primary + 0.28 * secondary
            let varied = 0.48 + 0.52 * pow(mix, 0.95)
            return clamp(voiceEnergy * arch * varied)
        }
    }

    private static let shakeDepth = 0.3
    private static let shakeRate = 17.0

    /// A quick per-bar height multiplier (`1 ± shakeDepth`) that jumps to a new value
    /// about `shakeRate` times a second, each bar on its own clock, so speech reads as
    /// a lively shimmer rather than a smooth glide. Deterministic for a given time.
    static func shake(bar: Int, elapsed: Double) -> Double {
        let seed = UInt64(truncatingIfNeeded: bar) &* 0x9E37_79B9_7F4A_7C15
        let rate = shakeRate * (0.8 + 0.4 * unit(mix(seed ^ 0xA5)))
        let offset = unit(mix(seed ^ 0x5A))
        let epoch = Int64((elapsed * rate + offset).rounded(.down))
        let value = unit(mix(seed ^ UInt64(bitPattern: epoch) &* 0xBF58_476D_1CE4_E5B9))
        return 1 + shakeDepth * (2 * value - 1)
    }

    /// How tall a bar stands in one pass of the transcribing pulse (`0.55...1.15` of the
    /// pulse's height), so the travelling peak is a little uneven. Fixed for the whole pass.
    static func pulseUnevenness(bar: Int, pass: Int) -> Double {
        let seed = UInt64(truncatingIfNeeded: bar) &* 0xD6E8_FEB8_6659_FD93
        return 0.55 + 0.6 * unit(mix(seed ^ UInt64(bitPattern: Int64(pass)) &* 0x9E37_79B9_7F4A_7C15))
    }

    /// Fallback varied voice bands when only a scalar microphone level (dB) is available
    /// (for example during a warm session routed through `AVAudioRecorder`).
    static func fallbackLevels(fromDecibels db: Float, elapsed: Double, reduceMotion: Bool) -> [Double] {
        let normalized = db.isFinite ? clamp(Double(db + 58) / 30) : 0
        guard normalized > 0.02 else { return Array(repeating: 0, count: bandCount) }
        let energy = clamp(pow(normalized, 0.72) * 1.12)
        return (0..<bandCount).map { index in
            let k = Double(index + 1)
            let wave = reduceMotion
                ? 0.76
                : 0.50 + 0.30 * sin(elapsed * (4.1 + 0.37 * k) + k * 2.17)
                    + 0.20 * cos(elapsed * (6.7 + 0.23 * k) + k * 3.83)
            return clamp(0.28 + energy * 0.72 * clamp(wave))
        }
    }

    /// Demo voice bands for `--snap-state` simulator fixtures.
    static func demoLevels(elapsed: Double) -> [Double] {
        let beat = elapsed.truncatingRemainder(dividingBy: 2.1)
        guard beat < 1.6 else { return Array(repeating: 0, count: bandCount) }
        let syllable = 0.56 + 0.44 * abs(sin(elapsed * 5.8))
        return (0..<bandCount).map { index in
            let k = Double(index + 1)
            let harmonic = 0.48
                + 0.32 * sin(elapsed * (3.9 + 0.41 * k) + k * 2.39996)
                + 0.20 * cos(elapsed * (6.1 + 0.29 * k) + k * 4.13)
            return clamp((0.20 + 0.80 * clamp(harmonic)) * syllable)
        }
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    /// SplitMix64 finalizer.
    private static func mix(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    private static func unit(_ value: UInt64) -> Double {
        Double(value >> 11) / Double(1 << 53)
    }

    private static func gate(_ value: Double, threshold: Double) -> Double {
        clamp((value - threshold) / (1 - threshold))
    }
}

/// Converts incoming 16-bit mono PCM capture chunks into live 32-band voice spectra.
/// Uses 50%-overlapped FFT windows when chunks cover at least one full FFT window
/// (WebKit's 1024-sample 16 kHz and 4096-sample 48 kHz buffers), emitting two timed
/// sub-frames per chunk (~23–31 Hz) so every syllable transient feels crisp and fluid.
@MainActor
final class DictationAudioSpectrum {
    private static let staleTimeout: CFTimeInterval = 0.35

    private var analyzer: DictationSpectrumAnalyzer?
    private var ring: [Float] = []
    private var ringWriteIndex = 0
    private var ringSampleCount = 0
    private var floatScratch: [Float] = []
    private var windowScratch: [Float] = []

    private var primaryLevels: [Double]?
    private var secondaryFrame: (levels: [Double], startAt: CFTimeInterval)?
    private var expiresAt: CFTimeInterval = 0

    var hasAudio: Bool { primaryLevels != nil }

    func configure(sampleRate: Double) {
        clear()
        guard let created = DictationSpectrumAnalyzer(sampleRate: sampleRate) else { return }
        analyzer = created
        let capacity = max(4_096, created.fftSize * 2)
        ring = Array(repeating: 0, count: capacity)
        windowScratch = Array(repeating: 0, count: created.fftSize)
    }

    func appendPCM16(_ data: Data, at time: CFTimeInterval = CACurrentMediaTime()) {
        guard let analyzer else { return }
        let frameCount = data.count / MemoryLayout<Int16>.stride
        guard frameCount > 0 else { return }
        if floatScratch.count < frameCount {
            floatScratch = Array(repeating: 0, count: frameCount)
        }
        var scale: Float = 1.0 / 32_768.0
        data.withUnsafeBytes { raw in
            guard let source = raw.baseAddress?.assumingMemoryBound(to: Int16.self) else { return }
            floatScratch.withUnsafeMutableBufferPointer { destination in
                vDSP_vflt16(source, 1, destination.baseAddress!, 1, vDSP_Length(frameCount))
                vDSP_vsmul(destination.baseAddress!, 1, &scale, destination.baseAddress!, 1, vDSP_Length(frameCount))
            }
        }
        appendToRing(count: frameCount)

        let fftSize = analyzer.fftSize
        let chunkDuration = Double(frameCount) / analyzer.sampleRate
        expiresAt = time + max(Self.staleTimeout, chunkDuration * 3.0)

        let halfStep = frameCount / 2
        if frameCount >= fftSize, halfStep > 0 {
            // Emit a mid-chunk window immediately and the newest window half a chunk later.
            copyRecent(into: &windowScratch, endingBackBy: halfStep)
            let first = analyzer.levels(from: windowScratch)
            copyRecent(into: &windowScratch, endingBackBy: 0)
            let second = analyzer.levels(from: windowScratch)
            let halfDuration = Double(halfStep) / analyzer.sampleRate
            primaryLevels = first
            secondaryFrame = (second, time + halfDuration)
        } else {
            copyRecent(into: &windowScratch, endingBackBy: 0)
            primaryLevels = analyzer.levels(from: windowScratch)
            secondaryFrame = nil
        }
    }

    /// Returns the active 32-band spectrum (`0...1`) at `time`, or `nil` when no capture
    /// audio has arrived yet. Stale streams settle cleanly to silence.
    func levels(at time: CFTimeInterval = CACurrentMediaTime()) -> [Double]? {
        guard let primaryLevels else { return nil }
        guard time <= expiresAt else {
            return Array(repeating: 0, count: DictationSpectrumAnalyzer.bandCount)
        }
        if let secondaryFrame, time >= secondaryFrame.startAt {
            return secondaryFrame.levels
        }
        return primaryLevels
    }

    /// Releases analyzer and buffers when capture finishes so idle keyboard memory stays zero.
    func clear() {
        analyzer = nil
        ring = []
        ringWriteIndex = 0
        ringSampleCount = 0
        floatScratch = []
        windowScratch = []
        primaryLevels = nil
        secondaryFrame = nil
        expiresAt = 0
    }

    private func appendToRing(count: Int) {
        let capacity = ring.count
        guard capacity > 0 else { return }
        let start = max(0, count - capacity)
        let toCopy = count - start
        ring.withUnsafeMutableBufferPointer { destination in
            floatScratch.withUnsafeBufferPointer { source in
                var written = 0
                while written < toCopy {
                    let run = min(toCopy - written, capacity - ringWriteIndex)
                    (destination.baseAddress! + ringWriteIndex)
                        .update(from: source.baseAddress! + start + written, count: run)
                    ringWriteIndex = (ringWriteIndex + run) % capacity
                    written += run
                }
            }
        }
        ringSampleCount = min(capacity, ringSampleCount + toCopy)
    }

    /// Copies `destination.count` samples ending `endingBackBy` samples before the newest
    /// sample in the ring buffer, zero-padding the front if less history is available.
    private func copyRecent(into destination: inout [Float], endingBackBy offset: Int) {
        let capacity = ring.count
        let count = destination.count
        let usableHistory = max(0, min(ringSampleCount, capacity) - offset)
        let available = min(count, usableHistory)
        let padding = count - available
        destination.withUnsafeMutableBufferPointer { out in
            if padding > 0 {
                out.baseAddress!.update(repeating: 0, count: padding)
            }
            guard available > 0 else { return }
            ring.withUnsafeBufferPointer { src in
                let endIndex = (ringWriteIndex - (offset % capacity) + capacity) % capacity
                var readIndex = (endIndex - available + capacity) % capacity
                var written = padding
                while written < count {
                    let run = min(count - written, capacity - readIndex)
                    (out.baseAddress! + written).update(from: src.baseAddress! + readIndex, count: run)
                    written += run
                    readIndex = (readIndex + run) % capacity
                }
            }
        }
    }
}
