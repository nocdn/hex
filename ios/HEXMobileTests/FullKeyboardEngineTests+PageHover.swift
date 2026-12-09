import UIKit
import XCTest
@testable import HEX

/// Holding 123 and resting on #+= turns the page under the held finger.
@MainActor
extension FullKeyboardEngineTests {
    func testResting123OnTheSymbolsKeyTurnsThePageForASlidSymbol() throws {
        down(1, .layerSwitch(.numbers))
        XCTAssertEqual(engine.layerState.layer, .numbers)

        // Slide onto #+= and rest there.
        engine.touchMoved(id: 1, to: point(.layerSwitch(.symbols)))
        XCTAssertEqual(engine.touches[1]?.pageHover?.layer, .symbols)
        XCTAssertTrue(engine.pressedKinds.contains(.layerSwitch(.symbols)), "#+= shows pressed while rested on")
        now += 0.05
        XCTAssertFalse(engine.completePageHover(forTouch: 1), "not yet: a rest, not a pass")
        XCTAssertEqual(engine.layerState.layer, .numbers)
        now += FullKeyboardEngine.pageHoverDwell
        XCTAssertTrue(engine.completePageHover(forTouch: 1))
        XCTAssertEqual(engine.layerState.layer, .symbols)
        XCTAssertEqual(engine.pressedKinds, [.layerSwitch(.numbers)], "only the key under the finger shows pressed")

        // Slide on to a symbol and let go: it types and goes back to the letters.
        let hash = point(.character("#"))
        engine.touchMoved(id: 1, to: hash)
        XCTAssertEqual(engine.pressedKinds, [.character("#")])
        engine.touchEnded(id: 1, at: hash)
        XCTAssertEqual(target.text, "#")
        XCTAssertEqual(engine.layerState.layer, .letters)
    }

    func testPassingOverTheSymbolsKeyKeepsTheNumbers() throws {
        down(1, .layerSwitch(.numbers))
        engine.touchMoved(id: 1, to: point(.layerSwitch(.symbols)))
        now += 0.05
        let paren = point(.character("("))
        engine.touchMoved(id: 1, to: paren)
        XCTAssertNil(engine.touches[1]?.pageHover)
        now += 1
        XCTAssertFalse(engine.completePageHover(forTouch: 1), "a pass over #+= doesn't turn the page")
        XCTAssertEqual(engine.layerState.layer, .numbers)
        engine.touchEnded(id: 1, at: paren)
        XCTAssertEqual(target.text, "(")
        XCTAssertEqual(engine.layerState.layer, .letters)
    }

    func testOnlyTheSymbolsKeysCapTurnsThePageNotItsMargin() throws {
        down(1, .layerSwitch(.numbers))
        let symbols = try XCTUnwrap(engine.layout.key(.layerSwitch(.symbols)))
        let margin = CGPoint(x: (symbols.hitFrame.minX + symbols.frame.minX) / 2, y: symbols.frame.midY)
        XCTAssertTrue(symbols.hitFrame.contains(margin))
        XCTAssertFalse(symbols.frame.contains(margin))
        engine.touchMoved(id: 1, to: margin)
        XCTAssertNil(engine.touches[1]?.pageHover)
        engine.touchCancelled(id: 1)
    }

    func testTheTurnedPageStaysUntilTheFingerLeavesAndRestsAgain() throws {
        down(1, .layerSwitch(.numbers))
        engine.touchMoved(id: 1, to: point(.layerSwitch(.symbols)))
        now += FullKeyboardEngine.pageHoverDwell
        XCTAssertTrue(engine.completePageHover(forTouch: 1))
        XCTAssertEqual(engine.layerState.layer, .symbols)

        // Still on the same spot, now the symbols page's 123 key: no flip back.
        let back = point(.layerSwitch(.numbers))
        engine.touchMoved(id: 1, to: back)
        now += 1
        XCTAssertFalse(engine.completePageHover(forTouch: 1))
        XCTAssertEqual(engine.layerState.layer, .symbols)

        // Leave and rest on it again: back to the numbers.
        engine.touchMoved(id: 1, to: point(.character("#")))
        engine.touchMoved(id: 1, to: back)
        now += FullKeyboardEngine.pageHoverDwell
        XCTAssertTrue(engine.completePageHover(forTouch: 1))
        XCTAssertEqual(engine.layerState.layer, .numbers)
        engine.touchCancelled(id: 1)
    }

    func testATapOnThe123KeyStillJustTurnsThePage() throws {
        tap(.layerSwitch(.numbers))
        XCTAssertEqual(engine.layerState.layer, .numbers)
        tap(.layerSwitch(.symbols))
        XCTAssertEqual(engine.layerState.layer, .symbols)
        XCTAssertEqual(target.text, "")
    }
}
