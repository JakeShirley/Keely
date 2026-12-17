import XCTest

/// A scripted feature tour used to record demo videos (`make demo`).
/// Skipped unless the runner sets KEELY_DEMO=1 (TEST_RUNNER_KEELY_DEMO=1 for xcodebuild).
final class DemoTourUITests: XCTestCase {
    var app: XCUIApplication!
    private var frames: [String: CGRect] = [:]

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["KEELY_DEMO"] == "1" else {
            throw XCTSkip("Demo tour only runs with KEELY_DEMO=1")
        }
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-focusTryIt", "-resetKeyboardData"]
        app.launch()
        guard key("q").waitForExistence(timeout: 8) else { throw XCTSkip("Keyboard not active") }
        pause(1)
        cacheKeyFrames()
    }

    // MARK: Helpers

    private func key(_ label: String) -> XCUIElement {
        app.descendants(matching: .key).matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }

    private func pause(_ seconds: Double) { usleep(useconds_t(seconds * 1_000_000)) }

    /// One accessibility snapshot of the letters page, so typing taps
    /// coordinates instead of re-querying the keyboard for every character.
    private func cacheKeyFrames() {
        frames = [:]
        guard let snap = try? app.snapshot() else { return }
        func walk(_ s: XCUIElementSnapshot) {
            if s.elementType == .key { frames[s.label.lowercased()] = s.frame }
            s.children.forEach(walk)
        }
        walk(snap)
        // Snapshot frames of the keyboard are window-relative; shift them to screen space.
        if let local = frames["q"] {
            let screen = key("q").frame
            let dx = screen.minX - local.minX, dy = screen.minY - local.minY
            frames = frames.mapValues { $0.offsetBy(dx: dx, dy: dy) }
        }
    }

    private func tapPoint(_ p: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y)).tap()
    }

    private func center(_ label: String) -> XCUICoordinate {
        if let f = frames[label.lowercased()] {
            return app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
        }
        return key(label).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    private func type(_ text: String) {
        for ch in text {
            let label = ch == " " ? "space" : String(ch).lowercased()
            if let f = frames[label] { tapPoint(CGPoint(x: f.midX, y: f.midY)) } else { key(label).tap() }
        }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    // MARK: Tour

    func testDemoTour() {
        // 1. Autocorrect with the suggestion strip, then double-space period.
        type("hey thanks for teh")
        pause(1.2)
        shot("01-suggestion-strip")
        type(" recomendation")
        pause(1.2)
        shot("02-autocorrect-pending")
        key("space").doubleTap()
        pause(1.2)
        shot("03-autocorrected-double-space-period")

        // 2. Next-word prediction at a sentence start, then long-press for é.
        let prediction = app.buttons["I"]
        if prediction.waitForExistence(timeout: 2) { prediction.tap() }
        pause(0.5)
        type("love the caf")
        center("e").press(forDuration: 0.7, thenDragTo: center("e").withOffset(CGVector(dx: 78, dy: -20)))
        pause(0.4)
        shot("04-long-press-accent")
        type(" ")
        pause(0.8)

        // 3. Backspace undoes an autocorrection.
        type("teh ")
        pause(0.8)
        key("delete").tap()
        pause(1.2)
        shot("05-undo-autocorrect")
        type(" so much")
        pause(0.6)

        // 4. Swipe left on backspace: preview, then delete words.
        let del = center("delete")
        del.press(forDuration: 0.05, thenDragTo: del.withOffset(CGVector(dx: -60, dy: 0)), withVelocity: 300, thenHoldForDuration: 1.6)
        pause(1)
        shot("06-after-swipe-delete")

        // 5. Spacebar cursor control.
        let space = center("space")
        space.press(forDuration: 0.15, thenDragTo: space.withOffset(CGVector(dx: -110, dy: 0)), withVelocity: 70, thenHoldForDuration: 0.8)
        pause(0.6)
        space.press(forDuration: 0.15, thenDragTo: space.withOffset(CGVector(dx: 110, dy: 0)), withVelocity: 70, thenHoldForDuration: 0.6)
        pause(0.6)

        // 6. Caps lock and pages.
        key("shift").doubleTap()
        pause(0.6)
        shot("07-caps-lock")
        type("wow")
        key("shift").tap()
        pause(0.5)
        key("numbers").tap()
        pause(1.2)
        shot("08-numbers-page")
        key("more symbols").tap()
        pause(1.2)
        shot("09-symbols-page")
        key("letters").tap()
        pause(0.6)


        // 8. Emoji search from the emoji panel.
        key("emoji").tap()
        pause(0.8)
        app.staticTexts["Search emoji"].firstMatch.tap()
        pause(0.8)
        type("party")
        pause(1.2)
        shot("11-emoji-search")
        let party = app.collectionViews["emojiSearchResults"].cells.matching(NSPredicate(format: "label == '🎉'")).firstMatch
        if party.waitForExistence(timeout: 2) { party.tap() }
        pause(0.8)

        // 9. Emoji panel, emoticons, GIFs.
        key("emoji").tap()
        pause(1.5)
        shot("12-emoji-panel")
        let emojiGrid = app.collectionViews["emojiGrid"]
        emojiGrid.swipeLeft()
        pause(1.2)
        emojiGrid.cells.element(boundBy: 4).tap()
        pause(0.6)
        app.buttons["Emoticons tab"].tap()
        pause(1.5)
        shot("13-emoticons-panel")
        app.collectionViews["emoticonGrid"].cells.element(boundBy: 4).tap()
        pause(0.6)
        app.buttons["GIFs tab"].tap()
        pause(2)
        shot("14-gif-panel")
        app.buttons["Letters"].tap()
        pause(1.5)
        shot("15-final-text")

        // 10. Themes from the container app.
        app.terminate()
        app.launchArguments = ["-skipOnboarding"]
        app.launch()
        app.buttons["themes"].tap()
        pause(1)
        let separate = app.switches.firstMatch
        if (separate.value as? String) == "1" {
            separate.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
        pause(0.6)
        shot("16-themes-screen")
        for theme in ["Ocean", "Rose", "Glass Dark"] {
            app.buttons[theme].firstMatch.tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.buttons["tryItOut"].tap()
            let field = app.descendants(matching: .any)["tryIt"]
            _ = field.waitForExistence(timeout: 3)
            pause(1.5)
            shot("17-theme-\(theme.lowercased().replacingOccurrences(of: " ", with: "-"))")
            type("hi")
            pause(1)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(0.5)
            app.buttons["themes"].tap()
            pause(0.8)
        }

        // Reset to the default themes.
        separate.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        pause(0.5)
        app.buttons.matching(NSPredicate(format: "label == 'Light'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label == 'Dark'")).element(boundBy: 1).tap()
    }
}
