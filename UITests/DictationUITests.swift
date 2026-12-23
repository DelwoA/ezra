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
        type("h", "i")
        selectMode("Prompt")
        startListening()
        screenshot("listening")
        app.buttons["done"].tap()
        waitForValue("hi " + Self.promptTranscript, of: field)
        waitForKeys()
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
        type("space")
        waitForValue("hi " + Self.rawTranscript + " ", of: field)
        XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 5))
        type("delete")
        waitForValue("hi " + Self.rawTranscript, of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it does not come back when the text looks the same")
        selectMode("Prompt")
    }

    func testCancelInsertsNothing() {
        let field = openSampleField()
        waitUntilReady()
        type("x")
        startListening()
        app.buttons["cancel"].tap()
        waitForKeys()
        // Longer than the made-up engine needs to answer.
        XCTAssertFalse(app.buttons["undo"].waitForExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "x")
    }

    /// The options in the app reach the keyboard while it is on screen.
    func testTheOptionsInTheAppChangeTheKeyboard() {
        let field = openSampleField()
        waitUntilReady()
        selectMode("Prompt")
        app.terminate()

        openSampleField()
        chooseDefaultMode("Dictation")
        openKeyboardAgain(on: field)
        waitForValue("Dictation", of: app.buttons["mode"])

        // Leave it as it was for the other tests.
        chooseDefaultMode("Prompt")
        openKeyboardAgain(on: field)
        waitForValue("Prompt", of: app.buttons["mode"])
    }

    func testTheGlossaryChangesDictatedText() {
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Customize"].tap()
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
        app.tabBars.buttons["Customize"].tap()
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
        let title = app.staticTexts["handoff-title"]
        waitForTitle("Mic armed", of: title)
        screenshot("handoff")

        // The user goes back, speaks there, and finishes on the keyboard's own sheet.
        settings.activate()
        let done = settings.buttons["done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertTrue(settings.staticTexts["elapsed"].exists)
        screenshot("listening-after-handoff")
        done.tap()
        XCTAssertTrue(settings.buttons["mic-button"].waitForExistence(timeout: 10))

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
        XCTAssertFalse(title.exists, "the page is only for the way back")
        XCTAssertTrue(app.tabBars.buttons["Setup"].isHittable)
        settings.activate()
        XCTAssertFalse(chip.waitForExistence(timeout: 3))
        XCTAssertEqual(search.value as? String, Self.promptTranscript)
    }

    /// A cover would wait behind the open editor, and the user would see no reason to go back.
    func testTheHandoffStandsInFrontOfAnOpenEditor() {
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Customize"].tap()
        app.buttons["glossary"].firstMatch.tap()
        app.buttons["glossary-add"].tap()
        let spoken = app.textFields["glossary-spoken"]
        XCTAssertTrue(spoken.waitForExistence(timeout: 5))
        spoken.tap()
        spoken.typeText("draft")

        _ = openSearchInAnotherApp()
        waitForStatus(beginningWith: "Tap to open", in: settings)
        settings.buttons["mic-button"].tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        waitForTitle("Mic armed", of: app.staticTexts["handoff-title"])
        XCTAssertFalse(app.keyboards.firstMatch.exists, "nothing may cover the page")
        screenshot("handoff-over-editor")
        let close = app.buttons["handoff-close"]
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(spoken.waitForExistence(timeout: 5))
        XCTAssertEqual(spoken.value as? String, "draft", "the draft survives")
    }

    /// During a session the microphone button also works like a walkie-talkie.
    func testHoldToTalkInsertsOnReleaseAndCancelsToTheLeft() {
        let field = openSampleField()
        waitUntilReady()
        selectMode("Prompt")
        // Without a session, a long press is a slow tap: the sheet stays until the user is done.
        // The first dictation starts the session.
        dictate()
        waitForValue(Self.promptTranscript, of: field)
        waitForKeys()
        type("space")
        waitUntilReady()
        screenshot("session-live")

        let mic = app.buttons["mic-button"]
        let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 1.5, thenDragTo: start.withOffset(CGVector(dx: -140, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.3)
        waitForKeys()
        XCTAssertFalse(app.buttons["undo"].waitForExistence(timeout: 3), "it was thrown away")
        waitForValue(Self.promptTranscript + " ", of: field)

        mic.press(forDuration: 2)
        waitForValue(Self.promptTranscript + " " + Self.promptTranscript, of: field)
        waitForKeys()
    }

    func testTheModeCanChangeDuringARecording() {
        let field = openSampleField()
        waitUntilReady()
        selectMode("Prompt")
        startListening()
        selectMode("Dictation")
        XCTAssertTrue(app.staticTexts["elapsed"].exists, "the recording goes on")
        screenshot("mode-while-listening")
        app.buttons["done"].tap()
        waitForValue(Self.rawTranscript, of: field)
        waitForKeys()
        selectMode("Prompt")
    }

    /// The Setup page once nothing is missing, and the shortcuts from the keyboard into the app.
    func testTheReadyCardAndTheShortcuts() {
        let field = openSampleField()
        waitUntilReady()
        dictate()
        waitForValue(Self.promptTranscript, of: field)
        XCTAssertTrue(app.staticTexts["The keyboard is connected and works"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["setup-done"].waitForExistence(timeout: 10))
        let start = app.buttons["start-session"]
        start.tap()
        let end = app.buttons["end-session"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["session-status"].label.contains("Mic ready for"))
        screenshot("setup-ready")
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        openKeyboardAgain(on: field)
        app.buttons["mode"].press(forDuration: 0.8)
        let glossary = app.buttons["shortcut-glossary"]
        XCTAssertTrue(glossary.waitForExistence(timeout: 5))
        screenshot("shortcuts")
        glossary.tap()
        XCTAssertTrue(app.navigationBars["Glossary"].waitForExistence(timeout: 10))
    }

    /// The app is not running at all.
    func testAColdStartFromTheKeyboard() {
        app.terminate()
        _ = openSearchInAnotherApp()
        settings.buttons["mic-button"].tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 40))
        // Started by a link, the app has no made-up engine, and this Simulator has no model.
        // A busy Mac takes a while to launch it.
        XCTAssertTrue(app.buttons["handoff-models"].waitForExistence(timeout: 30))
        screenshot("handoff-no-model")
        settings.activate()
        let notice = settings.buttons["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.label.hasPrefix("Get a model in"), notice.label)
        screenshot("no-model")
        XCTAssertFalse(settings.buttons["insert-last"].exists)
        // The message leads to the page that solves it.
        notice.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(app.navigationBars["Models"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Models"].isSelected)
    }

    // MARK: Helpers

    private func waitForTitle(
        _ text: String, of title: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let done = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", text), object: title)
        XCTAssertEqual(
            XCTWaiter().wait(for: [done], timeout: 10), .completed,
            "title is \"\(title.exists ? title.label : "nothing")\", expected \"\(text)\"", file: file,
            line: line)
    }

    private func chooseDefaultMode(_ name: String) {
        // The keyboard covers the tabs, and scrolling closes it.
        app.swipeDown()
        app.tabBars.buttons["Customize"].tap()
        let picker = app.buttons["default-mode"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        app.buttons[name].firstMatch.tap()
        app.tabBars.buttons["Setup"].tap()
    }

    /// Scrolling and the menu close the keyboard.
    private func openKeyboardAgain(on field: XCUIElement) {
        for _ in 0..<3 where !field.isHittable { app.swipeDown() }
        field.tap()
        showKeyboard(in: app)
    }

    /// The app answers the keyboard. If an earlier run was cut off in the middle, the keyboard first says so,
    /// and any key dismisses that.
    private func waitUntilReady() {
        waitForStatus(beginningWith: "Ready", in: app)
    }

    private func waitForStatus(
        beginningWith text: String, in host: XCUIApplication, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        // The bar shows no state at rest. VoiceOver finds it on the button.
        let status = host.buttons["mic-button"]
        let predicate = NSPredicate(format: "value BEGINSWITH %@", text)
        let first = XCTNSPredicateExpectation(predicate: predicate, object: status)
        if XCTWaiter().wait(for: [first], timeout: 4) == .completed { return }
        // Text that an earlier run never inserted is offered above the keys for ten minutes.
        let chip = host.buttons["insert-last"]
        if chip.exists {
            chip.tap()
            host.buttons["undo"].tap()
        }
        key("delete", in: host).tap()
        let second = XCTNSPredicateExpectation(predicate: predicate, object: status)
        XCTAssertEqual(
            XCTWaiter().wait(for: [second], timeout: 10), .completed,
            "status is \"\(status.value ?? "nothing")\", expected \"\(text)\"", file: file,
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
