import UIKit

/// The same round face anchors the idle key and the recorder's ready,
/// listening and processing states.
enum DictationStripAppearance {
    /// 30 pt, about a sixth under the 36 pt face it had.
    static let diameter: CGFloat = 30
    /// The face the waveform's bars are drawn for; a smaller face draws them smaller.
    private static let waveformFace: CGFloat = 36

    static func disc(in cap: CGRect, centeredAt y: CGFloat, diameter: CGFloat) -> CGRect {
        let side = min(cap.width, diameter)
        return CGRect(x: cap.midX - side / 2, y: y - side / 2, width: side, height: side)
    }

    static func fill(_ rect: CGRect, with color: UIColor) {
        color.setFill()
        UIBezierPath(ovalIn: rect).fill()
    }

    static func waveform(in rect: CGRect, ink: UIColor, centerInk: UIColor? = nil) {
        let scale = min(1, rect.width / waveformFace)
        let heights: [CGFloat] = [4.5, 8.5, 16.5, 11.5, 7]
        for (index, height) in heights.enumerated() {
            let x = rect.midX + CGFloat(index - heights.count / 2) * 3.7 * scale
            let width = 1.8 * scale
            let bar = CGRect(x: x - width / 2, y: rect.midY - height * scale / 2, width: width, height: height * scale)
            (index == heights.count / 2 ? centerInk ?? ink : ink).setFill()
            UIBezierPath(roundedRect: bar, cornerRadius: width / 2).fill()
        }
    }
}

extension FullKeyboardPalette {
    var dictationDisc: UIColor { textBase }
    var dictationInk: UIColor { isDark ? .black : .white }
    var dictationDiscPressed: UIColor { textBase.withAlphaComponent(0.76) }
    /// On the dark glass the light palette's faint tints vanish, so dark mode lifts them: ✕
    /// as light as a key, the starting disc and its bars, and the transcribing disc behind ✓.
    var dictationCancelFill: UIColor { textBase.withAlphaComponent(isDark ? 0.18 : 0.11) }
    var dictationStartingFill: UIColor { textBase.withAlphaComponent(isDark ? 0.2 : 0.14) }
    var dictationStartingInk: UIColor { textBase.withAlphaComponent(isDark ? 0.5 : 0.32) }
    var dictationProcessingFill: UIColor { textBase.withAlphaComponent(isDark ? 0.55 : 0.49) }
}

extension KeyboardMetrics {
    var dictationDiscDiameter: CGFloat {
        min(DictationStripAppearance.diameter, stripLineBand.height)
    }
}
