import XCTest

/// The first launch. The microphone question and the Settings app are iOS's own, the download and the speech are made up.
@MainActor
final class OnboardingUITests: KeyboardTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private var main: XCUIElement { app.buttons["page-main"] }
    private var side: XCUIElement { app.buttons["page-side"] }

    /// Every step by hand, with the buttons and the taps that the pages name, up to the home page.
    func testANewUserComesToAWorkingHomePage() {
        removeKeyboard()
        startOver()
        waitForPage("Speak. \(keyboardName) types.")
        main.tap()

        waitForPage("Get the speech model")
        XCTAssertFalse(app.descendants(matching: .any)["model-pill"].exists)
        main.tap()
        // It goes on by itself while the download runs.
        waitForPage("Let \(keyboardName) hear you")
        XCTAssertTrue(app.descendants(matching: .any)["model-pill"].exists)
        main.tap()
        answerMicrophoneQuestion("Allow")
        waitForPage("Switch on the keyboard")

        // The button leads to the page of the app in Settings, and the taps are the ones that the picture shows.
        main.tap()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 40), "Settings did not open")
        turnOnKeyboardOnAppPage()
        // iOS ends the app when Full Access changes, so the user comes back to a new start.
        app.launchArguments = []
        app.launch()
        waitForPage("Keyboard added")
        // The same again with made-up speech, for the rest of the way.
        app.launchArguments = ["--demo", "-onboardingPage", "keyboard"]
        app.launch()
        waitForPage("Keyboard added")
        main.tap()

        chooseKeyboard()
        XCTAssertTrue(app.staticTexts["Full Access"].waitForExistence(timeout: 10), "no tick for Full Access")
        waitForPage("Tap the orange mic", timeout: 30)
        // The keyboard says that it listens. The app cannot know, and its page still says what to do.
        startListening()
        app.buttons["done"].tap()
        waitForPage("It works")

        waitForPage("All set")
        // It goes home by itself.
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        let state = app.descendants(matching: .any)["home-state"].firstMatch
        XCTAssertTrue(state.label.hasPrefix("Ready."), state.label)
        for step in ["model", "microphone", "keyboard", "full-access"] {
            XCTAssertEqual(
                app.descendants(matching: .any)["tick-\(step)"].firstMatch.value as? String, "Done", step)
        }
    }

    /// Whoever says no to everything still gets through, and the home page offers what is missing.
    func testTheFlowSurvivesARefusalAndANewStart() {
        removeKeyboard()
        startOver()
        main.tap()
        waitForPage("Get the speech model")
        main.tap()
        waitForPage("Let \(keyboardName) hear you")
        main.tap()
        answerMicrophoneQuestion("Don’t Allow")
        waitForPage("The microphone is off")

        // iOS ends the app when the user changes this switch. The page is still there afterwards.
        app.terminate()
        app.launchArguments = []
        app.launch()
        waitForPage("The microphone is off")
        side.tap()

        waitForPage("Switch on the keyboard")
        main.tap()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 40), "Settings did not open")
        app.activate()
        waitForPage("Not switched on yet")
        side.tap()
        waitForPage("Nearly there")
        main.tap()

        XCTAssertTrue(app.staticTexts["Microphone is off"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["home-fix"].label, "Open Settings")
        app.terminate()
        app.launch()
        XCTAssertTrue(
            app.tabBars.buttons["Home"].waitForExistence(timeout: 10), "the introduction came again")
    }

    /// Catches a page without a way on, for whoever does not want to speak now or does not find the globe.
    func testNobodyHasToSpeakToGetPastTheLastStep() {
        setFullAccess(true)
        app.launchArguments = ["--demo", "-onboardingPage", "tryIt"]
        app.launch()
        chooseKeyboard()
        waitForPage("Tap the orange mic")
        side.tap()
        waitForPage("All set")
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
    }

    /// Whoever was set up before the introduction existed never saw it. Catches a row that leads nowhere, pages that
    /// are left out because they have a tick, and an introduction that comes again at the next start.
    func testSomeoneWhoIsSetUpCanSeeTheIntroduction() {
        setFullAccess(true)
        app.launchArguments = ["--demo"]
        app.launch()
        let customize = app.tabBars.buttons["Customize"]
        XCTAssertTrue(customize.waitForExistence(timeout: 10))
        customize.tap()
        let row = app.buttons["introduction"]
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()

        waitForPage("Speak. \(keyboardName) types.")
        for title in ["Speech model ready", "Microphone on", "Keyboard added"] {
            main.tap()
            waitForPage(title)
        }
        main.tap()
        // The keyboard has to open once, or the last page says that something is missing.
        chooseKeyboard()
        waitForPage("Tap the orange mic")
        side.tap()
        waitForPage("All set")
        // It goes on by itself.
        let state = app.descendants(matching: .any)["home-state"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 10), "it ends on the home page")
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(
            app.tabBars.buttons["Home"].waitForExistence(timeout: 10), "the introduction came again")
    }

    // MARK: Helpers

    private func startOver() {
        app.resetAuthorizationStatus(for: .microphone)
        app.launchArguments = ["--demo", "--onboarding"]
        app.launch()
    }

    /// On the page with the test field.
    private func chooseKeyboard() {
        // iOS shows the keyboard that was used last, which can be ours from an earlier test. On a slow machine it took
        // longer than five seconds, and then the page never asks for the globe.
        let mic = app.buttons["mic-button"]
        let title = "Hold the globe, choose \(keyboardName)"
        let question = app.staticTexts.matching(identifier: "page-title").matching(
            NSPredicate(format: "label == %@", title)
        ).firstMatch
        // Where our keyboard was too slow to start, iOS shows its own instead, and the page takes the silence for a
        // missing Full Access. It is put right as soon as ours is there.
        let silence = app.staticTexts["Full Access is off"]
        for _ in 0..<15
        where !mic.exists && !silence.exists && !question.waitForExistence(timeout: 1) {}
        if silence.exists {
            // So that a page that shows this too early can be found in the results.
            screenshot("Full Access is off, before the globe")
        } else if !mic.exists {
            waitForPage(title)
            waitUntilHittable(side, "no way on without the globe")
        }
        showKeyboard(in: app)
    }

    private func waitForPage(
        _ title: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line
    ) {
        let shown = app.staticTexts.matching(identifier: "page-title").matching(
            NSPredicate(format: "label == %@", title))
        XCTAssertTrue(
            shown.firstMatch.waitForExistence(timeout: timeout), "\"\(title)\" does not come", file: file,
            line: line)
        // The page before it fades out.
        _ = main.waitForExistence(timeout: 1)
        screenshot(title)
    }

    private func answerMicrophoneQuestion(_ answer: String) {
        let button = springboard.alerts.buttons[answer].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "iOS did not ask")
        button.tap()
    }
}
