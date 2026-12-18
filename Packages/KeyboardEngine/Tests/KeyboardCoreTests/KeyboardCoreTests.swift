import CoreGraphics
import XCTest
@testable import KeyboardCore
import TextEngine

private enum Shared {
    static let lexicon: Lexicon = {
        let store = LexiconStore(localeIdentifier: "en_US", resources: LexiconStore.bundledResources()!)
        return try! store.load()
    }()
}

final class LayoutTests: XCTestCase {
    let layout = EnglishUSLayout()

    func keyIDs(_ rows: [KeyboardRow]) -> [[String]] {
        rows.map { $0.items.compactMap { if case .key(let k) = $0 { return k.id } else { return nil } } }
    }

    func testLettersPageMatchesReferenceArrangement() {
        var ctx = LayoutContext()
        ctx.needsGlobe = true
        let ids = keyIDs(layout.rows(for: ctx))
        XCTAssertEqual(ids.count, 4)
        XCTAssertEqual(ids[0].count, 10)
        XCTAssertEqual(ids[1].count, 9)
        XCTAssertEqual(ids[2].first, "shift")
        XCTAssertEqual(ids[2].last, "backspace")
        XCTAssertEqual(ids[3], ["page:numbers", "globe", "emoji", "space", "c:.", "return"])
    }

    func testRowsFillTenUnits() {
        for page in [KeyboardPage.letters, .numbers, .symbols] {
            for globe in [true, false] {
                var ctx = LayoutContext()
                ctx.page = page
                ctx.needsGlobe = globe
                for row in layout.rows(for: ctx) {
                    XCTAssertEqual(row.items.reduce(0) { $0 + $1.width }, 10, accuracy: 0.001, "\(page) globe=\(globe)")
                }
            }
        }
    }

    func testGlobeOmittedWhenSystemProvidesIt() {
        var ctx = LayoutContext()
        ctx.needsGlobe = false
        XCTAssertFalse(keyIDs(layout.rows(for: ctx))[3].contains("globe"))
    }

    func testNumberRowAndTopRowHints() {
        var ctx = LayoutContext()
        let withoutRow = layout.rows(for: ctx)
        guard case .key(let q) = withoutRow[0].items[0] else { return XCTFail() }
        XCTAssertEqual(q.hint, "1")
        XCTAssertEqual(q.alternates.first, "1")
        ctx.numberRow = true
        let withRow = layout.rows(for: ctx)
        XCTAssertEqual(withRow.count, 5)
        XCTAssertEqual(keyIDs(withRow)[0].first, "c:1")
        guard case .key(let q2) = withRow[1].items[0] else { return XCTFail() }
        XCTAssertNil(q2.hint)
    }

    func testEmailFieldShowsAtKey() {
        var ctx = LayoutContext()
        ctx.inputType = .emailAddress
        XCTAssertTrue(keyIDs(layout.rows(for: ctx))[3].contains("c:@"))
    }

    func testDuoPortraitGeometryMatchesScreenshot() {
        // Reference: 1398 px @3x screen; the keyboard view is 452 pt wide
        // (container inset 7 pt per side). Key 117 px => 39 pt, gap 18 px => 6 pt,
        // first key 33 px from the screen edge => 4 pt inside the view.
        var ctx = LayoutContext()
        ctx.page = .numbers
        let m = LayoutMetrics.standard(width: 452, device: .phone, landscape: false)
        let computed = LayoutEngine.layout(rows: layout.rows(for: ctx), width: 452, metrics: m)
        let one = computed.keys.first { $0.key.id == "c:1" }!
        XCTAssertEqual(one.frame.minX, 4, accuracy: 1)
        XCTAssertEqual(one.frame.width, 39, accuracy: 1.5)
        XCTAssertEqual(one.frame.height, 45)
        let ret = computed.keys.first { $0.key.id == "return" }!
        XCTAssertEqual(ret.frame.width, 106, accuracy: 3, "return is ~318 px wide in the reference")
        XCTAssertEqual(ret.frame.maxX, 448, accuracy: 1)
        XCTAssertEqual(m.totalHeight(rows: 4), 56 + 4 * 45 + 3 * 11 + 6)
    }

    func testHitFramesCoverEveryPointExactlyOnce() {
        let m = LayoutMetrics.standard(width: 393, device: .phone, landscape: false)
        let computed = LayoutEngine.layout(rows: layout.rows(for: LayoutContext()), width: 393, metrics: m)
        for x in stride(from: CGFloat(0.5), to: 393, by: 7) {
            for y in stride(from: CGFloat(0.5), to: computed.size.height, by: 5) {
                let hits = computed.keys.filter { $0.hitFrame.contains(CGPoint(x: x, y: y)) }
                XCTAssertEqual(hits.count, 1, "point \(x),\(y) hits \(hits.map(\.key.id))")
            }
        }
        // Tapping left of "a" (in the half-key indent) still types "a".
        let rowTwoY = computed.keys.first { $0.key.id == "c:a" }!.frame.midY
        XCTAssertEqual(computed.key(at: CGPoint(x: 2, y: rowTwoY))?.key.id, "c:a")
    }

    func testAllDeviceClassesProducePositiveSizes() {
        for (w, d, l) in [(375.0, DeviceClass.phone, false), (932, .phone, true), (820, .pad, false), (1366, .pad, true)] {
            let m = LayoutMetrics.standard(width: w, device: d, landscape: l)
            let c = LayoutEngine.layout(rows: layout.rows(for: LayoutContext()), width: w, metrics: m)
            XCTAssertTrue(c.keys.allSatisfy { $0.frame.width > 10 && $0.frame.maxX <= w + 0.5 })
        }
    }
}

final class InputControllerTests: XCTestCase {
    var doc: InMemoryTextDocument!
    var controller: InputController!
    var clock = Date(timeIntervalSince1970: 1_000_000)

    override func setUp() {
        doc = InMemoryTextDocument()
        controller = InputController(document: doc, personal: PersonalDictionary(fileURL: nil))
        controller.engine = SuggestionEngine(lexicon: Shared.lexicon, personal: controller.personal, blocklist: ["fuck"])
        controller.now = { [unowned self] in self.clock }
    }

    func type(_ s: String) {
        for c in s {
            clock += 0.1
            switch c {
            case " ": controller.space()
            case "\n": controller.returnKey()
            default: controller.insertCharacter(String(c))
            }
        }
    }

    func testAutoCapAtStartOfEmptyField() {
        XCTAssertEqual(controller.shift, .on)
        type("hello")
        XCTAssertEqual(doc.text, "Hello")
        XCTAssertEqual(controller.shift, .off)
    }

    func testNewDocumentReEnablesAutoCap() {
        type("hi ")
        XCTAssertEqual(controller.shift, .off)
        doc.reset()
        controller.textDidChange()
        XCTAssertEqual(controller.shift, .on)
    }

    func testAutocorrectOnSpaceAndUndoWithBackspace() {
        type("I like teh ")
        XCTAssertEqual(doc.text, "I like the ")
        controller.backspace()
        XCTAssertEqual(doc.text, "I like teh")
        controller.space()
        XCTAssertEqual(doc.text, "I like teh ", "a reverted word is not corrected again")
        XCTAssertTrue(controller.personal.contains("teh"))
    }

    func testContextualShiftCorrectionOnStripAndCommit() {
        type("That's pretty dhbby")
        XCTAssertEqual(controller.strip.slots[1]?.text, "funny")
        XCTAssertEqual(controller.strip.slots[1]?.kind, .autocorrection)
        controller.space()
        XCTAssertEqual(doc.text, "That's pretty funny ")
        controller.backspace()
        XCTAssertEqual(doc.text, "That's pretty dhbby")
    }

    func testSplitAutocorrectIsLearnedPerWordAndUndoable() {
        type("thisnis ")
        XCTAssertEqual(doc.text, "This is ")
        XCTAssertFalse(controller.personal.contains("This is"))
        XCTAssertEqual(controller.personal.pairs(after: "This").first?.word, "is")
        controller.backspace()
        XCTAssertEqual(doc.text, "Thisnis")
    }

    func testAutocorrectOnPunctuation() {
        type("I dont")
        controller.insertCharacter("!")
        XCTAssertEqual(doc.text, "I don't!")
    }

    func testDoubleSpacePeriodAndAutoCap() {
        type("ok  ")
        XCTAssertEqual(doc.text, "Ok. ")
        XCTAssertEqual(controller.shift, .on)
        type("yes")
        XCTAssertEqual(doc.text, "Ok. Yes")
    }

    func testDoubleSpacePeriodCanBeDisabled() {
        controller.settings.doubleSpacePeriod = false
        type("ok  ")
        XCTAssertEqual(doc.text, "Ok  ")
    }

    func testShiftDoubleTapLocksCaps() {
        type("a")
        controller.tapShift()
        clock += 0.1
        controller.tapShift()
        XCTAssertEqual(controller.shift, .locked)
        type("bc")
        XCTAssertEqual(doc.text, "ABC")
        controller.tapShift()
        XCTAssertEqual(controller.shift, .off)
    }

    func testCapsLockSettingDisablesLock() {
        controller.settings.capsLock = false
        type("a")
        controller.tapShift(); clock += 0.1; controller.tapShift()
        XCTAssertNotEqual(controller.shift, .locked)
    }

    func testSuggestionStripShowsTypedCorrectionAndAlternative() {
        type("I like teh")
        let slots = controller.strip.slots
        XCTAssertEqual(slots[1]?.text, "the")
        XCTAssertEqual(slots[1]?.kind, .autocorrection)
        XCTAssertEqual(slots[0]?.text, "teh")
        XCTAssertEqual(slots[0]?.kind, .typed)
        XCTAssertEqual(slots[0]?.displayText, "\u{201C}teh\u{201D}")
    }

    func testSelectingTypedLiteralKeepsItAndLearns() {
        type("I like teh")
        controller.selectSuggestion(at: 0)
        XCTAssertEqual(doc.text, "I like teh ")
        XCTAssertTrue(controller.personal.contains("teh"))
    }

    func testSelectingSuggestionThenPunctuationReattaches() {
        type("hel")
        let idx = controller.strip.slots.firstIndex { $0?.text == "Hello" }
        XCTAssertNotNil(idx, "\(controller.strip.slots)")
        controller.selectSuggestion(at: idx!)
        XCTAssertEqual(doc.text, "Hello ")
        controller.insertCharacter(",")
        XCTAssertEqual(doc.text, "Hello, ")
    }

    func testSpaceAfterSuggestionOff() {
        controller.settings.spaceAfterSuggestion = false
        controller.emojiForWord = { $0 == "hello" ? "👋" : nil }
        type("hel")
        let idx = controller.strip.slots.firstIndex { $0?.text == "Hello" }
        XCTAssertNotNil(idx, "\(controller.strip.slots)")
        controller.selectSuggestion(at: idx!)
        XCTAssertEqual(doc.text, "Hello")
        XCTAssertEqual(controller.composingWord, "Hello")
        controller.insertCharacter(",")
        XCTAssertEqual(doc.text, "Hello,")
        type(" teh")
        controller.selectSuggestion(at: 0)
        XCTAssertEqual(doc.text, "Hello, teh")
        controller.space()
        XCTAssertEqual(doc.text, "Hello, teh ", "a picked word is not autocorrected when committed")
        type("hello")
        controller.selectSuggestion(at: 2)
        XCTAssertEqual(doc.text, "Hello, teh hello 👋")
    }

    func testSpaceAfterSuggestionOffKeepsHyphenatedPickAccepted() {
        controller.settings.spaceAfterSuggestion = false
        for _ in 0 ..< PersonalDictionary.learnThreshold {
            type("splitpalmette")
            let idx = controller.strip.slots.firstIndex { $0?.text.contains("-") == true }
            XCTAssertNotNil(idx, "\(controller.strip.slots)")
            controller.selectSuggestion(at: idx!)
            controller.space()
        }
        XCTAssertFalse(controller.personal.containsCaseInsensitive("palmette"), "the part after a hyphen is not committed as its own word")
    }

    func testAcceptedPickDoesNotCoverAnotherOccurrence() {
        controller.settings.spaceAfterSuggestion = false
        controller.settings.autoCapitalization = false
        controller.textDidChange()
        type("palmette and splitpalmette")
        let idx = controller.strip.slots.firstIndex { $0?.text.contains("-") == true }
        XCTAssertNotNil(idx, "\(controller.strip.slots)")
        controller.selectSuggestion(at: idx!)
        // Tap back to just after the first, unpicked "palmette".
        doc.adjustTextPosition(byCharacterOffset: -" and split-palmette".count)
        controller.textDidChange()
        controller.space()
        XCTAssertTrue(controller.personal.contains("palmette"), "the earlier occurrence is committed (and learned) normally")
    }

    func testAcceptedPickSurvivesTruncatedContext() {
        controller.settings.spaceAfterSuggestion = false
        doc.contextLimit = 20
        for _ in 0 ..< PersonalDictionary.learnThreshold {
            type("we will study splitpalmette")
            let idx = controller.strip.slots.firstIndex { $0?.text.contains("-") == true }
            XCTAssertNotNil(idx, "\(controller.strip.slots)")
            controller.selectSuggestion(at: idx!)
            controller.space()
        }
        XCTAssertFalse(controller.personal.containsCaseInsensitive("palmette"))
    }

    func testPredictionsAfterSpace() {
        type("thank ")
        XCTAssertTrue(controller.strip.isPrediction)
        XCTAssertEqual(controller.strip.slots[1]?.text, "you")
        controller.selectSuggestion(at: 1)
        XCTAssertEqual(doc.text, "Thank you ")
    }

    func testEmojiSuggestion() {
        controller.emojiForWord = { $0 == "pizza" ? "🍕" : nil }
        type("pizza")
        XCTAssertEqual(controller.strip.slots[2], SuggestionItem("🍕", kind: .emoji))
        controller.selectSuggestion(at: 2)
        XCTAssertEqual(doc.text, "Pizza 🍕 ")
        controller.settings.emojiSuggestions = false
        type("pizza")
        XCTAssertNotEqual(controller.strip.slots[2]?.kind, .emoji)
    }

    func testBackspaceAndWordDeletion() {
        type("one two three")
        controller.backspace()
        XCTAssertEqual(doc.text, "One two thre")
        XCTAssertEqual(controller.composingWord, "thre")
        controller.deleteWordBackward()
        XCTAssertEqual(doc.text, "One two ")
        controller.previewDeletion(words: 2)
        XCTAssertEqual(controller.deletionPreview, "One two")
        controller.deleteWords(2)
        XCTAssertEqual(doc.text, "")
        XCTAssertEqual(controller.shift, .on)
    }

    func testPageSwitchingReturnsToLettersAfterSpace() {
        controller.setPage(.numbers)
        controller.insertCharacter("4")
        controller.space()
        XCTAssertEqual(controller.page, .letters)
    }

    func testNoAutocorrectInURLAndEmailFields() {
        doc.traits.keyboardType = .emailAddress
        doc.traits.autocapitalization = .none
        controller.reset()
        type("teh ")
        XCTAssertEqual(doc.text, "teh ")
        XCTAssertTrue(controller.strip.isEmpty)
    }

    func testAutocorrectSettingOff() {
        controller.settings.autocorrect = false
        type("teh ")
        XCTAssertEqual(doc.text, "Teh ")
    }

    func testHostEditsAreResynced() {
        type("hello wor")
        doc.adjustTextPosition(byCharacterOffset: -4)
        controller.textDidChange()
        XCTAssertEqual(controller.composingWord, "Hello")
    }

    func testCursorMovement() {
        type("abc")
        controller.moveCursor(by: -2)
        controller.cursorMoveEnded()
        controller.insertCharacter("x")
        XCTAssertEqual(doc.text, "Axbc")
    }

    func testWorksWithoutEngine() {
        controller.engine = nil
        type("teh  ")
        XCTAssertEqual(doc.text, "Teh. ")
        XCTAssertTrue(controller.strip.isEmpty)
    }

    func testForgetSuggestion() {
        type("thank ")
        controller.forgetSuggestion(at: 1)
        XCTAssertNotEqual(controller.strip.slots[1]?.text, "you")
    }

    func testSettingsDecodeTolerantly() throws {
        let partial = Data(#"{"numberRow": true}"#.utf8)
        let s = try JSONDecoder().decode(KeyboardSettings.self, from: partial)
        XCTAssertTrue(s.numberRow)
        XCTAssertTrue(s.autocorrect)
        let defaults = UserDefaults(suiteName: "test-\(UUID())")!
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.load(), KeyboardSettings())
        var changed = KeyboardSettings()
        changed.haptics = false
        store.save(changed)
        XCTAssertEqual(store.load(), changed)
        XCTAssertEqual(store.clearDictionaryGeneration, 0)
        store.requestDictionaryClear()
        XCTAssertEqual(store.clearDictionaryGeneration, 1)
    }

    func testMemoryProbeReportsFootprint() {
        XCTAssertNotNil(MemoryProbe.physicalFootprint())
    }
}
