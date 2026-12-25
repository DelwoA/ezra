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

        type("h", "e", "y", "space")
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
        waitForValue("Z", of: field)
    }

    /// Catches a capital that does not come by itself or comes late, one that comes back after a tap has taken it away, and
    /// caps lock that needs three taps then.
    func testCapitalsComeByThemselvesAndGoWithATap() {
        let field = openSampleField()
        XCTAssertTrue(key("shift").isSelected, "a text starts here")
        type("h", "i", "numbers", ".", "space")
        XCTAssertTrue(key("shift").isSelected, "a sentence starts here")
        screenshot("capital-by-itself")
        type("o", "h", "numbers", ".", "space", "shift", "n", "o")
        waitForValue("Hi. Oh. no", of: field)

        type("numbers", ".", "space")
        key("shift").doubleTap()
        type("o", "k")
        waitForValue("Hi. Oh. no. OK", of: field)
        // Caps lock ends when the letters come back.
        type("numbers", "letters", "a")
        waitForValue("Hi. Oh. no. OKa", of: field)
    }

    /// Catches a quick slide from 123 that types the letter below the finger, as it once did, a slide from shift that types
    /// nothing, and numbers that stay after a slide or an apostrophe.
    func testASlideFrom123TypesASymbolAndOneFromShiftACapital() {
        let field = openSampleField()
        type("a")
        // 5 is where T was.
        slide(from: "numbers", to: "t")
        waitForValue("A5", of: field)
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), "the letters are back")
        slide(from: "shift", to: "d")
        type("e")
        waitForValue("A5De", of: field)

        type("numbers", "'")
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), "an apostrophe leads back")
        type("s")
        waitForValue("A5De's", of: field)
    }

    /// Quicker than a hold.
    private func slide(from name: String, to other: String) {
        middle(of: key(name)).press(
            forDuration: 0, thenDragTo: middle(of: key(other)), withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// Catches a Return that looks ready while there is nothing to search for, and one that stays grey. The search field
    /// of iOS asks for this.
    func testReturnIsGreyWhileThereIsNothingToSearchFor() {
        let search = openSearchInAnotherApp()
        let enter = key("return", in: settings)
        XCTAssertTrue(enter.waitForExistence(timeout: 5))
        XCTAssertFalse(enter.isEnabled)
        screenshot("return-grey")
        key("a", in: settings).tap()
        let isReady = NSPredicate(format: "enabled == true")
        expectation(for: isReady, evaluatedWith: enter)
        waitForExpectations(timeout: 5)
        key("delete", in: settings).tap()
        waitUntilEmpty(search)
        expectation(for: NSPredicate(format: "enabled == false"), evaluatedWith: enter)
        waitForExpectations(timeout: 5)
    }

    /// Catches a clipboard that is empty without a word, a button that can do nothing, and a panel that nobody can
    /// leave.
    func testTheClipboardSaysThatItNeedsFullAccess() {
        let field = openSampleField()
        type("a")
        app.buttons["clipboard"].tap()
        XCTAssertTrue(app.staticTexts["The clipboard needs Full Access."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["clipboard-turn-on"].exists)
        XCTAssertFalse(app.buttons["shortcuts"].exists, "the keyboard cannot open the app")
        XCTAssertFalse(app.descendants(matching: .any)["clip-0"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["clipboard-note"].exists)
        screenshot("clipboard-no-full-access")
        // The keys below it work.
        type("delete")
        waitUntilEmpty(field)
        type("letters")
        waitForKeys()
        type("b")
        waitForValue("B", of: field)
    }

    func testTheSpaceBarMovesTheCursorAndTypesAFullStop() {
        let field = openSampleField()
        type("a", "b", "c")

        // Hold, slide to the left, type: the letter lands inside the word, and no space is typed.
        let space = key("space")
        let start = space.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: -22, dy: 0)),
            withVelocity: Self.exact,
            thenHoldForDuration: 0.1)
        type("x")
        waitForValue("Axbc", of: field)

        // Back to the end, past which it cannot go.
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.1)
        space.doubleTap()
        waitForValue("Axbc. ", of: field)
    }

    func testASwipeOnDeleteRemovesAWord() {
        let field = openSampleField()
        type("a", "b", "space", "c", "d", "e")
        waitForValue("Ab cde", of: field)
        let start = key("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: -70, dy: 0)))
        waitForValue("Ab ", of: field)
    }

    func testTheGlobeLeaves() {
        openSampleField()
        // iPhones without a home button show Apple's globe below the keyboard, and then ours must be gone.
        let globe = app.buttons["globe-key"]
        if globe.exists {
            globe.tap()
            XCTAssertTrue(app.buttons["mic-button"].waitForNonExistence(timeout: 5))
        } else {
            XCTAssertTrue(app.buttons["Next keyboard"].exists)
        }
    }

    /// In landscape there is little room between the title and the keyboard.
    func testTheTestFieldIsNotCutOffInLandscape() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        XCUIDevice.shared.orientation = .landscapeLeft
        let title = app.navigationBars[keyboardName]
        let mic = app.buttons["mic-button"]
        for text in ["", "hi"] {
            for letter in text { type(String(letter)) }
            let isClear = NSPredicate { _, _ in
                MainActor.assumeIsolated {
                    field.frame.minY >= title.frame.maxY + 12 && field.frame.maxY <= mic.frame.minY
                }
            }
            let done = XCTNSPredicateExpectation(predicate: isClear, object: nil)
            XCTAssertEqual(
                XCTWaiter().wait(for: [done], timeout: 10), .completed,
                "title \(title.frame), field \(field.frame), keyboard \(mic.frame)")
        }
        waitForValue("Hi", of: field)
        assertFingersFit("mic-button")
        screenshot("landscape")
        // Turning back keeps the text, the keyboard and the rest of the page.
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.descendants(matching: .any)["home-state"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(key("a").exists)
        waitForValue("Hi", of: field)
    }
}
