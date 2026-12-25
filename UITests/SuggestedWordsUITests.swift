import XCTest

/// The three words above the keys. Everything but the dictation works without Full Access, like all typing.
///
/// These tests also run on a real iPhone. There they leave Settings alone, so the keyboard must be added and have
/// Full Access already.
@MainActor
final class SuggestedWordsUITests: KeyboardTestCase {
    private func prepare(fullAccess: Bool) {
        #if targetEnvironment(simulator)
            setFullAccess(fullAccess)
        #endif
    }

    private var left: XCUIElement { app.buttons["word-left"] }
    private var best: XCUIElement { app.buttons["word-best"] }
    private var right: XCUIElement { app.buttons["word-right"] }

    /// The words follow the keys a moment later.
    private func waitFor(
        _ word: String, in place: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let isThere = NSPredicate(format: "exists == true AND label == %@", word)
        let done = XCTNSPredicateExpectation(predicate: isThere, object: place)
        XCTAssertEqual(
            XCTWaiter().wait(for: [done], timeout: 10), .completed,
            "\"\(place.exists ? place.label : "nothing")\" instead of \"\(word)\"", file: file, line: line)
    }

    private func assertThreePlaces(file: StaticString = #filePath, line: UInt = #line) {
        for place in [left, best, right] {
            XCTAssertTrue(place.waitForExistence(timeout: 5), file: file, line: line)
        }
        assertFingersFit("word-left", "word-best", "word-right", file: file, line: line)
        let widths = [left, best, right].map { $0.frame.width }
        XCTAssertEqual(widths[0], widths[1], accuracy: 1, file: file, line: line)
        XCTAssertEqual(widths[1], widths[2], accuracy: 1, file: file, line: line)
        XCTAssertLessThanOrEqual(
            right.frame.maxX, app.buttons["mic-button"].frame.minX, file: file, line: line)
    }

    /// Catches a word that is added to the letters instead of replacing them, a missing space, a full stop behind a
    /// space, and places that move when their words change.
    func testATapFinishesTheWordAndTheNextWordsFollow() {
        prepare(fullAccess: false)
        let field = openSampleField()
        waitFor("Thanks", in: best)
        assertThreePlaces()
        screenshot("words-start-of-a-sentence")

        type("s", "e", "e", "space")
        XCTAssertTrue(best.waitForExistence(timeout: 5))
        let frames = [left, best, right].map { $0.frame }
        type("t", "o", "m", "o", "r")
        waitFor("tomorrow", in: best)
        XCTAssertEqual(left.label, "tomor", "what was typed can stay")
        XCTAssertEqual([left, best, right].map { $0.frame }, frames, "nothing moves")
        screenshot("words-while-typing")
        best.tap()
        waitForValue("See tomorrow ", of: field)

        // Three likely next words, none of which is the one that was just typed.
        waitFor("morning", in: best)
        assertThreePlaces()
        screenshot("words-after-a-space")
        best.tap()
        waitForValue("See tomorrow morning ", of: field)
        type("numbers", ".")
        waitForValue("See tomorrow morning.", of: field)
    }

    /// Catches a word that changes by itself, and one that cannot be kept as it was typed.
    func testAMistakeIsCorrectedOnlyByATap() {
        prepare(fullAccess: false)
        let field = openSampleField()
        type("i", "n", "space", "t", "e", "h")
        waitFor("teh", in: left)
        waitFor("the", in: best)
        screenshot("words-correction")
        type("space")
        waitForValue("In teh ", of: field)
        type("delete")
        waitFor("teh", in: left)
        waitFor("the", in: best)
        best.tap()
        waitForValue("In the ", of: field)
        type("t", "e", "h")
        waitFor("teh", in: left)
        left.tap()
        waitForValue("In the teh ", of: field)
    }

    /// Catches an "i" that stays small, a delete that does not bring it back, and one that is changed again after that.
    func testASingleIBecomesACapitalAndOneDeleteTakesItBack() {
        prepare(fullAccess: false)
        let field = openSampleField()
        type("s", "o", "space", "i", "space")
        waitForValue("So I ", of: field)
        type("delete")
        waitForValue("So i", of: field)
        type("space")
        waitForValue("So i ", of: field)
    }

    /// The same for a text replacement. iOS comes with one, and the test is skipped where somebody has removed it.
    func testATextReplacementIsWrittenOutAndOneDeleteTakesItBack() throws {
        prepare(fullAccess: false)
        let field = openSampleField()
        type("s", "o", "space", "o", "m", "w")
        waitForValue("So omw", of: field)
        let offered = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == 'On my way!'"), object: best)
        guard XCTWaiter().wait(for: [offered], timeout: 5) == .completed else {
            throw XCTSkip("iOS gives the keyboard no text replacement here")
        }
        type("space")
        waitForValue("So On my way! ", of: field)
        type("delete")
        waitForValue("So omw", of: field)
        type("space")
        waitForValue("So omw ", of: field)
    }

    /// Catches an emoji that is added to the word instead of replacing it, one that removes a finished word, a missing
    /// space, half an emoji after a delete, and one that takes the place of the best word. Somebody who uses the other of
    /// the two emoji more often sees that one first.
    func testAWordOffersItsEmoji() {
        prepare(fullAccess: false)
        let field = openSampleField()
        let emoji = app.buttons["emoji-suggestion"]
        type("t", "i", "c", "k")
        XCTAssertTrue(emoji.waitForExistence(timeout: 10))
        let tick = emoji.label
        XCTAssertTrue(["✅", "☑️"].contains(tick), tick)
        XCTAssertTrue(best.exists)
        XCTAssertFalse(right.exists, "the emoji has its place")
        XCTAssertGreaterThanOrEqual(emoji.frame.minX, best.frame.maxX - 1)
        assertFingersFit("word-best", "emoji-suggestion")
        screenshot("words-emoji")
        emoji.tap()
        waitForValue("\(tick) ", of: field)
        XCTAssertTrue(emoji.waitForNonExistence(timeout: 5))
        type("delete", "delete")
        waitUntilEmpty(field)

        type("t", "i", "c", "k", "space")
        waitForValue("Tick ", of: field)
        XCTAssertTrue(emoji.waitForExistence(timeout: 10))
        screenshot("words-emoji-after-a-space")
        emoji.tap()
        waitForValue("Tick \(tick) ", of: field)
    }

    /// Catches words that go into the middle of another word, or that change the text after the cursor.
    func testTheTextAfterTheCursorStays() {
        prepare(fullAccess: false)
        let field = openSampleField()
        type("t", "e", "h", "space", "e", "n", "d")
        waitForValue("Teh end", of: field)
        // More steps than there are letters, so the cursor stops at the start of the text.
        let space = key("space").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        space.press(
            forDuration: 0.6, thenDragTo: space.withOffset(CGVector(dx: -120, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.1)
        waitFor("Thanks", in: best)
        best.tap()
        waitForValue("Thanks Teh end", of: field)
        type("i", "n")
        waitForValue("Thanks inTeh end", of: field)
        XCTAssertTrue(best.waitForNonExistence(timeout: 5), "the cursor is inside a word")
        screenshot("words-inside-a-word")
    }

    /// Catches words in a field that asked for none. This one holds spellings that iOS would call mistakes.
    func testAFieldThatWantsNoHelpGetsNone() {
        prepare(fullAccess: false)
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Customize"].tap()
        app.buttons["glossary"].firstMatch.tap()
        app.buttons["glossary-add"].tap()
        let field = app.textFields["glossary-spoken"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        showKeyboard(in: app)
        type("t", "e", "h")
        waitForValue("teh", of: field)
        XCTAssertFalse(best.waitForExistence(timeout: 2))
        XCTAssertFalse(left.exists || right.exists)
        screenshot("words-quiet-field")
        app.buttons["Cancel"].tap()
    }

    /// Catches places that are too low or run into the microphone while the phone lies on its side.
    func testTheWordsInLandscape() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        prepare(fullAccess: false)
        let field = openSampleField()
        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(key("t"), "the keyboard has not turned")
        type("t", "o", "m", "o", "r")
        waitFor("Tomorrow", in: best)
        assertThreePlaces()
        screenshot("words-landscape")
        best.tap()
        waitForValue("Tomorrow ", of: field)
    }

    /// Catches words that cannot be read in a light app. The choice of the app counts for this start only.
    func testTheWordsInALightApp() {
        prepare(fullAccess: false)
        openSampleField("-appearance", "light")
        waitFor("Thanks", in: best)
        screenshot("words-light-start-of-a-sentence")
        type("t", "e", "h")
        waitFor("Teh", in: left)
        waitFor("The", in: best)
        screenshot("words-light-correction")
    }

    /// Catches an Undo that is gone because of the words, one that covers them, and a word that is glued to the
    /// dictated text.
    func testUndoStandsBesideTheNextWordsAfterADictation() {
        prepare(fullAccess: true)
        let field = openSampleField()
        waitForWarmApp()
        dictate()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
        let undo = app.buttons["undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        waitFor("Thanks", in: best)
        XCTAssertTrue(right.exists)
        XCTAssertFalse(left.exists, "Undo has the first place")
        XCTAssertLessThanOrEqual(undo.frame.maxX, best.frame.minX)
        assertFingersFit("undo", "word-best", "word-right")
        screenshot("words-after-a-dictation")
        undo.tap()
        waitUntilEmpty(field)
        waitFor("Thanks", in: best)
        XCTAssertTrue(left.waitForExistence(timeout: 5), "its place is free again")

        dictate()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
        waitFor("Thanks", in: best)
        best.tap()
        waitForValue(Self.cleanTranscript + " Thanks ", of: field)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 5), "it must not remove what came later")
    }

    /// The app answers the keyboard, so the microphone records at once.
    private func waitForWarmApp() {
        let mic = app.buttons["mic-button"]
        let done = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH 'Ready'"), object: mic)
        XCTAssertEqual(
            XCTWaiter().wait(for: [done], timeout: 10), .completed, "\(mic.value ?? "nothing")")
    }
}
