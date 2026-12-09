import UIKit

/// Caps lock on a selection. With text selected in the field, a double tap on Shift (caps lock
/// on) puts the selection in capitals; Shift again (caps lock off) puts back what it was. A
/// selection that is all capitals already shows caps lock on, so one tap takes it out of them.
///
/// A keyboard can read the host's selection (`selectedText`) but can't select anything, so the
/// new text replaces the selection and the cursor is left after it. While the cursor stays
/// there with the text unchanged, Shift keeps toggling it, back and forth: caps lock on writes
/// it in capitals, off writes what you had (or, for text that was all capitals to begin with,
/// lowercase with capitals where a sentence starts). Select it again and the same holds.
nonisolated struct SelectionCaseState: Equatable, Sendable {
    /// Text whose case Shift changed, right before the cursor.
    struct Change: Equatable, Sendable {
        /// The text as it was before its first change.
        let original: String
        /// What the field shows now.
        var current: String
        /// The text before the cursor right after the change, `current` at its end.
        var anchor: String

        static let anchorTail = 64

        /// Whether the cursor is right after `current`, with the same text before it.
        func isAtEnd(of before: String?) -> Bool {
            guard let before else { return false }
            let plainBefore = SmartPunctuation.plain(before)
            let plainAnchor = SmartPunctuation.plain(anchor)
            guard plainBefore.hasSuffix(SmartPunctuation.plain(current)) else { return false }
            let tail = min(Self.anchorTail, plainAnchor.count, plainBefore.count)
            return tail >= current.count && plainBefore.suffix(tail) == plainAnchor.suffix(tail)
        }
    }

    /// Why caps lock is on when the keyboard turned it on or kept it for a selection.
    enum Lock: Equatable, Sendable {
        /// The selection is all capitals: shown, not chosen. Goes off with the selection.
        case shownForSelection
        /// Caps lock put text in capitals: goes off when the cursor leaves it, and stays yours
        /// when you type on after it.
        case converted
    }

    var change: Change?
    var lock: Lock?
}

@MainActor
extension FullKeyboardEngine {
    /// Letters decide, and they must have case: "HELLO, WORLD!" is all capitals, "123" or "你好"
    /// isn't.
    static func isAllCapitals(_ text: String) -> Bool {
        text.contains(where: { $0.isLetter && $0.isCased }) && text == text.uppercased()
    }

    /// The selection or the cursor moved, or the text changed. A selection all in capitals shows
    /// caps lock on; leaving one, or text whose case Shift changed, takes it off again unless
    /// you typed on after it (`ownEdit`).
    func syncSelectionCase(ownEdit: Bool) {
        guard field.takesWords, !isSelectionActive else { return }
        let before = shift.state
        let selected = target.selectedText ?? ""
        if !selected.isEmpty {
            if let change = selectionCase.change, change.current != selected {
                selectionCase.change = nil
            }
            if Self.isAllCapitals(selected) {
                if shift.state != .locked {
                    shift.setLocked(true)
                    selectionCase.lock = .shownForSelection
                }
            } else if shift.state == .locked, selectionCase.lock != nil {
                unlockSelectionCase()
            }
        } else if let change = selectionCase.change, change.isAtEnd(of: typingContext ?? textBefore) {
            // Still right after the text Shift changed: Shift keeps toggling it.
        } else {
            selectionCase.change = nil
            switch selectionCase.lock {
            case .shownForSelection?:
                unlockSelectionCase()
            case .converted?:
                if ownEdit {
                    selectionCase.lock = nil
                } else {
                    unlockSelectionCase()
                }
            case nil:
                break
            }
        }
        if shift.state != before {
            logState("selection_case")
            onChange?()
        }
    }

    private func unlockSelectionCase() {
        selectionCase.lock = nil
        guard shift.state == .locked else { return }
        shift.setLocked(false)
        refreshAutoCapitalization()
    }

    /// Shift went down: caps lock on puts the selection (or the text Shift just changed) in
    /// capitals, and off puts back what it was.
    func shiftChangedCaseOfSelection(from was: ShiftState) {
        guard field.takesWords, !isSelectionActive, was != shift.state else { return }
        let capitals: Bool
        if shift.state == .locked {
            capitals = true
        } else if was == .locked {
            capitals = false
        } else {
            return
        }
        let selected = target.selectedText ?? ""
        if !selected.isEmpty {
            guard selected.contains(where: { $0.isLetter && $0.isCased }),
                  Self.isAllCapitals(selected) != capitals else {
                if !capitals { selectionCase.lock = nil }
                return
            }
            let original = selectionCase.change.flatMap { $0.current == selected ? $0.original : nil } ?? selected
            replaceCase(of: selected, original: original, capitals: capitals, selection: true)
        } else if let change = selectionCase.change, change.isAtEnd(of: typingContext ?? textBefore),
                  Self.isAllCapitals(change.current) != capitals {
            replaceCase(of: change.current, original: change.original, capitals: capitals, selection: false)
        } else if !capitals, selectionCase.lock != nil {
            selectionCase.lock = nil
        }
    }

    /// Writes `original` in capitals, or back as it was, in place of `text`: the selection, or
    /// the same many characters before the cursor.
    private func replaceCase(of text: String, original: String, capitals: Bool, selection: Bool) {
        commitHangulComposition()
        let hostBefore = typingContext ?? textBefore ?? ""
        let prefix = selection ? hostBefore : String(hostBefore.dropLast(text.count))
        let replacement = capitals ? original.uppercased() : uncapitalized(original, after: prefix)
        guard replacement != text else { return }
        typingLog?.edit("case_change", [
            TypingLogField("deleted", .string(text)),
            TypingLogField("inserted", .string(replacement)),
            TypingLogField("src", .string(selection ? "selection" : "cursor")),
            TypingLogField("capitals", .bool(capitals)),
        ])
        rememberTypingContext(before: prefix, inserted: replacement)
        withOwnEdit {
            if !selection {
                for _ in 0..<text.count { target.deleteBackward() }
            }
            target.insertText(replacement)
        }
        tokenTaps.removeAll()
        finishedWord = nil
        stagedOwnWord = nil
        swipedWord = nil
        retroactiveRepair.cursorMoved()
        autocorrect.forgetCorrection()
        selectionCase.change = SelectionCaseState.Change(
            original: original,
            current: replacement,
            anchor: prefix + replacement
        )
        selectionCase.lock = capitals ? .converted : nil
        didEdit()
    }

    /// `original` out of capitals: as it was when it wasn't all capitals, else lowercase with a
    /// capital wherever the field would start one (a sentence's first letter).
    func uncapitalized(_ original: String, after prefix: String) -> String {
        guard Self.isAllCapitals(original) else { return original }
        let mode = autoCapitalizationMode == .allCharacters ? .none : autoCapitalizationMode
        var out = ""
        for character in original.lowercased() {
            if character.isLetter,
               AutoCapitalization.shouldCapitalize(mode: mode, before: prefix + out, hasText: true, language: layout.language) {
                out += character.uppercased()
            } else {
                out.append(character)
            }
        }
        return out
    }
}
