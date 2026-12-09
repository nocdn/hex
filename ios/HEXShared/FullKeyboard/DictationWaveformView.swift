import UIKit

/// A row of rounded bars. A slightly uneven pulse travels along it during preparation
/// and transcription. While recording, every bar moves with live voice spectrum variation
/// around a subtle balanced peak nearer the middle, with a quick per-bar shake, and
/// shrinks back to dots slowly once speech stops.
@MainActor
final class DictationWaveformView: UIView {
    private static let barWidth: CGFloat = 2.65
    private static let barPitch: CGFloat = 5.4
    private static let maxBars = 120
    private static let attackTimeConstant = 0.018
    private static let releaseTimeConstant = 0.09
    private static let reducedAttackTimeConstant = 0.08
    private static let reducedReleaseTimeConstant = 0.20
    private static let settleThreshold = 0.004
    /// After speech stops, the bars keep their last shape this long (s) at full height…
    static let silenceHold = 0.5
    /// …then shrink to dots over this long (s), still shaking.
    static let silenceFade = 1.6
    private static let pulsePeriod = 0.74

    var palette = FullKeyboardPalette(isDark: false) {
        didSet { if palette != oldValue { colorBars() } }
    }
    var phase: DotScopePhase = .hidden {
        didSet {
            guard phase != oldValue else { return }
            startedAt = CACurrentMediaTime()
            lastFrameAt = nil
            level = 0
            silenceStartedAt = nil
            silenceShape = []
            for index in displayedHeights.indices { displayedHeights[index] = 0 }
            syncDisplayLink()
            redraw()
        }
    }
    var reduceMotion = false {
        didSet {
            guard reduceMotion != oldValue else { return }
            syncDisplayLink()
            redraw()
        }
    }

    private var bars: [CALayer] = []
    private var displayedHeights: [Double] = []
    private let proxy = DisplayLinkProxy()
    private let loudness: () -> Float
    private let spectrum: (CFTimeInterval) -> [Double]?
    private var displayLink: CADisplayLink?
    private var startedAt = CACurrentMediaTime()
    private var lastFrameAt: CFTimeInterval?
    private var silenceStartedAt: CFTimeInterval?
    private var silenceShape: [Double] = []
    private let usesDemoVoice = ProcessInfo.processInfo.arguments.contains("--snap-state")
    private(set) var level: CGFloat = 0
    private(set) var pulsePosition: CGFloat = -1

    /// Current rendered height (pt) of each bar, exposed for unit tests.
    var debugBarHeights: [CGFloat] {
        bars.map(\.bounds.height)
    }

    init(
        loudness: @escaping () -> Float,
        spectrum: @escaping (CFTimeInterval) -> [Double]? = { _ in nil }
    ) {
        self.loudness = loudness
        self.spectrum = spectrum
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        proxy.tickHandler = { [weak self] link in self?.redraw(at: link.targetTimestamp) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncDisplayLink()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let count = min(Self.maxBars, Int(bounds.width / Self.barPitch))
        let width = Self.barWidth
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while bars.count > count { bars.removeLast().removeFromSuperlayer() }
        while bars.count < count {
            let bar = CALayer()
            bar.cornerRadius = width / 2
            bar.backgroundColor = palette.textBase.cgColor
            bars.append(bar)
            layer.addSublayer(bar)
        }
        if displayedHeights.count > count {
            displayedHeights.removeLast(displayedHeights.count - count)
        } else if displayedHeights.count < count {
            displayedHeights.append(contentsOf: repeatElement(0, count: count - displayedHeights.count))
        }
        if count > 0 {
            let pitch = bounds.width / CGFloat(count)
            for (i, bar) in bars.enumerated() {
                bar.position = CGPoint(x: (CGFloat(i) + 0.5) * pitch, y: bounds.midY)
            }
        }
        CATransaction.commit()
        redraw()
    }

    func tearDown() {
        phase = .hidden
        syncDisplayLink()
    }

    private func colorBars() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ink = palette.textBase.cgColor
        for bar in bars { bar.backgroundColor = ink }
        CATransaction.commit()
    }

    private func syncDisplayLink() {
        let canPlay = phase == .recording || (!reduceMotion && (phase == .starting || phase == .processing))
        guard window != nil, canPlay else {
            displayLink?.invalidate()
            displayLink = nil
            lastFrameAt = nil
            return
        }
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func redraw(at time: CFTimeInterval = CACurrentMediaTime()) {
        guard !bars.isEmpty else { return }
        let elapsed = max(0, time - startedAt) / MotionDebug.slow
        let waiting = phase == .starting || phase == .processing
        let sweeps = elapsed / Self.pulsePeriod
        pulsePosition = waiting && !reduceMotion ? CGFloat(sweeps.truncatingRemainder(dividingBy: 1)) : -1
        if phase == .recording {
            updateSpectrum(at: time, elapsed: elapsed)
        }

        let width = Self.barWidth
        let speechHeight = max(0, min(22, bounds.height - 2 - width))
        let voiceOpacity = Float(0.46 + 0.54 * min(1, Double(level) * 2.4))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            if waiting {
                let progress = (CGFloat(i) + 0.5) / CGFloat(bars.count)
                let distance = abs(progress - pulsePosition)
                let pulse = pulsePosition < 0 ? 0 : max(0, 1 - min(distance, 1 - distance) / 0.19)
                let packet = pulse * pulse * (3 - 2 * pulse)
                // The pass that reaches this bar nearest now, so its height holds through it.
                let pass = Int((sweeps - Double(progress)).rounded())
                let uneven = CGFloat(DictationWaveformShaper.pulseUnevenness(bar: i, pass: pass))
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: width + 6.5 * packet * uneven)
                bar.opacity = Float(0.37 + 0.63 * packet)
            } else {
                let activity = phase == .recording && i < displayedHeights.count ? displayedHeights[i] : 0
                let height = width + speechHeight * CGFloat(activity)
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: height)
                bar.opacity = phase == .recording ? voiceOpacity : 0.46
            }
        }
        CATransaction.commit()
    }

    private func updateSpectrum(at time: CFTimeInterval, elapsed: CFTimeInterval) {
        let previous = lastFrameAt ?? time - 1.0 / 60
        let delta = max(0, min(0.06, time - previous)) / MotionDebug.slow
        lastFrameAt = max(time, previous)

        let rawLevels: [Double]
        if usesDemoVoice {
            rawLevels = DictationWaveformShaper.demoLevels(elapsed: elapsed)
        } else if let live = spectrum(time) {
            rawLevels = live
        } else {
            rawLevels = DictationWaveformShaper.fallbackLevels(
                fromDecibels: loudness(),
                elapsed: elapsed,
                reduceMotion: reduceMotion
            )
        }

        var targets = DictationWaveformShaper.shape(
            levels: rawLevels,
            barCount: bars.count,
            reduceMotion: reduceMotion
        )
        // Silence: hold the last shape, then shrink it slowly to dots.
        if targets.allSatisfy({ $0 == 0 }) {
            if silenceStartedAt == nil {
                silenceStartedAt = elapsed
                silenceShape = displayedHeights
            }
            let quiet = elapsed - (silenceStartedAt ?? elapsed)
            let x = min(1, max(0, (quiet - Self.silenceHold) / Self.silenceFade))
            let remaining = 1 - x * x * (3 - 2 * x)
            targets = silenceShape.map { $0 * remaining }
        } else {
            silenceStartedAt = nil
            silenceShape = []
        }
        let attackTau = reduceMotion ? Self.reducedAttackTimeConstant : Self.attackTimeConstant
        let releaseTau = reduceMotion ? Self.reducedReleaseTimeConstant : Self.releaseTimeConstant

        var peak = 0.0
        for index in displayedHeights.indices {
            var target = index < targets.count ? targets[index] : 0
            if !reduceMotion, target > 0 {
                target = min(1, target * DictationWaveformShaper.shake(bar: index, elapsed: elapsed))
            }
            let current = displayedHeights[index]
            let response = target > current ? attackTau : releaseTau
            var next = current + (target - current) * (1 - exp(-delta / response))
            if target == 0, next < Self.settleThreshold { next = 0 }
            displayedHeights[index] = next
            if next > peak { peak = next }
        }
        level = CGFloat(peak)
    }
}
