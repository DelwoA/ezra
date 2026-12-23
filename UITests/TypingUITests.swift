import XCTest

/// The keyboard without Full Access: iOS keeps the shared folder closed, and typing must still work.
@MainActor
final class TypingUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(false)
    }

    func testTypesOnEveryLayerAndExplainsWhatIsMissing() {
        let field = openSampleField()

        // The keyboard opens with its letters, and bothers nobody with what is missing.
        XCTAssertTrue(key("q").exists, "typing comes first")
        let notice = app.buttons["notice"]
        XCTAssertFalse(notice.exists)
        screenshot("no-full-access")

        // The microphone explains, and does nothing else.
        app.buttons["mic-button"].tap()
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.hasPrefix("Enable Full Access in Settings"), notice.label)
        XCTAssertFalse(app.staticTexts["elapsed"].exists, "nothing may record")
        XCTAssertTrue(key("q").exists, "the keys stay")
        XCTAssertEqual(app.state, .runningForeground)
        screenshot("no-full-access-notice")
        XCTAssertTrue(notice.waitForNonExistence(timeout: 8), "it goes away by itself")

        // Holding the button is no other way in.
        app.buttons["mic-button"].press(forDuration: 1)
        XCTAssertFalse(app.staticTexts["elapsed"].exists)

        type("shift", "h", "e", "y", "space")
        waitForValue("Hey ", of: field)

        key("shift").doubleTap()
        type("o", "k", "shift", "a")
        waitForValue("Hey OKa", of: field)
        screenshot("letters")

        type("numbers", "1", "symbols", "#", "+")
        waitForValue("Hey OKa1#+", of: field)
        screenshot("symbols")
        type("letters", "delete", "delete")
        waitForValue("Hey OKa1", of: field)

        // Holding delete goes on until everything is gone, and then does no harm.
        key("delete").press(forDuration: 3)
        type("z")
        waitForValue("z", of: field)
    }

    func testTheSpaceBarMovesTheCursorAndTypesAFullStop() {
        let field = openSampleField()
        type("a", "b", "c")

        // Hold, slide to the left, type: the letter lands inside the word, and no space is typed.
        let space = key("space")
        let start = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -22, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.1)
        type("x")
        waitForValue("axbc", of: field)

        // Back to the end, past which it cannot go.
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.1)
        space.doubleTap()
        waitForValue("axbc. ", of: field)
    }

    func testASwipeOnDeleteRemovesAWord() {
        let field = openSampleField()
        type("a", "b", "space", "c", "d", "e")
        waitForValue("ab cde", of: field)
        let start = key("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: -70, dy: 0)))
        waitForValue("ab ", of: field)
    }

    func testModeIsRememberedAndTheGlobeLeaves() {
        openSampleField()
        selectMode("Dictation")
        app.terminate()
        openSampleField()
        waitForValue("Dictation", of: app.buttons["mode"])
        selectMode("Prompt")

        // iPhones without a home button show Apple's globe below the keyboard, and then ours must be gone.
        let globe = app.buttons["globe-key"]
        if globe.exists {
            globe.tap()
            XCTAssertTrue(app.buttons["mode"].waitForNonExistence(timeout: 5))
        } else {
            XCTAssertTrue(app.buttons["Next keyboard"].exists)
        }
    }

    /// In landscape there is little room between the title and the keyboard.
    func testTheTestPadIsNotCutOffInLandscape() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        XCUIDevice.shared.orientation = .landscapeLeft
        let title = app.navigationBars[keyboardName]
        let mode = app.buttons["mode"]
        for text in ["", "hi"] {
            for letter in text { type(String(letter)) }
            let isClear = NSPredicate { _, _ in
                MainActor.assumeIsolated {
                    field.frame.minY >= title.frame.maxY + 12 && field.frame.maxY <= mode.frame.minY
                }
            }
            let done = XCTNSPredicateExpectation(predicate: isClear, object: nil)
            XCTAssertEqual(
                XCTWaiter().wait(for: [done], timeout: 10), .completed,
                "title \(title.frame), field \(field.frame), keyboard \(mode.frame)")
        }
        waitForValue("hi", of: field)
        screenshot("landscape")
        // Turning back keeps the text, the keyboard and the rest of the page.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["Quick Test Pad"].waitForExistence(timeout: 5))
        XCTAssertTrue(key("a").exists)
        waitForValue("hi", of: field)
    }
}
