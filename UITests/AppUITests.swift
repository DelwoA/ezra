import XCTest

/// The app itself: it sets up the keyboard, and does not record.
@MainActor
final class AppUITests: KeyboardTestCase {
    func testTheAppOpensOnTheKeyboardPageAndHasNoRecorder() {
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.navigationBars[keyboardName].waitForExistence(timeout: 10))
        XCTAssertEqual(
            app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Keyboard", "Models", "Settings"])
        XCTAssertTrue(app.tabBars.buttons["Keyboard"].isSelected)
        XCTAssertFalse(app.buttons["record"].exists)
        screenshot("page-keyboard")

        // The session, without a dictation.
        let start = app.buttons["start-session"]
        for _ in 0..<3 where !(start.exists && start.isHittable) { app.swipeUp() }
        start.tap()
        let end = app.buttons["end-session"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["session-status"].label.contains("Ready until"))
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.swipeUp()
        screenshot("page-keyboard-options")

        app.tabBars.buttons["Models"].tap()
        XCTAssertTrue(app.staticTexts["Fastest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Basic accuracy"].exists)
        screenshot("page-models")
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Recommended for iPhone 12 and newer"].exists)
        screenshot("page-models-2")

        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["glossary"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["15 minutes"].exists || app.buttons["session-timeout"].exists)
        screenshot("page-settings")
        app.swipeUp()
        screenshot("page-settings-2")
    }

    /// Without the made-up microphone and model, two steps are open on this Simulator.
    func testTheSetupShowsWhatIsMissing() {
        app.launch()
        XCTAssertTrue(app.staticTexts["Allow the microphone"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Get a speech model"].exists)
        XCTAssertFalse(app.staticTexts["Ready to dictate"].exists)
        screenshot("setup")
        let models = app.buttons["Show models"]
        for _ in 0..<3 where !(models.exists && models.isHittable) { app.swipeUp() }
        models.tap()
        XCTAssertTrue(app.tabBars.buttons["Models"].isSelected)
    }
}
