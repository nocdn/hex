import UIKit

/// Replaces the suggestion strip above the keys while Hex has an active dictation.
@MainActor
final class HexKeyRecordingPanel: UIView {
    /// Space between the ✕ and ✓ discs and the ends of the waveform.
    static let waveformGap: CGFloat = 16

    var palette = FullKeyboardPalette(isDark: false) { didSet { if palette != oldValue { applyPalette() } } }
    var onDone: (() -> Void)?
    var onCancel: (() -> Void)?

    let scope: DictationWaveformView
    private let cancelButton = DictationDiscButton(isCancel: true)
    private let doneButton = DictationDiscButton(isCancel: false)
    private var phase: DotScopePhase?
    var metrics = KeyboardMetrics.portrait { didSet { setNeedsLayout() } }
    var hexOnLeading = false { didSet { if hexOnLeading != oldValue { setNeedsLayout() } } }
    /// The distance from the content edge to the idle record button's center.
    var controlInset: CGFloat = 29.5 { didSet { if controlInset != oldValue { setNeedsLayout() } } }
    var contentInset: CGFloat = 0 { didSet { if contentInset != oldValue { setNeedsLayout() } } }
    /// The x's a live dictation keeps to on the split keyboard (`KeyboardLayout.liveColumn`):
    /// the waveform, ✕ and ✓ stay between them. nil: the keys' own edges.
    var column: ClosedRange<CGFloat>? { didSet { if column != oldValue { setNeedsLayout() } } }

    init(
        loudness: @escaping () -> Float,
        spectrum: @escaping (CFTimeInterval) -> [Double]? = { _ in nil }
    ) {
        scope = DictationWaveformView(loudness: loudness, spectrum: spectrum)
        super.init(frame: .zero)

        cancelButton.accessibilityLabel = String(localized: "Cancel dictation")
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        doneButton.accessibilityLabel = String(localized: "Done")
        doneButton.addTarget(self, action: #selector(done), for: .touchUpInside)
        for view in [scope, cancelButton, doneButton] {
            addSubview(view)
        }
        applyPalette()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func tearDown() {
        scope.tearDown()
        doneButton.update(.hidden, animated: false)
    }

    func update(phase: DotScopePhase) {
        let reduced = StripMotion.reduced
        scope.reduceMotion = reduced
        scope.phase = phase
        guard self.phase != phase || doneButton.reduceMotion != reduced else { return }
        let animated = self.phase != nil && window != nil
        self.phase = phase
        doneButton.reduceMotion = reduced
        doneButton.update(phase, animated: animated)
    }

    private func applyPalette() {
        scope.palette = palette
        cancelButton.palette = palette
        doneButton.palette = palette
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let diameter = metrics.dictationDiscDiameter
        let y = metrics.stripTextCenter
        let inset = max(diameter / 2 + 2, controlInset) + contentInset
        let leading = column.map { $0.lowerBound + diameter / 2 } ?? inset
        let trailing = column.map { $0.upperBound - diameter / 2 } ?? (bounds.width - inset)
        let doneX = hexOnLeading ? leading : trailing
        let cancelX = hexOnLeading ? trailing : leading
        let hitTop = max(4, y - diameter / 2)
        let hitBottom = max(4, bounds.height - (y + diameter / 2))
        let outerHit = max(7, inset - diameter / 2)
        let innerHit = max(7, 44 - diameter - outerHit)
        for (button, x, isLeading) in [
            (doneButton, doneX, hexOnLeading),
            (cancelButton, cancelX, !hexOnLeading),
        ] {
            button.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            button.center = CGPoint(x: x, y: y)
            button.hitOutsets = UIEdgeInsets(
                top: hitTop,
                left: isLeading ? outerHit : innerHit,
                bottom: hitBottom,
                right: isLeading ? innerHit : outerHit
            )
        }

        let start = leading + diameter / 2 + Self.waveformGap
        let end = trailing - diameter / 2 - Self.waveformGap
        scope.frame = CGRect(x: start, y: y - diameter / 2, width: max(0, end - start), height: diameter)
        accessibilityElements = hexOnLeading ? [doneButton, cancelButton] : [cancelButton, doneButton]
    }

    @objc private func done() { onDone?() }
    @objc private func cancel() { onCancel?() }

    func debugMotionSample() -> [String: Double] {
        func presentation(_ view: UIView) -> CALayer { view.layer.presentation() ?? view.layer }
        return [
            "cancel": Double(presentation(cancelButton).opacity),
            "cancelX": Double(presentation(cancelButton).position.x),
            "done": Double(presentation(doneButton).opacity),
            "doneX": Double(presentation(doneButton).position.x),
            "doneSymbol": phase == .recording || phase == .processing ? 1 : 0,
            "spinner": phase == .starting ? 1 : 0,
            "waveformLevel": Double(scope.level),
            "waveformPulse": Double(scope.pulsePosition),
        ]
    }
}

/// The cancel button and the disc at the Hex key's position. The startup ring is
/// driven by the microphone phase and lives only as long as the button is onscreen.
@MainActor
private final class DictationDiscButton: UIControl {
    var palette = FullKeyboardPalette(isDark: false) {
        didSet {
            guard palette != oldValue else { return }
            refreshRing()
            setNeedsDisplay()
        }
    }
    var reduceMotion = false
    var hitOutsets = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
    private let ring = CAShapeLayer()
    private var phase: DotScopePhase = .idle
    private let isCancel: Bool
    private static let cancelGlyph = UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14.5, weight: .medium))
    private static let doneGlyph = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14.5, weight: .semibold))

    init(isCancel: Bool) {
        self.isCancel = isCancel
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .button
        if !isCancel {
            ring.fillColor = nil
            ring.lineWidth = 1.9
            ring.lineCap = .round
            ring.isHidden = true
            layer.addSublayer(ring)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool {
        didSet { if isHighlighted != oldValue { setNeedsDisplay() } }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.inset(by: UIEdgeInsets(
            top: -hitOutsets.top,
            left: -hitOutsets.left,
            bottom: -hitOutsets.bottom,
            right: -hitOutsets.right
        )).contains(point)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshRing()
    }

    func update(_ phase: DotScopePhase, animated: Bool) {
        self.phase = phase
        isEnabled = phase == .recording || phase == .idle
        accessibilityLabel = switch phase {
        case .starting: String(localized: "Starting microphone")
        case .processing: String(localized: "Transcribing")
        default: String(localized: "Done")
        }
        if animated {
            UIView.transition(with: self, duration: 0.13,
                              options: [.transitionCrossDissolve, .allowUserInteraction, .beginFromCurrentState]) {
                self.setNeedsDisplay()
                self.layer.displayIfNeeded()
            }
        } else {
            setNeedsDisplay()
        }
        refreshRing()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isCancel else { return }
        let radius = (bounds.width - ring.lineWidth) / 2
        guard radius > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        ring.path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius,
                                 startAngle: -.pi / 2, endAngle: -.pi / 2 + .pi * 0.68, clockwise: true).cgPath
        CATransaction.commit()
    }

    private func refreshRing() {
        let showsRing = phase == .starting && window != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeColor = palette.dictationDisc.cgColor
        ring.isHidden = !showsRing
        CATransaction.commit()
        guard showsRing, !reduceMotion else {
            ring.removeAnimation(forKey: "orbit")
            return
        }
        guard ring.animation(forKey: "orbit") == nil else { return }
        let orbit = CABasicAnimation(keyPath: "transform.rotation.z")
        orbit.fromValue = 0
        orbit.toValue = 2 * Double.pi
        orbit.duration = 0.73
        orbit.repeatCount = .infinity
        orbit.timingFunction = CAMediaTimingFunction(name: .linear)
        ring.add(orbit, forKey: "orbit")
    }

    override func draw(_ rect: CGRect) {
        let fill: UIColor
        let ink: UIColor
        let symbol: UIImage?
        if isCancel {
            fill = isHighlighted ? palette.systemPressedFill : palette.dictationCancelFill
            ink = palette.textBase
            symbol = Self.cancelGlyph
        } else {
            switch phase {
            case .starting:
                fill = palette.dictationStartingFill
                ink = palette.dictationStartingInk
                symbol = nil
            case .processing:
                fill = palette.dictationProcessingFill
                ink = palette.dictationInk.withAlphaComponent(0.42)
                symbol = Self.doneGlyph
            default:
                fill = isHighlighted ? palette.dictationDiscPressed : palette.dictationDisc
                ink = palette.dictationInk
                symbol = Self.doneGlyph
            }
        }
        DictationStripAppearance.fill(bounds, with: fill)
        if let symbol {
            let mark = symbol.withTintColor(ink, renderingMode: .alwaysOriginal)
            mark.draw(at: CGPoint(x: bounds.midX - mark.size.width / 2, y: bounds.midY - mark.size.height / 2))
        } else {
            DictationStripAppearance.waveform(in: bounds, ink: ink)
        }
    }
}
