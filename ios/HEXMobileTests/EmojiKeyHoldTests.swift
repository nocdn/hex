import UIKit
import XCTest
@testable import HEX

/// Held, the emoji key opens your recent emoji in the accents' callout, two rows of eight: the
/// one you used last over the key, slide to one and let go to type it. A tap still opens the
/// emoji panel.
@MainActor
final class EmojiKeyHoldTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "EmojiKeyHoldTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private let sixteen = ["🐶", "🚀", "🍕", "😂", "❤️", "👍", "😊", "🙏", "😍", "🎉", "🔥", "😭", "🥰", "😘", "😅", "✨"]

    func testTheCalloutIsTwoRowsOfEightWithTheLastUsedOverTheKey() throws {
        let layout = KeyboardLayout(width: 393, showsEmoji: true)
        let key = try XCTUnwrap(layout.key(.emoji)).frame
        let menu = try XCTUnwrap(AccentMenu.buildRecentEmoji(
            for: key, emoji: sixteen + ["👀"], in: layout.width, cellWidth: layout.letterWidth + AccentMenu.cellGrowth
        ))
        XCTAssertTrue(menu.picksEmoji)
        XCTAssertEqual(menu.options.count, 16, "sixteen at most")
        XCTAssertEqual(menu.selectedOption, "🐶", "opens on the one used last")
        let rows = Dictionary(grouping: menu.cellFrames.indices, by: { menu.cellFrames[$0].minY })
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.values.allSatisfy { $0.count == 8 })
        let bottomY = try XCTUnwrap(rows.keys.max()), topY = try XCTUnwrap(rows.keys.min())
        let bottom = try XCTUnwrap(rows[bottomY]).map { menu.options[$0] }
        let top = try XCTUnwrap(rows[topY]).map { menu.options[$0] }
        XCTAssertEqual(bottom, Array(sixteen.prefix(8)), "the eight used last nearest the key, from it toward the middle")
        XCTAssertEqual(top, Array(sixteen.suffix(8)), "the next eight above them")
        let first = menu.cellFrames[menu.selectedIndex]
        XCTAssertEqual(first.midX, key.midX, accuracy: 0.5, "over the key")
        XCTAssertLessThanOrEqual(menu.bubbleFrame.maxY, key.minY, "above the key")
        XCTAssertGreaterThanOrEqual(menu.bubbleFrame.minX, 0)
        XCTAssertLessThanOrEqual(menu.bubbleFrame.maxX, layout.width)
        XCTAssertEqual(first.width, layout.letterWidth + AccentMenu.cellGrowth, accuracy: 0.001, "a letter's accent cell")

        let few = try XCTUnwrap(AccentMenu.buildRecentEmoji(for: key, emoji: ["🐶", "🚀"], in: layout.width, cellWidth: 40))
        XCTAssertEqual(few.options, ["🐶", "🚀"], "one row while there are eight or fewer")
        for width in [375, 402, 440] as [CGFloat] {
            let phone = KeyboardLayout(width: width, showsEmoji: true)
            let wide = try XCTUnwrap(AccentMenu.buildRecentEmoji(
                for: try XCTUnwrap(phone.key(.emoji)).frame, emoji: sixteen, in: width,
                cellWidth: phone.letterWidth + AccentMenu.cellGrowth
            ))
            XCTAssertGreaterThanOrEqual(wide.bubbleFrame.minX, 0, "\(width)")
            XCTAssertLessThanOrEqual(wide.bubbleFrame.maxX, width, "\(width)")
            let glyph = ("😂" as NSString).size(withAttributes: [.font: AccentCalloutView.emojiFont]).width
            XCTAssertGreaterThanOrEqual(
                wide.cellFrames[0].width - 2 * AccentMenu.highlightInset, glyph, "\(width): room for an emoji"
            )
        }
        XCTAssertNil(AccentMenu.buildRecentEmoji(for: key, emoji: [], in: layout.width, cellWidth: 40))
    }

    func testHoldingTheEmojiKeyTypesARecentEmojiAndATapStillOpensThePanel() throws {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let usage = EmojiUsageStore(defaults: defaults, now: { clock })
        for emoji in ["🍕", "🚀", "🐶"] {
            clock += 60
            usage.record(emoji)
        }
        XCTAssertEqual(usage.recent(limit: 16), ["🐶", "🚀", "🍕"], "the one used last first")

        let field = FixtureTextTarget(text: "")
        let view = FullKeyboardView(model: KeyboardViewModel(), target: field)
        view.emojiOverride = true
        view.makeEmojiUsage = { usage }
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 306)
        view.layoutIfNeeded()
        let key = try XCTUnwrap(view.engine.layout.key(.emoji)).frame
        let lift = view.plane.frame.minY
        func sample(_ point: CGPoint) -> TypingLogTouchSample {
            TypingLogTouchSample(point: CGPoint(x: point.x, y: point.y - lift), timestamp: 0)
        }

        let down = CGPoint(x: key.midX, y: key.midY + lift)
        view.plane.began(id: 1, sample: sample(down))
        RunLoop.main.run(until: Date().addingTimeInterval(FullKeyboardEngine.accentHoldDelay + 0.15))
        let menu = try XCTUnwrap(view.engine.activeAccentMenu, "the hold opens the callout")
        XCTAssertTrue(menu.picksEmoji)
        XCTAssertEqual(menu.options.count, 16, "your three, topped up with the panel's common ones")
        XCTAssertEqual(menu.selectedOption, "🐶")
        XCTAssertEqual(Set(menu.options).intersection(["🐶", "🚀", "🍕", "😂"]).count, 4)

        let rocket = menu.cellFrames[try XCTUnwrap(menu.options.firstIndex(of: "🚀"))]
        let over = CGPoint(x: rocket.midX, y: rocket.midY + lift)
        view.plane.moved(id: 1, sample: sample(over))
        XCTAssertEqual(view.engine.activeAccentMenu?.selectedOption, "🚀")
        clock += 60
        view.plane.ended(id: 1, sample: sample(over))
        XCTAssertEqual(field.text, "🚀")
        XCTAssertNil(view.engine.activeAccentMenu)
        XCTAssertNil(view.emojiPanel, "a pick doesn't open the panel")
        XCTAssertEqual(usage.recent(limit: 1), ["🚀"], "and counts as used")

        // Let go in place: the one used last.
        view.plane.began(id: 2, sample: sample(down))
        RunLoop.main.run(until: Date().addingTimeInterval(FullKeyboardEngine.accentHoldDelay + 0.15))
        XCTAssertEqual(view.engine.activeAccentMenu?.selectedOption, "🚀")
        view.plane.ended(id: 2, sample: sample(down))
        XCTAssertEqual(field.text, "🚀🚀")

        // A tap opens the panel, as before.
        view.plane.began(id: 3, sample: sample(down))
        view.plane.ended(id: 3, sample: sample(down))
        XCTAssertNil(view.engine.activeAccentMenu)
        XCTAssertNotNil(view.emojiPanel)
        XCTAssertEqual(field.text, "🚀🚀")
    }
}
