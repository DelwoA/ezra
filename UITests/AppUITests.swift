import XCTest

/// The app itself once the introduction is over. It does not record.
@MainActor
final class AppUITests: KeyboardTestCase {
    func testTheAppOpensOnTheHomePageAndHasNoRecorder() {
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.navigationBars[keyboardName].waitForExistence(timeout: 10))
        XCTAssertEqual(
            app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Home", "Models", "Customize"])
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertFalse(app.buttons["record"].exists)
        screenshot("page-home")

        app.tabBars.buttons["Models"].tap()
        XCTAssertTrue(app.staticTexts["Fastest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Basic accuracy"].exists)
        screenshot("page-models")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Recommended"].exists)
        screenshot("page-models-2")

        app.tabBars.buttons["Customize"].tap()
        XCTAssertTrue(app.buttons["glossary"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["appearance-dark"].isSelected, "dark is the default")
        screenshot("page-customize")
        app.swipeUp()
        XCTAssertTrue(app.buttons["session-timeout"].exists)
        screenshot("page-customize-2")
    }

    /// Without the made-up microphone and model, there is something left to do on this Simulator.
    func testTheHomePageSaysWhatIsMissing() {
        app.resetAuthorizationStatus(for: .microphone)
        // As after a finished introduction.
        app.launchArguments = ["-onboardingPage", "finished", "-knowsThatRecordingsAreSaved", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Microphone is off"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["home-fix"].label, "Continue")
        for step in ["model", "microphone"] {
            XCTAssertEqual(
                app.descendants(matching: .any)["tick-\(step)"].firstMatch.value as? String, "Missing", step)
        }
        screenshot("home-missing")

        // Every step in detail, as the first page showed it before there was an introduction.
        openSetupPage()
        let models = app.buttons["Choose model"]
        XCTAssertTrue(models.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Allow mic"].exists)
        XCTAssertFalse(app.staticTexts["setup-done"].exists)
        screenshot("setup")
        models.tap()
        XCTAssertTrue(app.tabBars.buttons["Models"].isSelected)
    }

    /// Somebody who has used the app before it saved recordings was told that it never does. Catches a notice that never
    /// comes, and one that comes at every start.
    func testWhoeverHasUpdatedReadsOnceThatRecordingsAreSaved() {
        app.launchArguments = ["-onboardingPage", "finished", "-knowsThatRecordingsAreSaved", "NO"]
        app.launch()
        let notice = app.staticTexts["saved-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        screenshot("home-saved-notice")
        app.buttons["saved-notice-ok"].tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-onboardingPage", "finished"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        XCTAssertFalse(notice.waitForExistence(timeout: 3))
    }

    /// Catches a test page that nobody can reach, and a download of half a gigabyte without a question.
    func testTheLanguageModelTestAsksBeforeItDownloads() {
        app.launchArguments = ["--demo"]
        app.launch()
        let customize = app.tabBars.buttons["Customize"]
        XCTAssertTrue(customize.waitForExistence(timeout: 10))
        customize.tap()
        let row = app.buttons["language-model-test"]
        scroll(to: row)
        row.tap()
        XCTAssertTrue(app.staticTexts["Qwen3.5 0.8B"].waitForExistence(timeout: 5))
        let test = app.buttons["Test here"]
        XCTAssertTrue(test.exists)
        XCTAssertFalse(test.isEnabled, "without the model there is nothing to test")
        screenshot("page-language-model-test")
        app.buttons["Download"].tap()
        XCTAssertTrue(app.staticTexts["Download Qwen3.5 0.8B?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Download 532.5 MB"].exists, "the question names the size")
        screenshot("page-language-model-test-question")
        XCTAssertFalse(app.buttons["Pause"].exists, "nothing downloads before the answer")
    }

    /// Catches a build that leaves the licences out, which other people's code requires.
    func testTheAppShowsTheThirdPartyNotices() {
        app.launchArguments = ["--demo"]
        app.launch()
        let customize = app.tabBars.buttons["Customize"]
        XCTAssertTrue(customize.waitForExistence(timeout: 10))
        customize.tap()
        let row = app.buttons["third-party-notices"]
        scroll(to: row)
        row.tap()
        let first = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'llama.cpp and ggml'"))
        XCTAssertTrue(first.firstMatch.waitForExistence(timeout: 5))
        screenshot("page-notices")
    }

    /// The tab bar floats above the page, so the end of each page must stop before it.
    func testTheEndOfEachPageIsClearOfTheTabBar() {
        app.launchArguments = ["--demo"]
        app.launch()
        let last = [
            "Home": app.descendants(matching: .any)["tick-model"].firstMatch,
            "Models": app.staticTexts["Speed and accuracy compare these models with each other."],
            "Customize": app.staticTexts["Version"],
        ]
        for page in ["Home", "Models", "Customize"] {
            let tab = app.tabBars.buttons[page]
            XCTAssertTrue(tab.waitForExistence(timeout: 10))
            tab.tap()
            for _ in 0..<4 { app.swipeUp() }
            guard let end = last[page], end.waitForExistence(timeout: 5) else {
                return XCTFail("the end of \(page) is missing")
            }
            XCTAssertLessThanOrEqual(end.frame.maxY, tab.frame.minY - 16, page)
            screenshot("end-\(page)")
        }
    }
}
