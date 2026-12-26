import UIKit

/// Undo for an autocorrection, in the strip's middle slot as an "Undo" pill over what you typed
/// (`KeyboardSuggestion.Kind.revert`, drawn by `KeyboardStripSlot`), as Raycast's keyboard
/// offers it: right after the space or mark that finished the corrected word, until the next
/// word starts. Tapping it puts back what you typed and keeps that space or mark. Delete after
/// an autocorrection also takes only the space or mark after it, as Apple's keyboard does
/// (black box, iOS 27.2), and the pill then puts back what you typed without it; space after
/// that keeps it. For a retroactive `t-1` repair, both 1-tap Backspace and the strip's revert
/// pill immediately restore `w_{t-1}` while preserving `w_t` and suppressing re-flipping in
/// the current session.
@MainActor
extension FullKeyboardEngine {
    /// `suggestions` with the revert first (the strip draws it in the middle slot), in place of
    /// the word as it reads, while the cursor is right after the latest autocorrection, or the
    /// space or mark that finished it, or a retroactive `t-1` repair.
    func offeringRevert(_ suggestions: [KeyboardSuggestion]) -> [KeyboardSuggestion] {
        if let live = activeRetroactiveUndo {
            let revert = KeyboardSuggestion(displayText: live.restoredPlain, replacement: live.restoredPlain, kind: .revert)
            let others = suggestions.filter {
                $0.kind != .keepLiteral && $0.replacement.caseInsensitiveCompare(live.restoredPlain) != .orderedSame
            }
            return [revert] + others.prefix(2)
        }
        if let correction = revertibleCorrection?.correction {
            let revert = KeyboardSuggestion(displayText: correction.original, replacement: correction.original, kind: .revert)
            let others = suggestions.filter {
                $0.kind != .keepLiteral && $0.replacement.caseInsensitiveCompare(correction.original) != .orderedSame
            }
            return [revert] + others.prefix(2)
        }
        if let reapply = activeRetroactiveReapply {
            let chip = KeyboardSuggestion(displayText: reapply.correctedPlain, replacement: reapply.correctedPlain, kind: .secondary)
            let filtered = suggestions.filter {
                $0.replacement.caseInsensitiveCompare(reapply.correctedPlain) != .orderedSame
            }
            return Array(filtered.prefix(2)) + [chip]
        }
        return offeringTyped(suggestions)
    }

    /// The autocorrection the strip can undo now, and the text after it that the undo keeps:
    /// right after the corrected word (delete took the space, or the space is held), nothing;
    /// right after the space or mark that finished it ("mank |"), that ending.
    var revertibleCorrection: (correction: AutocorrectEngine.AppliedCorrection, ending: String)? {
        if let correction = autocorrect.revertibleCorrection(before: typingContext) {
            return (correction, "")
        }
        return autocorrect.revertibleCorrectionAfterEnding(before: typingContext)
    }

    /// The strip's revert: what you typed back in place of the latest autocorrection. Right
    /// after the space or mark that finished the word it keeps that ending ("mank " reads
    /// "msnk "), so the next word follows as before; after delete it comes back without it, as
    /// Apple's bubble puts it back, and space then keeps it. A held space stays held.
    /// For a live retroactive `t-1` repair, restores `w_{t-1}` while keeping `w_t` intact.
    ///
    /// `once` (the pill held, `KeyboardStripSlot.revertHoldDelay`): the same, for this word only.
    /// Nothing is learned or kept: autocorrect leaves this word where it stands
    /// (`AutocorrectEngine.keepOnce`) and corrects the same typo next time.
    func revertCorrection(once: Bool = false) {
        if undoRetroactiveRepairIfNeeded(fromStrip: true, once: once) {
            return
        }
        let before = typingContext
        let heldSpace = spacePending
        guard let offer = revertibleCorrection else {
            return refreshSuggestions()
        }
        let (correction, ending) = offer
        retroactiveRepair.clearTransient()
        autocorrect.forgetCorrection()
        if once { autocorrect.keepOnce(correction) }
        typingLog?.edit("autocorrect_undo", [
            TypingLogField("deleted", .string(correction.corrected + ending)),
            TypingLogField("inserted", .string(correction.original + ending)),
            TypingLogField("src", .string(once ? "strip_hold" : "strip")),
        ])
        let replaced = correction.corrected.count + ending.count
        let prefix = before.map { String($0.dropLast(replaced)) }
        let rendered = smartened(correction.original, after: .some(prefix?.last)) + ending
        rememberTypingContext(before: prefix, inserted: rendered)
        tokenTaps.removeAll()
        finishedWord = nil
        adaptiveLearning?.undone(original: correction.original)
        withOwnEdit {
            for _ in 0..<replaced {
                target.deleteBackward()
            }
            target.insertText(rendered)
        }
        for change in correction.changes where !once {
            if change.isRetroactiveRevision {
                retroactiveRepair.suppress(wrong: change.from, right: change.to)
            } else {
                autocorrect.suppressAndKeep(change.from)
            }
            learning?.record(.undone, typed: change.to, final: change.from, language: change.language?.rawValue)
        }
        lastSpaceAt = nil
        didEdit()
        // The space was held, not typed: hold it again, so the next word still gets it.
        if heldSpace, ending.isEmpty { holdSpaceAfterWord() }
        typingLog?.context("revert")
    }
}

extension AutocorrectEngine {
    /// The latest autocorrection, which the strip offers to revert while the cursor is right
    /// after it, as Apple's keyboard offers its bubble (black box, iOS 27.2): delete takes only
    /// the space or mark after it, and the cursor may come back to it later.
    struct AppliedCorrection: Equatable {
        /// One word the revert puts back as typed (`from`), and what autocorrect made it.
        struct Change: Equatable {
            let from: String
            let to: String
            /// The language the fix was made in, for what the keys learn from reverting it.
            var language: KeyboardLanguage? = nil
            /// True when `from -> to` was a context-dependent `t-1` repair (session-suppressed only).
            var isRetroactiveRevision = false
        }

        /// What you typed ("teh", "well see", "ofthe").
        let original: String
        /// What autocorrect put in its place, without the space or mark after it.
        let corrected: String
        /// The words in `original` that autocorrect changed; the revert keeps each as typed.
        let changes: [Change]
        /// The text before the cursor right after `corrected`.
        let anchor: String

        /// How much of the text before the cursor must read as `anchor`: hosts give a window of
        /// it, which may start elsewhere once the text is long.
        static let anchorTail = 64

        var prefixAnchor: String {
            anchor.hasSuffix(corrected) ? String(anchor.dropLast(corrected.count)) : ""
        }

        /// Whether the cursor is right after `corrected`, with the same text before it.
        func isAtEnd(of before: String?) -> Bool {
            guard let before, before.hasSuffix(corrected) else { return false }
            guard anchor.count >= Self.anchorTail, before.count >= Self.anchorTail else { return before == anchor }
            return before.suffix(Self.anchorTail) == anchor.suffix(Self.anchorTail)
        }

        /// The text in `before` that follows `prefixAnchor`, comparing up to `anchorTail`
        /// characters so long fields with sliding host windows still match; nil elsewhere.
        func suffixAfterPrefix(in before: String) -> Substring? {
            let prefix = prefixAnchor
            if prefix.count < Self.anchorTail {
                guard before.hasPrefix(prefix) else { return nil }
                return before.dropFirst(prefix.count)
            }
            let tail = prefix.suffix(Self.anchorTail)
            guard let range = before.range(of: tail, options: .backwards) else { return nil }
            return before[range.upperBound...]
        }
    }
}
