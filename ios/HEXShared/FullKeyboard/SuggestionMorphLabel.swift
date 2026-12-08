import CoreText
import UIKit

/// Uses a normal label at rest. While text changes, the letters the old and new word start
/// with stay on screen and glide across to their new places as the word re-centres; every
/// other letter cross-fades where it stands, as Raycast's keyboard swaps its suggestions.
/// Nothing rises, sinks, scales or trades places. The text is drawn once per layout.
@MainActor
final class SuggestionMorphLabel: UILabel {
    private struct Piece {
        let letter: Character?
        let layer: CALayer
        var start: Sample?

        var sample: Sample {
            if let shown = layer.presentation() {
                return Sample(minX: shown.position.x - shown.bounds.width / 2, midY: shown.position.y, opacity: shown.opacity)
            }
            return start ?? Sample(minX: layer.frame.minX, midY: layer.position.y, opacity: layer.opacity)
        }
    }

    /// Where a letter is drawn now: its left edge, so a letter keeps its place whatever slice
    /// of padding the next drawing gives it.
    private struct Sample {
        let minX: CGFloat
        let midY: CGFloat
        let opacity: Float
    }

    /// Measured from Raycast's keyboard at 60 fps: the shared letters settle in about six
    /// frames, and the two words overlap for about five.
    static let glideDuration: CFTimeInterval = 0.1
    static let fadeInDuration: CFTimeInterval = 0.09
    static let fadeOutDuration: CFTimeInterval = 0.08
    static let reducedFadeDuration: CFTimeInterval = 0.09
    private var overlay: CALayer?
    private var arriving: [Piece] = []
    /// Letters of an earlier word still fading out; a quick keystroke lets them finish.
    private var departing: [CALayer] = []
    var isMorphing: Bool { overlay != nil }
    var displayedMinX: CGFloat { arriving.first?.layer.presentation()?.frame.minX ?? frame.minX }

    /// `matchesLetters` false cross-fades the whole word, as when the slot changes what it
    /// shows (a word for the Undo pill).
    func replaceText(_ value: String?, animated: Bool, matchesLetters: Bool = true, updateStyle: () -> Void) {
        let changed = text != value
        let container = superview
        // A word that cannot carry letters over is drawn, and cross-faded, as one image.
        let splits = matchesLetters && !StripMotion.reduced
        let animate = changed && animated && window != nil && container != nil
        let oldFont = font
        let oldColor = textColor
        let oldMidY = frame.midY
        let old = animate ? (isMorphing ? arriving : pieces(split: splits)) : []

        if changed {
            text = value
            isHidden = value == nil
        }
        updateStyle()
        guard animate, let container else {
            if !animated || changed { finishMorph() }
            return
        }

        container.layoutIfNeeded()
        let next = pieces(split: splits)
        // Only letters drawn the same way, on the same line, can carry over.
        var shared = 0
        if splits, font == oldFont, abs(frame.midY - oldMidY) < 0.5 {
            while shared < min(old.count, next.count), let letter = old[shared].letter, letter == next[shared].letter {
                shared += 1
            }
        }
        transition(from: old, to: next, sharing: shared, recolors: textColor != oldColor, in: container.layer)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { finishMorph() }
    }

    func finishMorph() {
        guard let overlay else { return }
        self.overlay = nil
        arriving = []
        departing = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlay.removeFromSuperlayer()
        layer.opacity = 1
        CATransaction.commit()
    }

    private func pieces(split: Bool) -> [Piece] {
        guard let text, !text.isEmpty, !bounds.isEmpty else { return [] }
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1, traitCollection.displayScale)
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            drawText(in: bounds)
        }
        guard let bitmap = image.cgImage else { return [] }

        let slices = split ? slices(for: text, scale: format.scale) : []
        let width = CGFloat(bitmap.width) / format.scale
        let height = CGFloat(bitmap.height) / format.scale
        let parts: [(Character?, Range<CGFloat>)] = slices.isEmpty ? [(nil, 0..<width)] : slices.map {
            ($0.0, $0.1.clamped(to: 0..<width))
        }
        return parts.map { letter, span in
            let tile = CALayer()
            tile.contents = bitmap
            tile.contentsScale = format.scale
            tile.contentsRect = CGRect(x: span.lowerBound / width, y: 0, width: (span.upperBound - span.lowerBound) / width, height: 1)
            tile.frame = CGRect(x: frame.minX + span.lowerBound, y: frame.minY, width: span.upperBound - span.lowerBound, height: height)
            return Piece(letter: letter, layer: tile)
        }
    }

    private func slices(for text: String, scale: CGFloat) -> [(Character, Range<CGFloat>)] {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font as Any]))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        // Keep truncated, right-to-left and joined glyph runs shaped as a single image.
        guard width <= bounds.width, CTLineGetGlyphCount(line) == text.count,
              let runs = CTLineGetGlyphRuns(line) as? [CTRun],
              runs.allSatisfy({ !CTRunGetStatus($0).contains(.rightToLeft) }) else { return [] }

        let inset = (bounds.width - width) / 2
        let end = text.utf16.count
        var offset = 0
        var left: CGFloat = 0
        var result: [(Character, Range<CGFloat>)] = []
        for letter in text {
            offset += String(letter).utf16.count
            let x = CTLineGetOffsetForStringIndex(line, offset, nil)
            let right = offset == end ? bounds.width : ((inset + x) * scale).rounded() / scale
            guard right > left, right <= bounds.width else { return [] }
            result.append((letter, left..<right))
            left = right
        }
        return result
    }

    /// The first `shared` letters of `old` become those of `next`, gliding across from where
    /// they are; with `recolors` (the word moved into or out of a pill) the old drawing glides
    /// along and fades under the new one. The rest of `old` fades out in place and the rest of
    /// `next` fades in in place.
    private func transition(from old: [Piece], to next: [Piece], sharing shared: Int, recolors: Bool, in parent: CALayer) {
        // Read presentation values before detaching the old overlay so a fast keystroke can
        // take over moving letters from where they are now.
        let starts = old.map(\.sample)
        let leaving = departing.map { tile -> (CALayer, Sample) in
            let shown = tile.presentation() ?? tile
            return (tile, Sample(minX: shown.frame.minX, midY: shown.position.y, opacity: shown.opacity))
        }
        finishMorph()
        guard !old.isEmpty || !next.isEmpty else { return }

        let overlay = CALayer()
        overlay.frame = parent.bounds
        overlay.masksToBounds = true
        self.overlay = overlay
        arriving = next

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak overlay] in
            DispatchQueue.main.async {
                guard let self, let overlay, self.overlay === overlay else { return }
                self.finishMorph()
            }
        }
        parent.addSublayer(overlay)
        layer.opacity = 0

        let reduced = StripMotion.reduced
        let fadeOut = reduced ? Self.reducedFadeDuration : Self.fadeOutDuration
        let fadeIn = reduced ? Self.reducedFadeDuration : Self.fadeInDuration

        for (tile, start) in leaving where start.opacity > 0.01 {
            tile.removeAllAnimations()
            overlay.addSublayer(tile)
            Self.place(tile, minX: start.minX, midY: start.midY)
            tile.opacity = 0
            Self.animate(tile, key: "opacity", from: start.opacity, to: 0, duration: fadeOut * Double(start.opacity))
            departing.append(tile)
        }

        for i in old.indices where i >= shared || recolors {
            let tile = old[i].layer
            let start = starts[i]
            tile.removeAllAnimations()
            overlay.addSublayer(tile)
            Self.place(tile, minX: start.minX, midY: start.midY)
            if i < shared {
                let from = tile.position
                Self.place(tile, minX: next[i].layer.frame.minX, midY: start.midY)
                Self.animate(tile, key: "position", from: from, to: tile.position, duration: Self.glideDuration)
            }
            tile.opacity = 0
            Self.animate(tile, key: "opacity", from: start.opacity, to: 0, duration: fadeOut)
            departing.append(tile)
        }

        for (i, piece) in next.enumerated() {
            let tile = piece.layer
            overlay.addSublayer(tile)
            guard i < shared else {
                arriving[i].start = Sample(minX: tile.frame.minX, midY: tile.position.y, opacity: 0)
                Self.animate(tile, key: "opacity", from: Float(0), to: tile.opacity, duration: fadeIn)
                continue
            }
            let start = starts[i]
            let from = CGPoint(x: start.minX + tile.bounds.width / 2, y: tile.position.y)
            let opacity = recolors ? 0 : start.opacity
            arriving[i].start = Sample(minX: start.minX, midY: tile.position.y, opacity: opacity)
            Self.animate(tile, key: "position", from: from, to: tile.position, duration: Self.glideDuration)
            Self.animate(tile, key: "opacity", from: opacity, to: tile.opacity, duration: fadeIn)
        }
        CATransaction.commit()
    }

    private static func place(_ tile: CALayer, minX: CGFloat, midY: CGFloat) {
        tile.position = CGPoint(x: minX + tile.bounds.width / 2, y: midY)
    }

    private static func animate<Value: Equatable>(
        _ layer: CALayer, key: String, from: Value, to: Value, duration: CFTimeInterval
    ) {
        guard from != to, duration > 0 else { return }
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: key)
    }
}
