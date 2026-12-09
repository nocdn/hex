import QuartzCore
import UIKit

/// Holding 123 (or ABC, or #+=) and resting on the 123 and #+= pages' own switch key turns
/// the page while the finger stays down, so a symbol on the other page is one slide away:
/// hold 123, rest on #+=, slide to a symbol, let go. Only a deliberate rest turns it: the
/// finger has to stay on the key's keycap (not the margin around it) for `pageHoverDwell`,
/// so a slide from 123 up to the symbols above crosses #+= without turning the page. After
/// a turn, the finger has to leave the key before it can turn the page back.
@MainActor
extension FullKeyboardEngine {
    static let pageHoverDwell: TimeInterval = 0.1

    /// The page a held 123/#+= touch at `point` would turn to by resting there: the page
    /// switch key between 123 and #+=, not ABC and not the page the press came from.
    func pageHoverTarget(for touch: ActiveTouch, at point: CGPoint) -> KeyboardLayer? {
        guard let returnLayer = touch.returnLayer, !touch.typedWhileHeld,
              let under = layout.hitTest(point), under.frame.contains(point),
              case .layerSwitch(let next) = under.kind,
              next != .letters, next != returnLayer, next != layerState.layer else { return nil }
        return next
    }

    /// Starts, keeps or clears the held touch's rest on a page switch key as it moves.
    func updatePageHover(_ touch: inout ActiveTouch, at point: CGPoint) {
        guard let target = pageHoverTarget(for: touch, at: point) else {
            touch.pageHover = nil
            touch.pageHoverSpent = false
            return
        }
        if touch.pageHover?.layer != target {
            touch.pageHover = PageHover(layer: target, since: clock())
            touch.pageHoverSpent = false
        }
    }

    /// When the rest is due: turns the page under the held finger. Returns whether it did.
    @discardableResult
    func completePageHover(forTouch id: Int) -> Bool {
        guard var touch = touches[id], let hover = touch.pageHover, !touch.pageHoverSpent,
              clock() - hover.since >= Self.pageHoverDwell - 0.005,
              pageHoverTarget(for: touch, at: touch.point) == hover.layer else { return false }
        layerState.switchTo(hover.layer)
        rebuildLayout(cause: "layer_hover")
        touch.hasSlid = true
        touch.slideKey = nil
        // The finger now rests on the new page's switch key: it has to leave before resting
        // there turns the page back.
        touch.pageHover = pageHoverTarget(for: touch, at: touch.point).map {
            PageHover(layer: $0, since: clock())
        }
        touch.pageHoverSpent = touch.pageHover != nil
        touches[id] = touch
        typingLog?.ui("layer_hover", [
            TypingLogField("id", .int(id)),
            TypingLogField("layer", .string(String(describing: hover.layer))),
        ])
        onSelectionStep?()
        onChange?()
        return true
    }
}
