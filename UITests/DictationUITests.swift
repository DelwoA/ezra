import XCTest

/// The keyboard with Full Access, talking to the real app through the shared folder. Only the microphone
/// and the model are made up.
@MainActor
final class DictationUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(true)
    }

    func testDictatesAndUndoesOnlyItsOwnText() {
        let field = openSampleField()
        waitUntilReady()
        type("h", "i")
        assertFingersFit("shortcuts", "mic-button")
        startListening()
        assertFingersFit("cancel", "done")
        screenshot("listening")
        app.buttons["done"].tap()
        waitForValue("hi " + Self.cleanTranscript, of: field)
        waitForKeys()
        screenshot("inserted")

        // Undo removes the dictation, its space, and nothing else.
        app.buttons["undo"].tap()
        waitForValue("hi", of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it works once")

        dictate()
        waitForValue("hi " + Self.cleanTranscript, of: field)

        // After any key, undo is gone, so it cannot remove what the user typed.
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        type("space")
        waitForValue("hi " + Self.cleanTranscript + " ", of: field)
        XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 5))
        type("delete")
        waitForValue("hi " + Self.cleanTranscript, of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it does not come back when the text looks the same")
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

    func testFillersStayWhileTheSwitchIsOff() {
        setSwitch("fillers", isOn: false)
        let field = openSampleField()
        waitUntilReady()
        dictate()
        waitForValue(Self.rawTranscript, of: field)
        waitForKeys()

        // Leave it as it was for the other tests.
        setSwitch("fillers", isOn: true)
        openSampleField()
        waitUntilReady()
        dictate()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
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
            XCTAssertNotEqual(search.value as? String, Self.cleanTranscript)
            chip.tap()
        }
        waitForValue(Self.cleanTranscript, of: search)
        XCTAssertFalse(chip.exists)
        screenshot("back")

        // Showing the keyboard again must not insert it again.
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        waitUntilHittable(app.tabBars.buttons["Home"], "the page is only for the way back")
        XCTAssertFalse(title.exists)
        settings.activate()
        XCTAssertFalse(chip.waitForExistence(timeout: 3))
        XCTAssertEqual(search.value as? String, Self.cleanTranscript)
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
        // Without a session, a long press is a slow tap: the sheet stays until the user is done.
        // The first dictation starts the session.
        dictate()
        waitForValue(Self.cleanTranscript, of: field)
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
        waitForValue(Self.cleanTranscript + " ", of: field)

        mic.press(forDuration: 2)
        waitForValue(Self.cleanTranscript + " " + Self.cleanTranscript, of: field)
        waitForKeys()
    }

    /// The home page and the setup page once nothing is missing, and the shortcuts from the keyboard into the app.
    func testTheReadyCardAndTheShortcuts() {
        let field = openSampleField()
        waitUntilReady()
        dictate()
        waitForValue(Self.cleanTranscript, of: field)
        app.terminate()
        app.launch()
        let state = app.descendants(matching: .any)["home-state"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        XCTAssertTrue(state.label.hasPrefix("Ready."), state.label)
        openSetupPage()
        XCTAssertTrue(app.staticTexts["setup-done"].waitForExistence(timeout: 10))
        let start = app.buttons["start-session"]
        start.tap()
        let end = app.buttons["end-session"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["session-status"].label.contains("Mic ready for"))
        screenshot("setup-ready")
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        app.tabBars.buttons["Home"].tap()
        openKeyboardAgain(on: field)
        let shortcuts = app.buttons["shortcuts"]
        // It appears a moment after the keys, once the keyboard knows that it may open the app.
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 5))
        shortcuts.tap()
        let glossary = app.buttons["shortcut-glossary"]
        XCTAssertTrue(glossary.waitForExistence(timeout: 5))
        XCTAssertFalse(shortcuts.exists, "they take its place")
        screenshot("shortcuts")
        app.buttons["shortcuts-close"].tap()
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 5))
        XCTAssertFalse(glossary.exists)
        shortcuts.tap()
        XCTAssertTrue(glossary.waitForExistence(timeout: 5))
        glossary.tap()
        XCTAssertTrue(app.navigationBars["Glossary"].waitForExistence(timeout: 10))
    }

    /// The hidden test is offered only while its switch is on, and leaves every button wide enough for a finger.
    /// It is not started here, because the Simulator would ask for the real microphone.
    func testTheKeyboardTestIsOfferedOnlyWhileItsSwitchIsOn() {
        setSwitch("keyboard-test", isOn: false)
        openSampleField()
        waitUntilReady()
        app.buttons["shortcuts"].tap()
        XCTAssertTrue(app.buttons["shortcut-glossary"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shortcut-test"].exists)

        setSwitch("keyboard-test", isOn: true)
        openSampleField()
        waitUntilReady()
        app.buttons["shortcuts"].tap()
        XCTAssertTrue(app.buttons["shortcut-test"].waitForExistence(timeout: 5))
        assertFingersFit("shortcuts-close", "shortcut-customize", "shortcut-glossary", "shortcut-test")
        XCTAssertLessThanOrEqual(
            app.buttons["shortcut-test"].frame.maxX, app.buttons["mic-button"].frame.minX)
        screenshot("shortcuts-with-test")

        // Leave it as it was for the other tests.
        setSwitch("keyboard-test", isOn: false)
    }

    /// Catches drafts that nobody turned on, a page that nobody can reach, and one that shows what was said.
    func testTheLiveWordsTestMeasuresDraftsAndShowsNoWords() {
        let field = openSampleField()
        waitUntilReady()
        // Long enough for a draft, if there were any.
        dictate(forSeconds: 3)
        waitForValue(Self.cleanTranscript, of: field)
        openLiveWordsTest()
        let toggle = app.switches["draft-while-speaking"].firstMatch
        XCTAssertEqual(toggle.value as? String, "0", "off at each start")
        let report = app.staticTexts["live-words-report"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        XCTAssertTrue(report.label.contains("1. Drafts off"), report.label)
        XCTAssertFalse(report.label.contains("Drafts on"), report.label)

        flip(toggle)
        waitForValue("1", of: toggle)
        app.tabBars.buttons["Home"].tap()
        openKeyboardAgain(on: field)
        waitUntilReady()
        dictate(forSeconds: 5)
        waitForValue(Self.cleanTranscript + " " + Self.cleanTranscript, of: field)
        openLiveWordsTest()
        XCTAssertTrue(report.label.contains("2. Drafts on"), report.label)
        XCTAssertNotNil(report.label.firstMatch(of: /Drafts: [1-9].*, failed 0/), report.label)
        XCTAssertTrue(report.label.contains("Audio up to 3 s: one draft "), report.label)
        for words in ["draft that nobody", "function", "parses"] {
            XCTAssertFalse(report.label.contains(words), report.label)
        }
        screenshot("page-live-words-test")
        app.buttons["Copy result"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 5))
        app.swipeUp()
        screenshot("page-live-words-test-end")
        setAppearance("light")
        openLiveWordsTest()
        screenshot("page-live-words-test-light")
        app.swipeUp()
        screenshot("page-live-words-test-light-end")
        // Leave it as it was for the other tests.
        setAppearance("dark")

        // The switch and the numbers end with the app.
        app.terminate()
        app.launch()
        openLiveWordsTest()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(report.exists)
        screenshot("page-live-words-test-empty")
    }

    /// The app is in front already, so its link leads nowhere. Catches a message that waits for a return that never
    /// comes.
    func testAMessageLeavesByItselfInTheAppToo() {
        // Without the made-up engine, and this Simulator has no model.
        app.launchArguments = ["-onboardingPage", "finished"]
        app.launch()
        let field = app.descendants(matching: .any)["sample"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        showKeyboard(in: app)
        app.buttons["mic-button"].tap()
        let notice = app.buttons["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertTrue(notice.waitForNonExistence(timeout: 20), "it stays")
    }

    /// The app is not running at all.
    func testAColdStartFromTheKeyboard() {
        // Once with `--demo`, so that the introduction is over.
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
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
        XCTAssertTrue(notice.label.hasPrefix("Model not ready"), notice.label)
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
            // The app comes to the front and starts to record. That took more than 10 seconds on a machine of GitHub.
            XCTWaiter().wait(for: [done], timeout: 30), .completed,
            "title is \"\(title.exists ? title.label : "nothing")\", expected \"\(text)\"", file: file,
            line: line)
    }

    /// A switch on the Customize page.
    private func setSwitch(_ identifier: String, isOn: Bool) {
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Customize"].tap()
        let toggle = app.switches[identifier].firstMatch
        scroll(to: toggle)
        XCTAssertTrue(toggle.exists)
        let value = isOn ? "1" : "0"
        if toggle.value as? String != value { flip(toggle) }
        waitForValue(value, of: toggle)
    }

    /// From any page and with the keyboard open or not. The page may still be there from the last time.
    private func openLiveWordsTest() {
        let shortcuts = app.buttons["shortcuts"]
        if shortcuts.exists {
            // The keyboard covers the tab bar.
            shortcuts.tap()
            app.buttons["shortcut-customize"].tap()
        }
        let customize = app.tabBars.buttons["Customize"]
        waitUntilHittable(customize, "the keyboard is still there")
        customize.tap()
        let page = app.navigationBars["Live words test"]
        if !page.waitForExistence(timeout: 2) {
            let row = app.buttons["live-words-test"]
            for _ in 0..<5 where !(row.exists && row.isHittable) { app.swipeUp() }
            row.tap()
        }
        XCTAssertTrue(page.waitForExistence(timeout: 5))
    }

    /// From a page that Customize leads to.
    private func setAppearance(_ name: String) {
        app.navigationBars.buttons.firstMatch.tap()
        let choice = app.buttons["appearance-\(name)"]
        for _ in 0..<5 where !(choice.waitForExistence(timeout: 1) && choice.isHittable) { app.swipeDown() }
        choice.tap()
        XCTAssertTrue(choice.isSelected)
    }

    /// Records until the sheet shows at least this time, from one second to nine, and stops.
    private func dictate(forSeconds seconds: Int) {
        startListening()
        let time = app.staticTexts["elapsed"]
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label MATCHES %@", "Recording, ([\(seconds)-9]|[1-5][0-9]) seconds"),
            object: time)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 20), .completed, time.label)
        app.buttons["done"].tap()
        waitForKeys()
    }

    /// The keyboard is gone after a new start or after scrolling.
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

    /// Catches a dark keyboard in a light app, where iOS draws a light grey around it. Ezra itself stays dark here.
    func testTheKeyboardIsAsLightAsTheAppInFront() {
        XCUIDevice.shared.appearance = .light
        openSampleField()
        screenshot("keyboard-in-a-dark-app")
        XCTAssertLessThan(brightnessOfTheBar(in: app), 0.35)
        _ = openSearchInAnotherApp()
        screenshot("keyboard-in-a-light-app")
        XCTAssertGreaterThan(brightnessOfTheBar(in: settings), 0.65)
    }

    /// From 0 to 1, in the gap to the left of the microphone, where the bar never shows anything.
    private func brightnessOfTheBar(in host: XCUIApplication) -> CGFloat {
        let mic = host.buttons["mic-button"].frame
        guard let picture = XCUIScreen.main.screenshot().image.cgImage else { return .nan }
        let scale = CGFloat(picture.width) / host.frame.width
        let spot = CGRect(x: (mic.minX - 2) * scale, y: mic.midY * scale, width: 1, height: 1)
        var grey: UInt8 = 0
        guard let pixel = picture.cropping(to: spot),
            let context = CGContext(
                data: &grey, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return .nan }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return CGFloat(grey) / 255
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
