import UIKit

/// One tappable suggestion and its capsule. Accessibility follows the current word. A revert
/// draws as Raycast's Undo pill: a small "Undo ↶" over the word you typed, in the capsule an
/// autocorrection uses. The capsule fades and resizes with the words it holds; it has iOS's
/// continuous corners and keeps 4 pt in from its cell's sides, clear of the dividers.
@MainActor
final class KeyboardStripSlot: UIControl {
    var inSystemPlatter = true { didSet { if inSystemPlatter != oldValue { updateVisuals() } } }
    var pillInset: CGFloat = 0.5 { didSet { if pillInset != oldValue { setNeedsLayout() } } }
    var textCenterY: CGFloat? { didSet { if textCenterY != oldValue { setNeedsLayout() } } }
    var chipHeight: CGFloat? { didSet { if chipHeight != oldValue { setNeedsLayout() } } }
    /// Apple's bar: the bubble fills the slot across, from `pillInset` down `chipHeight`.
    var fillsCell = false { didSet { if fillsCell != oldValue { setNeedsLayout() } } }

    private static let chipPadding: CGFloat = 12
    /// How far the capsule keeps in from its cell's sides, so its ends stay clear of the
    /// dividers between the cells (3 to 4 pt, as a divider stands at one cell's edge).
    private static let pillSideInset: CGFloat = 4
    /// iOS's continuous ("smoothed") corners reach this many radii along each edge.
    private static let continuousCornerReach: CGFloat = 1.52866
    private static let wordFont = UIFont.systemFont(ofSize: 17, weight: .regular)
    private static let smallWordFont = UIFont.systemFont(ofSize: 15, weight: .regular)
    private static let emojiFont = UIFont.systemFont(ofSize: 22, weight: .regular)
    /// The Undo pill's two lines: the word you typed, a size under the strip's words, under a
    /// small "Undo ↶" in fainter ink.
    private static let revertWordFont = UIFont.systemFont(ofSize: 16, weight: .regular)
    private static let smallRevertWordFont = UIFont.systemFont(ofSize: 14, weight: .regular)
    private static let undoFont = UIFont.systemFont(ofSize: 10.5, weight: .medium)
    private static let undoInkAlpha: CGFloat = 0.62
    /// From "Undo"'s baseline to the top of the word's capitals, so the pair reads as one label.
    private static let undoLineGap: CGFloat = 3.5
    /// The least room above "Undo" and below the word, where Apple's 38 pt bubble isn't drawn.
    private static let undoPillPadding: CGFloat = 5

    /// How long a slot is held before it acts (`KeyboardStripView.onHoldSuggestion`): the Undo
    /// pill sooner, as it puts back what you typed just this once; a word as long as a long press.
    static let revertHoldDelay: TimeInterval = 0.3
    static let wordHoldDelay: TimeInterval = 0.5
    /// The slot's hold, whose delay follows what the slot shows.
    let holdRecognizer = UILongPressGestureRecognizer()

    private(set) var suggestion: KeyboardSuggestion?
    private var palette = FullKeyboardPalette(isDark: false)
    private let pillView = UIView()
    private let label = SuggestionMorphLabel()
    private var undoLabel: UILabel?
    /// Set while a change animates: the capsule and the Undo line fade and resize with it.
    private var animatesChrome = false
    private var showsPill = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isAccessibilityElement = false
        isUserInteractionEnabled = false
        accessibilityTraits = .button

        holdRecognizer.minimumPressDuration = Self.wordHoldDelay
        addGestureRecognizer(holdRecognizer)

        pillView.isUserInteractionEnabled = false
        pillView.alpha = 0
        // iOS's continuous corners, as its own buttons and icons have, not a circle's arcs.
        pillView.layer.cornerCurve = .continuous
        addSubview(pillView)

        label.isUserInteractionEnabled = false
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.isHidden = true
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var bounds: CGRect {
        didSet { if bounds.size != oldValue.size { finishChrome() } }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            finishChrome()
            updateVisuals()
            setNeedsLayout()
        }
    }

    func configure(with suggestion: KeyboardSuggestion?, palette: FullKeyboardPalette, animated: Bool) {
        let wasRevert = self.suggestion?.kind == .revert
        let isRevert = suggestion?.kind == .revert
        self.suggestion = suggestion
        self.palette = palette
        isAccessibilityElement = suggestion != nil
        isUserInteractionEnabled = suggestion != nil
        accessibilityLabel = isRevert
            ? String(localized: "Undo autocorrection: \(suggestion?.displayText ?? "")")
            : suggestion?.displayText
        accessibilityHint = isRevert ? String(localized: "Puts back what you typed") : nil
        holdRecognizer.minimumPressDuration = isRevert ? Self.revertHoldDelay : Self.wordHoldDelay
        if isRevert, undoLabel == nil { makeUndoLabel() }

        animatesChrome = animated && window != nil
        defer { animatesChrome = false }
        // Into or out of the Undo pill the whole word cross-fades; its letters never carry over.
        label.replaceText(suggestion?.displayText, animated: animated, matchesLetters: wasRevert == isRevert) {
            updateVisuals()
            setNeedsLayout()
        }
        if !animated { layoutIfNeeded() }
    }

    /// Leave the last word painted while its replacement is calculated.
    func retainPendingSuggestion() {
        isAccessibilityElement = false
        isUserInteractionEnabled = false
    }

    func finishTextTransition() {
        if suggestion != nil, !isUserInteractionEnabled {
            configure(with: nil, palette: palette, animated: false)
        } else {
            finishChrome()
        }
    }

    func applyPalette(_ palette: FullKeyboardPalette) {
        self.palette = palette
        finishChrome()
        updateVisuals()
    }

    private func finishChrome() {
        label.finishMorph()
        pillView.layer.removeAllAnimations()
        undoLabel?.layer.removeAllAnimations()
    }

    private func makeUndoLabel() {
        let undo = UILabel()
        undo.isUserInteractionEnabled = false
        undo.textAlignment = .center
        undo.alpha = 0
        undo.isAccessibilityElement = false
        insertSubview(undo, belowSubview: label)
        undoLabel = undo
    }

    private static func bubbled(_ suggestion: KeyboardSuggestion) -> Bool {
        suggestion.willAutoReplace || suggestion.kind == .revert
    }

    private func updateVisuals() {
        let isRevert = suggestion?.kind == .revert
        showsPill = suggestion.map { Self.bubbled($0) || isHighlighted } ?? false
        if showsPill {
            pillView.backgroundColor = isHighlighted ? palette.stripPillPressedFill : palette.stripPillFill
        }
        let ink = showsPill ? palette.stripPillText : palette.stripText
        if suggestion != nil { label.textColor = ink }
        if isRevert, let undoLabel { undoLabel.attributedText = Self.undoText(ink: ink.withAlphaComponent(Self.undoInkAlpha)) }
        fade(pillView, to: showsPill ? 1 : 0)
        if let undoLabel { fade(undoLabel, to: isRevert ? 1 : 0) }
    }

    /// "Undo" and the back arrow, as one line. The arrow sits on the middle of the capitals,
    /// so it never makes the line taller than the word.
    private static func undoText(ink: UIColor) -> NSAttributedString {
        let text = NSMutableAttributedString(
            string: String(localized: "Undo") + " ",
            attributes: [.font: undoFont, .foregroundColor: ink]
        )
        let arrow = undoArrow(ink: ink)
        let attachment = NSTextAttachment(image: arrow)
        attachment.bounds = CGRect(
            x: 0, y: ((undoFont.capHeight - arrow.size.height) / 2 * 4).rounded() / 4,
            width: arrow.size.width, height: arrow.size.height
        )
        // In "Undo"'s font too: on its own the attachment's character would take a 12 pt
        // fallback's taller line.
        let arrowText = NSMutableAttributedString(attachment: attachment)
        arrowText.addAttributes([.font: undoFont, .foregroundColor: ink], range: NSRange(location: 0, length: arrowText.length))
        text.append(arrowText)
        return text
    }

    /// Raycast's back arrow, smaller than the capitals beside it: a line that leaves an arrowhead
    /// pointing back, turns down around a small loop and runs back under itself. The head's two
    /// arms are short, so the turn reads first.
    static func undoArrow(ink: UIColor) -> UIImage {
        let stroke: CGFloat = 1.1
        let radius: CGFloat = 1.95
        let run: CGFloat = 3.3
        let arm: CGFloat = 1.45
        let tail: CGFloat = 1.2
        let reach = arm * 0.7071
        let pad = stroke / 2
        let size = CGSize(width: run + radius + 2 * pad, height: 2 * radius + reach + 2 * pad)
        let tip = CGPoint(x: pad, y: pad + reach)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: tip.x + reach, y: tip.y - reach))
            path.addLine(to: tip)
            path.addLine(to: CGPoint(x: tip.x + reach, y: tip.y + reach))
            path.move(to: tip)
            path.addLine(to: CGPoint(x: tip.x + run, y: tip.y))
            path.addArc(
                withCenter: CGPoint(x: tip.x + run, y: tip.y + radius), radius: radius,
                startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: true
            )
            path.addLine(to: CGPoint(x: tip.x + tail, y: tip.y + 2 * radius))
            path.lineWidth = stroke
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            ink.setStroke()
            path.stroke()
        }
    }

    private func fade(_ view: UIView, to alpha: CGFloat) {
        guard view.alpha != alpha else { return }
        guard animatesChrome else {
            view.layer.removeAnimation(forKey: "opacity")
            view.alpha = alpha
            return
        }
        let reduced = StripMotion.reduced
        let duration = reduced ? SuggestionMorphLabel.reducedFadeDuration
            : (alpha > 0 ? SuggestionMorphLabel.fadeInDuration : SuggestionMorphLabel.fadeOutDuration)
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction]) {
            view.alpha = alpha
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let suggestion, bounds.width > 0 else { return }
        let midY = textCenterY ?? bounds.height * 0.5
        let isRevert = suggestion.kind == .revert
        let maxTextW = max(20, bounds.width - 2 * Self.pillSideInset - 6)

        let primaryFont = suggestion.kind == .emoji ? Self.emojiFont : (isRevert ? Self.revertWordFont : Self.wordFont)
        label.font = primaryFont
        var measured = label.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: bounds.height))
        if suggestion.kind != .emoji, measured.width > maxTextW {
            label.font = isRevert ? Self.smallRevertWordFont : Self.smallWordFont
            measured = label.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: bounds.height))
        }
        let wordW = min(maxTextW, ceil(measured.width))
        let wordH = ceil(measured.height)
        let wordX = bounds.width / 2 - wordW / 2
        var contentW = wordW
        var contentH = wordH

        if isRevert, let undoLabel, let wordFont = label.font {
            // Placed by their ink, not their line boxes: "Undo"'s capitals and the word's
            // baseline sit as far in from the capsule's top as from its bottom.
            let undoW = min(maxTextW, ceil(undoLabel.sizeThatFits(CGSize(width: maxTextW, height: bounds.height)).width))
            let undoFont = Self.undoFont
            let blockH = undoFont.capHeight + Self.undoLineGap + wordFont.capHeight
            let capTop = midY - blockH / 2
            undoLabel.frame = CGRect(
                x: bounds.width / 2 - undoW / 2, y: pixelRounded(capTop + undoFont.capHeight - undoFont.ascender),
                width: undoW, height: pixelCeiled(undoFont.lineHeight)
            )
            label.frame = CGRect(
                x: wordX, y: pixelRounded(capTop + blockH - wordFont.ascender),
                width: wordW, height: pixelCeiled(wordFont.lineHeight)
            )
            contentW = max(wordW, undoW)
            contentH = blockH + 2 * Self.undoPillPadding
        } else {
            label.frame = CGRect(x: wordX, y: midY - wordH / 2, width: wordW, height: wordH)
            // The Undo line fades where it stood.
        }

        guard showsPill else { return }
        // A chip too short for the Undo pill's two lines grows to hold them.
        let chipH = max(chipHeight ?? max(22, bounds.height - 2 * pillInset), isRevert ? min(bounds.height, contentH) : 0)
        let room = max(0, bounds.width - 2 * Self.pillSideInset)
        let chipW = min(room, contentW + 2 * Self.chipPadding)
        let chip = fillsCell
            ? CGRect(x: Self.pillSideInset, y: midY - chipH / 2, width: room, height: chipH)
            : CGRect(
                x: max(Self.pillSideInset, min(bounds.width - Self.pillSideInset - chipW, bounds.width / 2 - chipW / 2)),
                y: midY - chipH / 2,
                width: chipW,
                height: chipH
            )
        guard chip != pillView.frame else { return }
        // A capsule already on screen follows its word's new width; one coming in starts there.
        let glides = animatesChrome && pillView.alpha > 0 && !pillView.frame.isEmpty && !StripMotion.reduced
        let apply = {
            self.pillView.frame = chip
            // The largest radius whose smoothing iOS draws whole: the corners meet halfway
            // down the ends, so the capsule keeps its round ends without a circle's kink.
            self.pillView.layer.cornerRadius = min(chip.height, chip.width) / 2 / Self.continuousCornerReach
        }
        if glides {
            UIView.animate(
                withDuration: SuggestionMorphLabel.glideDuration, delay: 0,
                options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction], animations: apply
            )
        } else {
            UIView.performWithoutAnimation(apply)
        }
    }

    private func pixelRounded(_ value: CGFloat) -> CGFloat {
        let scale = max(1, traitCollection.displayScale)
        return (value * scale).rounded() / scale
    }

    /// A label this tall draws its line from its top: UILabel centres a line it measures to
    /// whole pixels.
    private func pixelCeiled(_ value: CGFloat) -> CGFloat {
        let scale = max(1, traitCollection.displayScale)
        return (value * scale).rounded(.up) / scale
    }

    func debugSample() -> (Double, Double) {
        let x = suggestion == nil ? -1 : Double(label.displayedMinX + frame.minX)
        return (label.isMorphing ? 0 : 1, x)
    }
}
