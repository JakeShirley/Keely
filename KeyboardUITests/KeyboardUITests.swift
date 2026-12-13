import XCTest

/// Drives the real keyboard extension in the container app's "Try it" field.
/// Requires the keyboard to be enabled and active in the simulator; see
/// docs/testing.md for the `simctl` commands. Skips otherwise.
final class KeyboardUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-focusTryIt", "-resetKeyboardData"]
        app.launch()
        guard key("Q").waitForExistence(timeout: 8) || key("q").exists else {
            throw XCTSkip("Keely keyboard is not active in this simulator")
        }
    }

    private func key(_ label: String) -> XCUIElement {
        app.descendants(matching: .key).matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }

    private func type(_ text: String) {
        for ch in text {
            let label = ch == " " ? "space" : String(ch)
            let k = key(label)
            XCTAssertTrue(k.waitForExistence(timeout: 2), "missing key \(label)")
            k.tap()
        }
    }

    private var fieldValue: String {
        app.descendants(matching: .any)["tryIt"].value as? String ?? ""
    }

    private func screenshot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testTypingAutocorrectAndUndo() {
        type("i like teh ")
        screenshot("after-autocorrect")
        XCTAssertEqual(fieldValue, "I like the ")
        key("delete").tap()
        XCTAssertEqual(fieldValue, "I like teh")
        screenshot("after-undo")
    }

    /// Regression: a slow swipe used to start hold-to-repeat and wipe the field.
    func testSlowSwipeLeftOnBackspaceDeletesWholeWords() {
        type("one two three")
        let del = key("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        del.press(forDuration: 0.05, thenDragTo: del.withOffset(CGVector(dx: -60, dy: 0)), withVelocity: 50, thenHoldForDuration: 1.0)
        XCTAssertEqual(fieldValue, "One ")
    }

    /// Regression: with a transparent background, taps in the gaps between
    /// keys fell through to the app behind the keyboard and were lost.
    func testTapsBetweenKeysAreNotDropped() {
        let g = key("g").exists ? key("g") : key("G")
        let h = key("h").exists ? key("h") : key("H")
        let t = key("t").exists ? key("t") : key("T")
        let b = key("b").exists ? key("b") : key("B")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        // Horizontal gap between g and h, then the row gap between t and g, then between g and b.
        let points = [
            CGVector(dx: (g.frame.maxX + h.frame.minX) / 2, dy: g.frame.midY),
            CGVector(dx: g.frame.midX, dy: (t.frame.maxY + g.frame.minY) / 2),
            CGVector(dx: g.frame.midX, dy: (g.frame.maxY + b.frame.minY) / 2),
        ]
        for p in points { origin.withOffset(p).tap() }
        XCTAssertEqual(fieldValue.count, 3, "every tap between keys types a neighbor, got \(fieldValue.debugDescription)")
    }

    func testDoubleSpacePeriodAndPredictions() {
        type("thanks")
        key("space").doubleTap()
        XCTAssertEqual(fieldValue, "Thanks. ")
        screenshot("predictions")
    }

    func testNumbersPageAndEmojiPanel() {
        key("numbers").tap()
        XCTAssertTrue(key("1").waitForExistence(timeout: 2))
        screenshot("numbers-page")
        key("letters").tap()
        key("emoji").tap()
        sleep(1)
        screenshot("emoji-panel")
        let gifTab = app.buttons["GIFs tab"]
        XCTAssertTrue(gifTab.waitForExistence(timeout: 2))
        gifTab.tap()
        sleep(1)
        screenshot("gif-panel")
        app.buttons["Letters"].tap()
        XCTAssertTrue(key("Q").waitForExistence(timeout: 2) || key("q").exists)
    }

    func testLandscapeLayout() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        let q = key("Q").exists ? key("Q") : key("q")
        XCTAssertTrue(q.waitForExistence(timeout: 4))
        XCTAssertTrue(key("return").isHittable)
        screenshot("landscape")
        type("ok")
        XCTAssertTrue(fieldValue.hasPrefix("Ok"))
    }

    private func searchResult(_ emoji: String) -> XCUIElement {
        app.collectionViews["emojiSearchResults"].cells.matching(NSPredicate(format: "label == %@", emoji)).firstMatch
    }

    /// Emoji search matches the reference: a results card (never an empty
    /// band) above the search row, directly over the unchanged keys.
    func testEmojiSearchLayout() {
        let qTop = key("q").exists ? key("q").frame.minY : key("Q").frame.minY
        key("emoji").tap()
        let search = app.staticTexts["Search emoji"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 2))
        search.tap()
        let grid = app.collectionViews["emojiSearchResults"]
        XCTAssertTrue(grid.waitForExistence(timeout: 2))
        XCTAssertGreaterThan(grid.cells.count, 0, "results shown before typing")
        let back = app.buttons["Back"]
        XCTAssertLessThan(grid.frame.maxY, back.frame.minY + 1, "results above the search row")
        XCTAssertLessThanOrEqual(back.frame.maxY, qTop, "search row sits above the keys")
        XCTAssertEqual(key("q").frame.minY, qTop, accuracy: 1, "keys don't move")
        type("test")
        XCTAssertTrue(searchResult("🧪").waitForExistence(timeout: 2))
        sleep(1) // let the keyboard's height animation settle for the screenshot
        screenshot("emoji-search")
        app.buttons["Clear search"].tap()
        XCTAssertFalse(searchResult("🧪").exists)
        XCTAssertGreaterThan(grid.cells.count, 0)
        type("pizza")
        XCTAssertTrue(searchResult("🍕").waitForExistence(timeout: 2))
    }

    func testPanelEmojiSearchInsertsEmoji() {
        key("emoji").tap()
        let search = app.staticTexts["Search emoji"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 2))
        search.tap()
        type("pizza")
        sleep(1)
        screenshot("emoji-search")
        let pizza = searchResult("🍕")
        XCTAssertTrue(pizza.waitForExistence(timeout: 2))
        pizza.tap()
        XCTAssertTrue(fieldValue.contains("🍕"))
    }

    /// The search text is shared by the emoji and GIF tabs.
    func testSearchTextSurvivesTabSwitch() {
        key("emoji").tap()
        let search = app.staticTexts["Search emoji"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 2))
        search.tap()
        type("pizza")
        app.buttons["Back"].tap()
        let panelPizza = app.collectionViews["emojiGrid"].staticTexts["🍕"]
        XCTAssertTrue(panelPizza.waitForExistence(timeout: 2), "the emoji panel shows the matches")
        app.buttons["GIFs tab"].tap()
        let query = app.staticTexts["pizza"].firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 2), "GIF search field keeps the text")
        app.buttons["Emoji tab"].tap()
        XCTAssertTrue(query.waitForExistence(timeout: 2), "emoji search field keeps the text")
        query.tap()
        XCTAssertTrue(searchResult("🍕").waitForExistence(timeout: 2))
        app.buttons["Back"].tap()
        app.buttons["Clear search"].tap()
        XCTAssertTrue(app.staticTexts["Search emoji"].firstMatch.waitForExistence(timeout: 2), "ⓧ clears the panel's search")
        XCTAssertFalse(panelPizza.exists, "and shows every category again")
        app.buttons["Letters"].tap()
        key("emoji").tap()
        XCTAssertTrue(app.staticTexts["Search emoji"].firstMatch.waitForExistence(timeout: 2), "leaving the panels clears it")
    }
}
