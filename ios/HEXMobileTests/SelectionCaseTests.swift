import UIKit
import XCTest
@testable import HEX

/// Caps lock on a selection: a double tap on Shift puts the selected text in capitals, Shift
/// again puts back what it was, and a selection all in capitals shows caps lock on.
@MainActor
final class SelectionCaseTests: XCTestCase {
    /// A field with a real selection: typing replaces it, as a host's does.
    private final class SelectingTarget: KeyboardTextTarget {
        private(set) var text: String
        private var start: Int
        private var length = 0
        var autocapitalizationType: UITextAutocapitalizationType? = .sentences
        var keyboardType: UIKeyboardType? = .default
        var returnKeyType: UIReturnKeyType? = .default
        var keyboardAppearance: UIKeyboardAppearance? = .default
        var smartQuotesType: UITextSmartQuotesType?
        var smartDashesType: UITextSmartDashesType?

        init(_ text: String) {
            self.text = text
            start = text.count
        }

        func select(_ word: String) {
            let range = try! XCTUnwrap(text.range(of: word))
            start = text.distance(from: text.startIndex, to: range.lowerBound)
            length = word.count
        }

        func moveCursor(to offset: Int) {
            start = offset
            length = 0
        }

        private func index(_ offset: Int) -> String.Index { text.index(text.startIndex, offsetBy: offset) }

        var documentContextBeforeInput: String? { String(text[..<index(start)]) }
        var documentContextAfterInput: String? { String(text[index(start + length)...]) }
        var hasText: Bool { !text.isEmpty }
        var selectedText: String? { length > 0 ? String(text[index(start)..<index(start + length)]) : nil }

        func insertText(_ inserted: String) {
            text.replaceSubrange(index(start)..<index(start + length), with: inserted)
            start += inserted.count
            length = 0
        }

        func deleteBackward() {
            if length > 0 {
                text.removeSubrange(index(start)..<index(start + length))
                length = 0
            } else if start > 0 {
                text.remove(at: index(start - 1))
                start -= 1
            }
        }

        func adjustTextPosition(byCharacterOffset offset: Int) {
            moveCursor(to: max(0, min(text.count, start + length + offset)))
        }
    }

    private var target: SelectingTarget!
    private var engine: FullKeyboardEngine!
    private var now: TimeInterval = 1_000

    private func makeEngine(_ text: String) {
        target = SelectingTarget(text)
        engine = FullKeyboardEngine(suggestionExecution: .immediate, target: target)
        engine.width = 402
        engine.clock = { [unowned self] in self.now }
        engine.configureForField()
    }

    private func tap(_ kind: KeyKind, after gap: TimeInterval = 0.1) {
        now += gap
        let frame = engine.layout.key(kind)!.frame
        let point = CGPoint(x: frame.midX, y: frame.midY)
        engine.touchBegan(id: 1, at: point)
        engine.touchEnded(id: 1, at: point)
        // The host echoes the edit.
        engine.textDidChange()
    }

    private func doubleTapShift() {
        tap(.shift, after: 0.6)
        tap(.shift, after: 0.1)
    }

    func testDoubleTappingShiftCapitalisesTheSelectionAndShiftTogglesItBack() {
        makeEngine("hello world and more")
        target.select("world and")
        engine.textDidChange()
        XCTAssertNotEqual(engine.shift.state, .locked)

        doubleTapShift()
        XCTAssertEqual(target.text, "hello WORLD AND more")
        XCTAssertEqual(engine.shift.state, .locked)
        XCTAssertEqual(target.documentContextBeforeInput, "hello WORLD AND", "the cursor after it")

        tap(.shift)
        XCTAssertEqual(target.text, "hello world and more", "caps lock off puts it back")
        XCTAssertNotEqual(engine.shift.state, .locked)

        doubleTapShift()
        XCTAssertEqual(target.text, "hello WORLD AND more", "and back again")
        tap(.shift)
        XCTAssertEqual(target.text, "hello world and more")
    }

    func testMixedCaseComesBackAsItWas() {
        makeEngine("ask NASA today")
        target.select("ask NASA")
        engine.textDidChange()
        doubleTapShift()
        XCTAssertEqual(target.text, "ASK NASA today")
        tap(.shift)
        XCTAssertEqual(target.text, "ask NASA today", "not lowercased: what you had")
    }

    func testASelectionAllInCapitalsShowsCapsLockAndOneTapTakesItOut() {
        makeEngine("Go team. GREAT WORK. BRAVO")
        target.select("GREAT WORK. BRAVO")
        engine.textDidChange()
        XCTAssertEqual(engine.shift.state, .locked, "caps lock shows on")

        tap(.shift)
        XCTAssertEqual(target.text, "Go team. Great work. Bravo", "a capital where each sentence starts")
        XCTAssertNotEqual(engine.shift.state, .locked)

        doubleTapShift()
        XCTAssertEqual(target.text, "Go team. GREAT WORK. BRAVO")

        // Mid-sentence: plain lowercase.
        makeEngine("we use the API daily")
        target.select("API")
        engine.textDidChange()
        tap(.shift)
        XCTAssertEqual(target.text, "we use the api daily")
    }

    func testCapsLockShownForASelectionGoesWithIt() {
        makeEngine("I like NASA a lot")
        target.select("NASA")
        engine.textDidChange()
        XCTAssertEqual(engine.shift.state, .locked)
        target.moveCursor(to: 2)
        engine.textDidChange()
        XCTAssertNotEqual(engine.shift.state, .locked, "nothing selected: off again")

        target.select("like")
        engine.textDidChange()
        XCTAssertNotEqual(engine.shift.state, .locked)
    }

    func testCapsLockFromAChangeEndsWhenTheCursorLeavesButNotWhenYouTypeOn() {
        makeEngine("say hi there")
        target.select("hi")
        engine.textDidChange()
        doubleTapShift()
        XCTAssertEqual(target.text, "say HI there")

        // Typing on after it: caps lock is yours.
        tap(.character("o"))
        XCTAssertEqual(target.text, "say HIO there")
        XCTAssertEqual(engine.shift.state, .locked)
        tap(.shift)
        XCTAssertEqual(target.text, "say HIO there", "no longer the changed text: Shift only turns caps lock off")

        // Moved away: off.
        makeEngine("say hi there")
        target.select("hi")
        engine.textDidChange()
        doubleTapShift()
        XCTAssertEqual(engine.shift.state, .locked)
        target.moveCursor(to: 0)
        engine.textDidChange()
        XCTAssertNotEqual(engine.shift.state, .locked)
    }

    func testWithoutASelectionShiftIsUnchanged() {
        makeEngine("hello")
        doubleTapShift()
        XCTAssertEqual(engine.shift.state, .locked)
        XCTAssertEqual(target.text, "hello")
        tap(.character("a"))
        XCTAssertEqual(target.text, "helloA")
    }
}
