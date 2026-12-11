import XCTest
@testable import EmojiKit

final class EmojiKitTests: XCTestCase {
    static let store = EmojiStore.bundled()!

    func testBundledDataLoadsAllCategories() {
        let s = Self.store
        XCTAssertGreaterThan(s.all.count, 1800)
        for c in EmojiCategory.allCases where c != .recents {
            XCTAssertFalse(s.emojis(in: c).isEmpty, c.rawValue)
        }
        XCTAssertEqual(s.emojis(in: .smileys).first?.value, "😀")
    }

    func testSearchUsesNamesAndKeywords() {
        let s = Self.store
        XCTAssertEqual(s.search("pizza").first?.value, "🍕")
        XCTAssertTrue(s.search("laugh").map(\.value).contains("😂"))
        XCTAssertTrue(s.search("thumbs").map(\.value).contains("👍"))
        XCTAssertTrue(s.search("").isEmpty)
        XCTAssertTrue(s.search("qqqqzzz").isEmpty)
    }

    func testCountryCodesAndAliasesFindFlags() {
        let s = Self.store
        XCTAssertEqual(s.search("gb").first?.value, "🇬🇧")
        XCTAssertEqual(s.search("GB").first?.value, "🇬🇧")
        XCTAssertEqual(s.search("us").first?.value, "🇺🇸")
        XCTAssertEqual(s.search("uk").first?.value, "🇬🇧")
        XCTAssertEqual(s.search("usa").first?.value, "🇺🇸")
        XCTAssertEqual(s.search("jp").first?.value, "🇯🇵")
        XCTAssertTrue(s.search("united").map(\.value).contains("🇬🇧"))
        XCTAssertEqual(EmojiStore.regionCode(of: "🇩🇪"), "de")
        XCTAssertNil(EmojiStore.regionCode(of: "😀"))
    }

        func testWordSuggestions() {
        let s = Self.store
        XCTAssertEqual(s.suggestion(for: "pizza"), "🍕")
        XCTAssertEqual(s.suggestion(for: "Love"), "❤️")
        XCTAssertEqual(s.suggestion(for: "lol"), "😂")
        XCTAssertNil(s.suggestion(for: "the"))
        XCTAssertNil(s.suggestion(for: "face"))
    }

    func testSkinTones() {
        XCTAssertEqual(SkinTone.medium.apply(to: "👍"), "👍🏽")
        XCTAssertEqual(SkinTone.none.apply(to: "👍"), "👍")
        // U+261D U+FE0F (index pointing up) drops the variation selector.
        XCTAssertEqual(SkinTone.dark.apply(to: "\u{261D}\u{FE0F}"), "\u{261D}\u{1F3FF}")
        // ZWJ sequence: modifier goes after the first person.
        XCTAssertEqual(SkinTone.light.apply(to: "🧑‍💻"), "🧑🏻‍💻")
        XCTAssertTrue(Self.store.emoji(for: "👍")!.supportsSkinTones)
        XCTAssertFalse(Self.store.emoji(for: "🍕")!.supportsSkinTones)
    }

    func testRecentsAndTones() {
        let r = EmojiRecents(defaults: UserDefaults(suiteName: "emoji-\(UUID())")!)
        r.record("😀"); r.record("🍕"); r.record("😀")
        XCTAssertEqual(r.recents, ["😀", "🍕"])
        for i in 0 ..< 40 { r.record("\(i)") }
        XCTAssertEqual(r.recents.count, EmojiRecents.capacity)
        r.setTone(.mediumDark, for: "👍")
        XCTAssertEqual(r.tone(for: "👍"), .mediumDark)
        XCTAssertEqual(r.tone(for: "👋"), SkinTone.none)
    }

    func testEmoticons() {
        XCTAssertGreaterThan(Emoticons.categories.count, 4)
        XCTAssertEqual(Emoticons.categories[0].label, "( ͡° ͜ʖ ͡°)")
    }
}
