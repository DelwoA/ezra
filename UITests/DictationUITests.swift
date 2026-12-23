import XCTest

/// The keyboard with Full Access, talking to the real app through the shared folder. Only the microphone
/// and the model are made up.
@MainActor
final class DictationUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(true)
    }

    func testDictatesInBothModesAndUndoesOnlyItsOwnText() {
        let field = openSampleField()
        waitUntilReady()
        app.buttons["show-keys"].tap()
        type("h", "i")
        // The microphone key goes back and starts at once.
        app.buttons["show-pad"].tap()
        let mic = app.buttons["mic-button"]
        waitForLabel("Stop", of: mic)
        screenshot("recording")
        selectMode("Prompt")
        mic.tap()
        waitForValue("hi " + Self.promptTranscript, of: field)
        waitForLabel("Dictate", of: mic)
        screenshot("inserted")

        // Undo removes the dictation, its space, and nothing else.
        app.buttons["undo"].tap()
        waitForValue("hi", of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it works once")

        selectMode("Dictation")
        dictate()
        waitForValue("hi " + Self.rawTranscript, of: field)

        // After any key, undo is gone, so it cannot remove what the user typed.
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        type("?")
        waitForValue("hi " + Self.rawTranscript + "?", of: field)
        XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 5))
        type("delete")
        waitForValue("hi " + Self.rawTranscript, of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it does not come back when the text looks the same")
        selectMode("Prompt")
    }

    func testCancelInsertsNothing() {
        let field = openSampleField()
        waitUntilReady()
        type(".")
        app.buttons["mic-button"].tap()
        waitForLabel("Stop", of: app.buttons["mic-button"])
        app.buttons["cancel"].tap()
        waitForLabel("Dictate", of: app.buttons["mic-button"])
        // Longer than the made-up engine needs to answer.
        XCTAssertFalse(app.buttons["undo"].waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, ".")
    }

    func testTheGlossaryChangesDictatedText() {
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["glossary"].firstMatch.tap()
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'a function'")).firstMatch
        if !row.waitForExistence(timeout: 2) {
            addEntry("a function", "parseDate()")
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        // The same words again are refused, and the sheet says why.
        addEntry("A Function", "other")
        XCTAssertTrue(app.staticTexts["glossary-problem"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()

        let field = openSampleField()
        waitUntilReady()
        selectMode("Prompt")
        dictate()
        waitForValue("Write parseDate() that parses the date and add a test for it.", of: field)

        // Leave the list as it was for the other tests.
        app.terminate()
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["glossary"].firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the list survives a restart")
        row.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    }

    /// The whole way from another app: the keyboard opens the app, the app records, the user goes back, and
    /// the text arrives exactly once.
    func testHandoffFromAnotherAppAndBack() {
        app.launchArguments = ["--demo"]
        app.launch()
        let search = openSearchInAnotherApp()
        waitForStatus(beginningWith: "Tap to open", in: settings)
        screenshot("session-off")
        selectMode("Prompt", in: settings)

        settings.buttons["mic-button"].tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the keyboard must open the app")
        let stop = app.buttons["record"]
        waitForLabel("Stop", of: stop)
        screenshot("handoff")
        // Let some audio arrive.
        XCTAssertFalse(app.staticTexts["transcript"].waitForExistence(timeout: 1))
        stop.tap()
        XCTAssertTrue(app.staticTexts["transcript"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["transcript"].label, Self.promptTranscript)
        screenshot("swipe-back")

        settings.activate()
        // iOS decides whether the field counts as the same one. If not, the user gets the chip.
        let chip = settings.buttons["insert-last"]
        if chip.waitForExistence(timeout: 4) {
            screenshot("chip")
            XCTAssertNotEqual(search.value as? String, Self.promptTranscript)
            chip.tap()
        }
        waitForValue(Self.promptTranscript, of: search)
        XCTAssertFalse(chip.exists)
        screenshot("back")

        // Showing the keyboard again must not insert it again.
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        settings.activate()
        XCTAssertFalse(chip.waitForExistence(timeout: 3))
        XCTAssertEqual(search.value as? String, Self.promptTranscript)
    }

    /// The app is not running at all.
    func testAColdStartFromTheKeyboard() {
        app.terminate()
        _ = openSearchInAnotherApp()
        settings.buttons["mic-button"].tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        // Started by a link, the app has no made-up engine, and this Simulator has no model.
        XCTAssertTrue(app.staticTexts["Choose a speech model"].waitForExistence(timeout: 10))
        settings.activate()
        let status = settings.staticTexts["status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let problem = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH 'No speech model'"), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [problem], timeout: 10), .completed, "status is \(status.label)")
        screenshot("no-model")
        XCTAssertFalse(settings.buttons["insert-last"].exists)
    }

    // MARK: Helpers

    /// The app answers the keyboard. If an earlier run was cut off in the middle, the keyboard first says so,
    /// and any key dismisses that.
    private func waitUntilReady() {
        waitForStatus(beginningWith: "Ready", in: app)
    }

    private func waitForStatus(
        beginningWith text: String, in host: XCUIApplication, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let status = host.staticTexts["status"]
        let predicate = NSPredicate(format: "label BEGINSWITH %@", text)
        let first = XCTNSPredicateExpectation(predicate: predicate, object: status)
        if XCTWaiter().wait(for: [first], timeout: 4) == .completed { return }
        key("delete", in: host).tap()
        let second = XCTNSPredicateExpectation(predicate: predicate, object: status)
        XCTAssertEqual(
            XCTWaiter().wait(for: [second], timeout: 10), .completed,
            "status is \"\(status.exists ? status.label : "nothing")\", expected \"\(text)\"", file: file,
            line: line)
    }

    /// The search field of the Settings app stands for any other app.
    private func openSearchInAnotherApp() -> XCUIElement {
        XCUIDevice.shared.press(.home)
        settings.launch()
        let search = settings.searchFields.firstMatch
        for _ in 0..<3 where !search.waitForExistence(timeout: 3) { settings.swipeDown() }
        search.tap()
        showKeyboard(in: settings)
        return search
    }

    private func addEntry(_ spoken: String, _ replacement: String) {
        app.buttons["glossary-add"].tap()
        let first = app.textFields["glossary-spoken"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        first.tap()
        first.typeText(spoken)
        let second = app.textFields["glossary-replacement"]
        second.tap()
        second.typeText(replacement)
        app.buttons["glossary-save"].tap()
    }
}
