import UIKit
import XCTest
@testable import HEX

/// The full keyboard's recording waveform analyzes live PCM audio into 32 log-spaced voice
/// bands (130 Hz...3.5 kHz) and distributes them evenly across every bar so all bars move
/// with crisp bar-to-bar variation around a slight balanced peak nearer the middle.
@MainActor
final class DictationWaveformTests: XCTestCase {
    private func sineSamples(
        frequencies: [(Double, Double)],
        sampleRate: Double,
        count: Int
    ) -> [Float] {
        (0..<count).map { index in
            let time = Double(index) / sampleRate
            let sum = frequencies.reduce(0.0) { partial, pair in
                partial + pair.1 * sin(2 * .pi * pair.0 * time)
            }
            return Float(sum)
        }
    }

    private func voiceSamples(sampleRate: Double, count: Int) -> [Float] {
        (0..<count).map { index in
            let t = Double(index) / sampleRate
            var sum = 0.0
            for harmonic in 1...18 {
                let freq = 165.0 * Double(harmonic)
                let f1 = exp(-pow((freq - 650) / 220, 2))
                let f2 = 0.7 * exp(-pow((freq - 1_450) / 340, 2))
                let amp = 0.03 / Double(harmonic) + 0.09 * f1 + 0.06 * f2
                sum += amp * sin(2 * .pi * freq * t + Double(harmonic) * 0.7)
            }
            return Float(sum)
        }
    }

    private func pcm16Data(from samples: [Float]) -> Data {
        var ints = samples.map { sample -> Int16 in
            let clamped = max(-1, min(1, sample))
            return clamped < 0 ? Int16(clamped * 32_768) : Int16(clamped * 32_767)
        }
        return Data(bytes: &ints, count: ints.count * MemoryLayout<Int16>.stride)
    }

    func testAnalyzerResolvesVoiceSpectrumAcrossCaptureRates() throws {
        for (sampleRate, expectedFFT) in [(16_000.0, 1_024), (48_000.0, 4_096)] {
            let analyzer = try XCTUnwrap(DictationSpectrumAnalyzer(sampleRate: sampleRate))
            XCTAssertEqual(analyzer.fftSize, expectedFFT)

            let silence = Array(repeating: Float(0), count: expectedFFT)
            XCTAssertTrue(analyzer.levels(from: silence).allSatisfy { $0 == 0 })

            let low = sineSamples(frequencies: [(170, 0.2), (240, 0.14)], sampleRate: sampleRate, count: expectedFFT)
            let mid = sineSamples(frequencies: [(700, 0.2), (900, 0.14)], sampleRate: sampleRate, count: expectedFFT)
            let high = sineSamples(frequencies: [(2_400, 0.2), (3_000, 0.14)], sampleRate: sampleRate, count: expectedFFT)

            let lowLevels = analyzer.levels(from: low)
            let midLevels = analyzer.levels(from: mid)
            let highLevels = analyzer.levels(from: high)

            let lowPeak = try XCTUnwrap(lowLevels.indices.max { lowLevels[$0] < lowLevels[$1] })
            let midPeak = try XCTUnwrap(midLevels.indices.max { midLevels[$0] < midLevels[$1] })
            let highPeak = try XCTUnwrap(highLevels.indices.max { highLevels[$0] < highLevels[$1] })

            XCTAssertLessThan(lowPeak, midPeak)
            XCTAssertLessThan(midPeak, highPeak)
            XCTAssertGreaterThan(lowLevels[lowPeak], 0.5)
            XCTAssertGreaterThan(midLevels[midPeak], 0.5)
            XCTAssertGreaterThan(highLevels[highPeak], 0.5)
        }
    }

    func testShaperMovesAllBarsWithVariedHeightsAndBalancedCenterPeak() throws {
        let sampleRate = 16_000.0
        let analyzer = try XCTUnwrap(DictationSpectrumAnalyzer(sampleRate: sampleRate))

        // Silence stays flat at zero.
        let silent = DictationWaveformShaper.shape(levels: [], barCount: 53)
        XCTAssertTrue(silent.allSatisfy { $0 == 0 })

        // Spoken voice moves every bar, keeps left and right balanced, peaks slightly in
        // the middle, and produces crisp bar-to-bar height variation.
        let levels = analyzer.levels(from: voiceSamples(sampleRate: sampleRate, count: analyzer.fftSize))
        let bars = DictationWaveformShaper.shape(levels: levels, barCount: 53)
        XCTAssertEqual(bars.count, 53)
        XCTAssertTrue(bars.allSatisfy { $0 > 0.12 }, "every bar should lift while speaking")

        let third = bars.count / 3
        let leftMean = bars[0..<third].reduce(0, +) / Double(third)
        let midMean = bars[third..<(2 * third)].reduce(0, +) / Double(third)
        let rightMean = bars[(2 * third)..<bars.count].reduce(0, +) / Double(bars.count - 2 * third)

        XCTAssertEqual(leftMean, rightMean, accuracy: 0.08, "left and right should stay balanced")
        XCTAssertGreaterThan(midMean, leftMean * 1.15, "middle should have a slight peak")
        XCTAssertGreaterThan(midMean, rightMean * 1.15, "middle should have a slight peak")
        XCTAssertGreaterThan(leftMean, midMean * 0.7, "outer bars should stay close to the middle's height")

        let adjacentDiffs = zip(bars, bars.dropFirst()).map { abs($0 - $1) }
        let meanAdjacentDiff = adjacentDiffs.reduce(0, +) / Double(adjacentDiffs.count)
        XCTAssertGreaterThan(meanAdjacentDiff, 0.04, "adjacent bars should vary crisply")

        // Relaxed handheld iPhone speech (~-32 dBFS peak) should still reach strong heights.
        let softVoice = voiceSamples(sampleRate: sampleRate, count: analyzer.fftSize).map { $0 * 0.08 }
        let softBars = DictationWaveformShaper.shape(levels: analyzer.levels(from: softVoice), barCount: 53)
        let softMidMean = softBars[third..<(2 * third)].reduce(0, +) / Double(third)
        XCTAssertGreaterThan(softMidMean, 0.55, "normal soft iPhone speech should stay lively")
    }

    func testEachBarShakesQuicklyOnItsOwnClock() {
        // Same bar and time → same value; values stay within ±30% and average out.
        XCTAssertEqual(
            DictationWaveformShaper.shake(bar: 7, elapsed: 1.234),
            DictationWaveformShaper.shake(bar: 7, elapsed: 1.234)
        )
        let frames = (0..<600).map { Double($0) / 60 }
        let samples = frames.map { DictationWaveformShaper.shake(bar: 7, elapsed: $0) }
        XCTAssertTrue(samples.allSatisfy { $0 >= 0.7 && $0 <= 1.3 })
        XCTAssertEqual(samples.reduce(0, +) / Double(samples.count), 1, accuracy: 0.05)

        // A new height roughly 13–21 times a second, not every frame.
        let jumps = zip(samples, samples.dropFirst()).filter { $0 != $1 }.count
        XCTAssertGreaterThan(jumps, 120)
        XCTAssertLessThan(jumps, 220)

        // Neighbouring bars don't move in lockstep.
        let neighbour = frames.map { DictationWaveformShaper.shake(bar: 8, elapsed: $0) }
        let together = zip(samples, neighbour).filter { abs($0 - $1) < 0.01 }.count
        XCTAssertLessThan(together, 60)
    }

    func testSilenceHoldsTheBarsThenShrinksThemSlowlyToDots() throws {
        var currentLevels: [Double]? = nil
        let view = DictationWaveformView(loudness: { -62 }, spectrum: { _ in currentLevels })
        view.frame = CGRect(x: 0, y: 0, width: 288, height: 30)
        view.layoutIfNeeded()
        view.phase = .recording
        let dot: CGFloat = 2.65
        func mean() -> CGFloat {
            let heights = view.debugBarHeights
            return heights.reduce(0, +) / CGFloat(heights.count)
        }

        let analyzer = try XCTUnwrap(DictationSpectrumAnalyzer(sampleRate: 16_000))
        currentLevels = analyzer.levels(from: voiceSamples(sampleRate: 16_000, count: analyzer.fftSize))
        let t0 = CACurrentMediaTime() + 1
        var frame = 0
        func run(until seconds: Double) {
            while Double(frame) / 60 < seconds {
                frame += 1
                view.redraw(at: t0 + Double(frame) / 60)
            }
        }
        run(until: 0.3)
        let speaking = mean() - dot
        XCTAssertGreaterThan(speaking, 5)

        // Speech stops: a pause between words keeps the bars up…
        currentLevels = Array(repeating: 0, count: DictationSpectrumAnalyzer.bandCount)
        run(until: 0.7)
        XCTAssertGreaterThan(mean() - dot, speaking * 0.7, "a short pause keeps the bars up")
        // …a longer silence shrinks them gradually…
        run(until: 1.6)
        let fading = mean() - dot
        XCTAssertGreaterThan(fading, 0.5, "still shrinking a second after speech")
        XCTAssertLessThan(fading, speaking * 0.9)
        // …and about two seconds in they rest as dots.
        run(until: 0.3 + DictationWaveformView.silenceHold + DictationWaveformView.silenceFade + 0.4)
        XCTAssertTrue(view.debugBarHeights.allSatisfy { abs($0 - dot) < 0.01 })

        // Speaking again lifts them straight away.
        currentLevels = analyzer.levels(from: voiceSamples(sampleRate: 16_000, count: analyzer.fftSize))
        run(until: 3.0)
        XCTAssertGreaterThan(mean() - dot, speaking * 0.6)
        view.tearDown()
    }

    func testTheTranscribingPulseIsALittleUneven() {
        // Fixed through a pass, different from bar to bar and from pass to pass.
        XCTAssertEqual(
            DictationWaveformShaper.pulseUnevenness(bar: 4, pass: 9),
            DictationWaveformShaper.pulseUnevenness(bar: 4, pass: 9)
        )
        let bars = (0..<50).map { DictationWaveformShaper.pulseUnevenness(bar: $0, pass: 3) }
        XCTAssertTrue(bars.allSatisfy { $0 >= 0.55 && $0 <= 1.15 })
        XCTAssertGreaterThan((bars.max() ?? 0) - (bars.min() ?? 0), 0.3, "neighbours differ")
        let passes = (0..<20).map { DictationWaveformShaper.pulseUnevenness(bar: 4, pass: $0) }
        XCTAssertGreaterThan(Set(passes).count, 15, "each pass is uneven its own way")
    }

    func testAudioSpectrumEmitsOverlappedSubFramesAndExpiresWhenStale() throws {
        let spectrum = DictationAudioSpectrum()
        spectrum.configure(sampleRate: 16_000)
        XCTAssertNil(spectrum.levels(at: 10.0))

        // Seed history with silence, then deliver a 1024-sample (64 ms) chunk whose second
        // half contains loud speech: mid-chunk and end-of-chunk frames should both reflect
        // the transition 32 ms apart.
        let quietChunk = Array(repeating: Float(0), count: 1_024)
        spectrum.appendPCM16(pcm16Data(from: quietChunk), at: 9.9)

        let risingHalf = Array(repeating: Float(0), count: 512)
            + sineSamples(frequencies: [(800, 0.25), (1_400, 0.18)], sampleRate: 16_000, count: 512)
        spectrum.appendPCM16(pcm16Data(from: risingHalf), at: 10.0)

        let early = try XCTUnwrap(spectrum.levels(at: 10.01))
        let late = try XCTUnwrap(spectrum.levels(at: 10.04))
        let earlyMax = early.max() ?? 0
        let lateMax = late.max() ?? 0
        XCTAssertLessThan(earlyMax, 0.1, "first half of the chunk was still silent")
        XCTAssertGreaterThan(lateMax, 0.6, "second half-frame should pick up the speech onset")

        // After the staleness timeout, the stream settles cleanly to silence.
        let stale = try XCTUnwrap(spectrum.levels(at: 10.5))
        XCTAssertTrue(stale.allSatisfy { $0 == 0 })

        spectrum.clear()
        XCTAssertNil(spectrum.levels(at: 10.5))
    }

    func testWaveformViewRendersLiveSpectrumAndScalarFallback() throws {
        var currentLevels: [Double]? = nil
        var currentLoudness: Float = -62
        let view = DictationWaveformView(
            loudness: { currentLoudness },
            spectrum: { _ in currentLevels }
        )
        view.frame = CGRect(x: 0, y: 0, width: 288, height: 30)
        view.layoutIfNeeded()
        view.phase = .recording

        let count = view.debugBarHeights.count
        XCTAssertGreaterThanOrEqual(count, 45)
        let third = count / 3

        // Silence rests as equal dots.
        currentLevels = Array(repeating: 0, count: DictationSpectrumAnalyzer.bandCount)
        let t0 = CACurrentMediaTime() + 1
        view.redraw(at: t0)
        XCTAssertTrue(view.debugBarHeights.allSatisfy { abs($0 - 2.65) < 0.01 })

        // Active live voice moves all bars with varied heights and a slight balanced middle peak.
        let analyzer = try XCTUnwrap(DictationSpectrumAnalyzer(sampleRate: 16_000))
        currentLevels = analyzer.levels(from: voiceSamples(sampleRate: 16_000, count: analyzer.fftSize))
        for step in 1...12 {
            view.redraw(at: t0 + Double(step) * (1.0 / 60))
        }
        let liveHeights = view.debugBarHeights
        XCTAssertGreaterThan(liveHeights.min() ?? 0, 4.5, "all bars should move while speaking")
        let leftMean = liveHeights[0..<third].reduce(0, +) / CGFloat(third)
        let midMean = liveHeights[third..<(2 * third)].reduce(0, +) / CGFloat(third)
        let rightMean = liveHeights[(2 * third)..<count].reduce(0, +) / CGFloat(count - 2 * third)
        XCTAssertEqual(leftMean, rightMean, accuracy: 1.5)
        XCTAssertGreaterThan(midMean, leftMean + 1.0)
        XCTAssertGreaterThan(midMean, rightMean + 1.0)

        // Scalar-only fallback (warm session) follows the same all-bars-moving, slight-middle-peak look.
        view.phase = .idle
        view.phase = .recording
        currentLevels = nil
        currentLoudness = -26
        let t1 = t0 + 2
        for step in 1...12 {
            view.redraw(at: t1 + Double(step) * (1.0 / 60))
        }
        let fallbackHeights = view.debugBarHeights
        let fallbackLeft = fallbackHeights[0..<third].reduce(0, +) / CGFloat(third)
        let fallbackMid = fallbackHeights[third..<(2 * third)].reduce(0, +) / CGFloat(third)
        let fallbackRight = fallbackHeights[(2 * third)..<count].reduce(0, +) / CGFloat(count - 2 * third)
        XCTAssertGreaterThan(fallbackHeights.min() ?? 0, 4.5)
        XCTAssertGreaterThan(fallbackMid, fallbackLeft + 0.8)
        XCTAssertGreaterThan(fallbackMid, fallbackRight + 0.8)
        view.tearDown()
    }
}
