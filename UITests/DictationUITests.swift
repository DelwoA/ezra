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
        assertFingersFit("clipboard", "mic-button")
        startListening()
        assertFingersFit("cancel", "done")
        screenshot("listening")
        app.buttons["done"].tap()
        waitForValue("Hi " + Self.cleanTranscript, of: field)
        waitForKeys()
        screenshot("inserted")

        // Undo removes the dictation, its space, and nothing else.
        app.buttons["undo"].tap()
        waitForValue("Hi", of: field)
        XCTAssertFalse(app.buttons["undo"].exists, "it works once")

        dictate()
        waitForValue("Hi " + Self.cleanTranscript, of: field)

        // After any key, undo is gone, so it cannot remove what the user typed.
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        type("space")
        waitForValue("Hi " + Self.cleanTranscript + " ", of: field)
        XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 5))
        type("delete")
        waitForValue("Hi " + Self.cleanTranscript, of: field)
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
        XCTAssertEqual(field.value as? String, "X")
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

    // MARK: Without the app

    /// The way it is meant to be: another app is in front, Ezra is closed, and nothing opens. Catches a keyboard that needs
    /// the app for anything, and a text that arrives twice.
    func testDictatesInAnotherAppWhileEzraIsClosed() {
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        app.terminate()
        let search = openSearchInAnotherApp()
        waitForStatus(beginningWith: "Ready", in: settings)
        screenshot("ready-while-the-app-is-closed")
        settings.buttons["mic-button"].tap()
        let done = settings.buttons["done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertTrue(settings.staticTexts["elapsed"].waitForExistence(timeout: 10), "nothing is recorded")
        screenshot("listening-while-the-app-is-closed")
        done.tap()
        waitForValue(Self.cleanTranscript, of: search)
        XCTAssertEqual(app.state, .notRunning, "a dictation must not start the app")

        // Showing the keyboard again must not insert it again.
        XCUIDevice.shared.press(.home)
        settings.activate()
        showKeyboard(in: settings)
        XCTAssertFalse(settings.buttons["insert-last"].waitForExistence(timeout: 3))
        XCTAssertEqual(search.value as? String, Self.cleanTranscript)
    }

    /// The user leaves in the middle of a sentence. Catches a recording that is lost with the keyboard, a microphone that
    /// stays on where nobody sees it, and a text that never comes, or comes twice.
    func testWhatWasSaidOutlivesTheKeyboard() {
        app.launchArguments = ["--demo"]
        app.launch()
        let search = openSearchInAnotherApp()
        waitForStatus(beginningWith: "Ready", in: settings)
        settings.buttons["mic-button"].tap()
        XCTAssertTrue(settings.staticTexts["elapsed"].waitForExistence(timeout: 10), "nothing is recorded")
        XCUIDevice.shared.press(.home)
        // The keyboard waits for a moment whether it comes back, and then writes what it has.
        sleep(6)
        settings.activate()
        if !settings.buttons["done"].exists, !element("stopped-title", in: settings).exists {
            showKeyboard(in: settings)
        }
        XCTAssertFalse(settings.buttons["done"].waitForExistence(timeout: 2), "it must not go on listening")
        screenshot("back-after-leaving")
        // iOS decides whether the field counts as the same one. If not, the sheet or the bar offers the text.
        let insert = settings.buttons["sheet-insert"]
        let chip = settings.buttons["insert-last"]
        if insert.waitForExistence(timeout: 4) {
            waitUntilTouchesCount()
            insert.tap()
        } else if chip.exists {
            chip.tap()
        }
        waitForValue(Self.cleanTranscript, of: search)
        let close = element("stopped-close", in: settings)
        if close.exists {
            waitUntilTouchesCount()
            close.tap()
        }
        XCTAssertTrue(settings.buttons["mic-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(chip.waitForExistence(timeout: 3))
        XCTAssertFalse(settings.buttons["recording-waits"].exists)
        XCTAssertEqual(search.value as? String, Self.cleanTranscript)
    }

    /// A call has the microphone. Catches a keyboard that says nothing, that listens to nothing, or that opens the app.
    func testWithoutAMicrophoneTheKeyboardSaysWhy() {
        let field = openSampleField("--no-microphone")
        waitUntilReady()
        app.buttons["mic-button"].tap()
        waitForTitle("Not recording", of: element("stopped-title", in: app))
        let fact = element("stopped-fact", in: app)
        XCTAssertTrue(fact.label.hasPrefix("The microphone is in use"), fact.label)
        XCTAssertTrue(app.buttons["sheet-try-again"].exists)
        screenshot("no-microphone")
        waitUntilTouchesCount()
        app.buttons["sheet-try-again"].tap()
        waitForTitle("Not recording", of: element("stopped-title", in: app))
        waitUntilTouchesCount()
        app.buttons["sheet-close"].tap()
        waitForKeys()
        waitUntilEmpty(field)
    }

    /// The microphone button also works like a walkie-talkie.
    func testHoldToTalkInsertsOnReleaseAndCancelsToTheLeft() {
        let field = openSampleField()
        waitUntilReady()
        dictate()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
        type("space")
        waitUntilReady()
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

    /// The home page and the setup page once nothing is missing. Catches a keyboard that leads into the app again.
    func testTheReadyCardAndNoWayIntoTheApp() {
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
        XCTAssertFalse(app.buttons["start-session"].exists, "the keyboard needs none")
        screenshot("setup-ready")

        app.tabBars.buttons["Home"].tap()
        openKeyboardAgain(on: field)
        let shortcuts = app.buttons["shortcuts"]
        XCTAssertFalse(shortcuts.exists, "the bar has the clipboard, the words and the microphone")
        openClipboard()
        XCTAssertFalse(shortcuts.exists)
    }

    /// The hidden test is offered only while its switch is on, and leaves every button wide enough for a finger.
    /// It is not started here, because the Simulator would ask for the real microphone.
    func testTheKeyboardTestIsOfferedOnlyWhileItsSwitchIsOn() {
        setSwitch("keyboard-test", isOn: false)
        openSampleField()
        waitUntilReady()
        openClipboard()
        let shortcuts = app.buttons["shortcuts"]
        XCTAssertFalse(shortcuts.exists, "there is nothing behind it")

        setSwitch("keyboard-test", isOn: true)
        openSampleField()
        waitUntilReady()
        openClipboard()
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 5))
        shortcuts.tap()
        XCTAssertTrue(app.buttons["shortcut-test"].waitForExistence(timeout: 5))
        XCTAssertFalse(shortcuts.exists, "the test takes its place")
        XCTAssertFalse(app.buttons["shortcut-glossary"].exists, "nothing in the keyboard opens the app")
        assertFingersFit("shortcuts-close", "shortcut-test")
        XCTAssertLessThanOrEqual(
            app.buttons["shortcut-test"].frame.maxX, app.buttons["shortcuts-close"].frame.minX)
        screenshot("shortcuts-with-test")
        app.buttons["shortcuts-close"].tap()
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 5))

        // Leave it as it was for the other tests.
        setSwitch("keyboard-test", isOn: false)
    }

    // MARK: Live words

    /// Catches a panel without words, words that cover a button, and a draft that ends up in the text.
    func testWordsAppearAndTheFinalTextIsInserted() {
        let field = openSampleField()
        waitUntilReady()
        startListening()
        waitForWords(in: app)
        assertNothingOverlaps(in: app)
        assertFingersFit("cancel", "done")
        screenshot("live-words")
        XCTAssertFalse((field.value as? String ?? "").contains("function"), "drafts are only shown")
        app.buttons["done"].tap()
        screenshot("live-words-after-the-tick")
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
        XCTAssertTrue(element("live-words", in: app).waitForNonExistence(timeout: 5))
        screenshot("live-words-inserted")
    }

    /// Catches a panel that is made for one height only.
    func testTheWordsFitWithThePhoneOnItsSide() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        openSampleField()
        waitUntilReady()
        startListening()
        waitForWords(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        // The buttons are as far apart as the keyboard is wide.
        let cancel = app.buttons["cancel"]
        let done = app.buttons["done"]
        let hasTurned = NSPredicate { _, _ in
            MainActor.assumeIsolated { done.frame.minX - cancel.frame.maxX > 400 }
        }
        let turned = XCTNSPredicateExpectation(predicate: hasTurned, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 10), .completed, "\(done.frame)")
        assertNothingOverlaps(in: app)
        assertFingersFit("cancel", "done")
        screenshot("live-words-on-its-side")
        app.buttons["cancel"].tap()
        waitForKeys()
    }

    /// Catches words that do not reach a keyboard in another app, and greys that nobody can read on iOS's light one.
    func testWordsAppearInALightApp() {
        XCUIDevice.shared.appearance = .light
        app.launchArguments = ["--demo"]
        app.launch()
        _ = openSearchInAnotherApp()
        waitForStatus(beginningWith: "Ready", in: settings)
        settings.buttons["mic-button"].tap()
        XCTAssertTrue(settings.buttons["done"].waitForExistence(timeout: 10))
        waitForWords(in: settings)
        assertNothingOverlaps(in: settings)
        screenshot("live-words-light")
        settings.buttons["done"].tap()
        screenshot("live-words-light-after-the-tick")
        XCTAssertTrue(settings.buttons["mic-button"].waitForExistence(timeout: 10))
    }

    /// Catches a switch that does nothing, and a panel that keeps an empty space for words that will not come.
    func testWithoutLiveWordsThePanelIsAsBefore() {
        turnLiveWordsOnAgainAfterAFailure()
        setSwitch("live-words-switch", isOn: false)
        let field = openSampleField()
        waitUntilReady()
        startListening()
        // Long enough for words, if there were any.
        waitUntilElapsed(3)
        XCTAssertFalse(element("live-words", in: app).exists)
        waitForWaveform(isLarge: true)
        assertFingersFit("cancel", "done")
        screenshot("listening-without-live-words")
        app.buttons["done"].tap()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()

        // Leave it as it was for the other tests.
        setSwitch("live-words-switch", isOn: true)
    }

    /// Catches words that stand still for the rest of a dictation once the iPhone has become too slow or too warm.
    func testThePanelGoesBackToTheWaveformWhenWordsEnd() {
        let field = openSampleField("--drafts-end")
        waitUntilReady()
        startListening()
        let words = element("live-words", in: app)
        // On a slow machine they are gone before the test can ask for anything else.
        XCTAssertTrue(words.waitForExistence(timeout: 10))
        XCTAssertTrue(words.waitForNonExistence(timeout: 20), "they end with the second draft that fails")
        waitForWaveform(isLarge: true)
        screenshot("live-words-ended")
        app.buttons["done"].tap()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
    }

    /// Catches "Say something" in front of somebody who is already speaking, because the first words take a while.
    func testSaySomethingGoesWhenTheVoiceIsHeard() {
        openSampleField("--late-voice")
        waitUntilReady()
        startListening()
        let prompt = app.staticTexts["say-something"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 4))
        screenshot("say-something")
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 12))
        XCTAssertFalse(element("live-words", in: app).exists, "no draft had words here")
        waitForWaveform(isLarge: false)
        app.buttons["cancel"].tap()
        waitForKeys()
    }

    // MARK: A dictation that stops by itself

    /// Catches a call that throws away what was said, half a text that looks like all of it, and a first touch that already
    /// types something.
    func testARecordingThatIsCutOffStillGivesItsText() {
        let field = openSampleField("--cut-off")
        waitUntilReady()
        // Not `startListening`: on a slow machine the recording is over before that has looked at every button.
        app.buttons["mic-button"].tap()
        // Nobody taps the check mark. The app writes for a moment only, and then the sheet waits for a touch.
        waitForTitle("Text inserted", of: element("stopped-title", in: app))
        let fact = element("stopped-fact", in: app)
        XCTAssertTrue(fact.label.hasPrefix("Recording stopped at"), fact.label)
        XCTAssertFalse(app.buttons["done"].exists)
        waitForValue(Self.cleanTranscript, of: field)
        screenshot("stopped-text-inserted")
        waitUntilTouchesCount()
        element("stopped-close", in: app).tap()
        waitForKeys()
        XCTAssertTrue(app.buttons["undo"].exists)
        XCTAssertFalse(app.buttons["notice"].exists, "the sheet has said it")
        waitForValue(Self.cleanTranscript, of: field)
    }

    /// The app lives, and its microphone gives nothing any more. Catches a sheet that goes on listening, buttons that no
    /// finger can hit, and a second tap in the same place that throws the recording away.
    func testTheSheetSaysThatNobodyListens() {
        let field = openSampleField("--goes-silent")
        waitUntilReady()
        startListening()
        waitForStoppedSheet()
        XCTAssertFalse(app.buttons["done"].exists)
        assertFingersFit("sheet-throw-away", "sheet-later", "sheet-get-text")
        assertApart(Self.stoppedParts, in: app)
        screenshot("stopped-dark")

        let bin = app.buttons["sheet-throw-away"]
        let spot = CGPoint(x: bin.frame.midX, y: bin.frame.midY)
        waitUntilTouchesCount()
        point(spot.x, spot.y).tap()
        let keep = app.buttons["sheet-keep"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        waitUntilTouchesCount()
        XCTAssertTrue(keep.frame.contains(spot), "\(keep.frame)")
        XCTAssertFalse(app.buttons["sheet-confirm"].frame.contains(spot))
        assertFingersFit("sheet-keep", "sheet-confirm")
        screenshot("stopped-throw-away")
        point(spot.x, spot.y).tap()
        waitForStoppedSheet()

        waitUntilTouchesCount()
        app.buttons["sheet-get-text"].tap()
        waitForValue(Self.cleanTranscript, of: field)
        waitForKeys()
        XCTAssertFalse(
            element("stopped-title", in: app).exists, "the user has asked for it, so it is no news")
    }

    /// Catches a text that comes by itself after "Later", one that is gone, and a microphone that replaces it.
    func testLaterLetsTheTextWait() {
        let field = openSampleField("--goes-silent")
        waitUntilReady()
        startListening()
        waitForStoppedSheet()
        waitUntilTouchesCount()
        app.buttons["sheet-later"].tap()
        waitForKeys()
        type("x")
        XCTAssertTrue(app.buttons["insert-last"].waitForExistence(timeout: 15))
        screenshot("stopped-later-text-waits")
        waitForValue("X", of: field)

        app.buttons["mic-button"].tap()
        waitForTitle("Not recording yet", of: element("stopped-title", in: app))
        screenshot("stopped-microphone-text-waits")
        waitUntilTouchesCount()
        app.buttons["sheet-insert"].tap()
        waitForValue("X " + Self.cleanTranscript, of: field)
        waitForKeys()
        XCTAssertFalse(app.buttons["insert-last"].exists)
    }

    /// Catches greys that nobody can read, and a sheet that is made for one height only.
    func testTheSheetInALightAppAndOnItsSide() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField("--goes-silent", "-appearance", "light")
        waitUntilReady()
        startListening()
        waitForStoppedSheet()
        screenshot("stopped-light")

        XCUIDevice.shared.orientation = .landscapeLeft
        let bin = app.buttons["sheet-throw-away"]
        let main = app.buttons["sheet-get-text"]
        let hasTurned = NSPredicate { _, _ in
            MainActor.assumeIsolated { main.frame.maxX - bin.frame.minX > 450 }
        }
        let turned = XCTNSPredicateExpectation(predicate: hasTurned, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 10), .completed, "\(main.frame)")
        assertApart(Self.stoppedParts, in: app)
        assertFingersFit("sheet-throw-away", "sheet-later", "sheet-get-text")
        screenshot("stopped-light-on-its-side")

        // Two taps, in two places, and then it is gone.
        waitUntilTouchesCount()
        bin.tap()
        let confirm = app.buttons["sheet-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        waitUntilTouchesCount()
        screenshot("stopped-throw-away-on-its-side")
        confirm.tap()
        waitForKeys()
        XCTAssertFalse(app.buttons["insert-last"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["recording-waits"].exists)
        waitUntilEmpty(field)
    }

    private static let stoppedParts = [
        "stopped-title", "stopped-fact", "stopped-words", "sheet-throw-away", "sheet-later", "sheet-get-text",
    ]

    /// The made-up microphone hears something for eight seconds, and the app takes a few more to believe that this is over.
    private func waitForStoppedSheet(file: StaticString = #filePath, line: UInt = #line) {
        waitForTitle("Recording stopped", of: element("stopped-title", in: app), file: file, line: line)
        XCTAssertTrue(
            app.buttons["sheet-get-text"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// The app is in front already, so its link leads nowhere. Catches a message that waits for a return that never
    /// comes.
    func testAMessageLeavesByItselfInTheAppToo() {
        // Without the made-up engine, and this Simulator has no model.
        app.launchArguments = [
            "-onboardingPage", "finished", "-knowsThatRecordingsAreSaved", "YES",
            "-knowsThatTheKeyboardLearns", "YES",
        ]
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

    /// Whatever kind of view it is.
    private func element(_ name: String, in host: XCUIApplication) -> XCUIElement {
        host.descendants(matching: .any)[name].firstMatch
    }

    /// Until most of the made-up sentence stands in the panel. "data" is in the drafts only.
    private func waitForWords(
        in host: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        let words = element("live-words", in: host)
        let hasWords = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS 'data'"), object: words)
        XCTAssertEqual(
            XCTWaiter().wait(for: [hasWords], timeout: 15), .completed, "the panel shows no words",
            file: file, line: line)
    }

    /// Large in the middle of the panel, or small between the two buttons. It may still be on its way.
    private func waitForWaveform(isLarge: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let waveform = element("waveform", in: app)
        let isThere = NSPredicate { _, _ in
            MainActor.assumeIsolated { isLarge == (waveform.frame.height > 45) }
        }
        let done = XCTNSPredicateExpectation(predicate: isThere, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [done], timeout: 10), .completed, "it is \(waveform.frame)", file: file,
            line: line)
    }

    /// Each part of the panel has its own place, however the phone is held.
    private func assertNothingOverlaps(
        in host: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        assertApart(
            ["cancel", "done", "live-words", "waveform", "elapsed", "listening-status"], in: host, file: file,
            line: line)
    }

    private func assertApart(
        _ names: [String], in host: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        let frames = names.map { element($0, in: host).frame }
        for (index, frame) in frames.enumerated() {
            XCTAssertFalse(frame.isEmpty, names[index], file: file, line: line)
            for other in frames.indices.dropFirst(index + 1) {
                XCTAssertFalse(
                    frame.intersects(frames[other]), "\(names[index]) and \(names[other])", file: file,
                    line: line)
            }
        }
    }

    /// The keyboard cannot get the microphone's permission or a model by itself. Catches one that opens the app, at the tap on
    /// the microphone or on the message.
    func testWhatOnlyTheAppCanDoIsSaidAndNothingOpens() {
        // Without the made-up speech. The Simulator has no model, and the permission only if another test has asked for it.
        app.launchArguments = [
            "-onboardingPage", "finished", "-knowsThatRecordingsAreSaved", "YES",
            "-knowsThatTheKeyboardLearns", "YES",
        ]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        app.terminate()
        _ = openSearchInAnotherApp()
        settings.buttons["mic-button"].tap()
        let notice = settings.buttons["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        let messages = ["Allow the microphone in ", "Model not ready, open "]
        XCTAssertTrue(messages.contains(where: notice.label.hasPrefix), notice.label)
        screenshot("only-in-the-app")
        notice.tap()
        XCTAssertFalse(app.wait(for: .runningForeground, timeout: 3), "it was opened")
        XCTAssertEqual(app.state, .notRunning)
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

    private func openClipboard(file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["clipboard"].tap()
        let title = app.descendants(matching: .any)["clipboard-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), file: file, line: line)
    }

    /// - Parameter seconds: from one to nine.
    private func waitUntilElapsed(_ seconds: Int) {
        let time = app.staticTexts["elapsed"]
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "label MATCHES %@", "Recording, ([\(seconds)-9]|[1-5][0-9]) seconds"),
            object: time)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 20), .completed, time.label)
    }

    /// The keyboard is gone after a new start or after scrolling.
    /// A test that fails while live words are off would take the words from every test after it.
    private func turnLiveWordsOnAgainAfterAFailure() {
        addTeardownBlock { @MainActor in
            if self.testRun?.hasSucceeded == false { self.setSwitch("live-words-switch", isOn: true) }
        }
    }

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
            // After a dictation that was cut off, "Recording stopped early" has the place for four seconds.
            let undo = host.buttons["undo"]
            XCTAssertTrue(undo.waitForExistence(timeout: 10))
            undo.tap()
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
