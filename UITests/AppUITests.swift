import XCTest

/// The app itself: it sets up the keyboard, and does not record.
@MainActor
final class AppUITests: KeyboardTestCase {
    func testTheAppOpensOnTheSetupPageAndHasNoRecorder() {
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.navigationBars[keyboardName].waitForExistence(timeout: 10))
        XCTAssertEqual(
            app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Setup", "Models", "Customize"])
        XCTAssertTrue(app.tabBars.buttons["Setup"].isSelected)
        XCTAssertFalse(app.buttons["record"].exists)
        screenshot("page-setup")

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

    /// Without the made-up microphone and model, two steps are open on this Simulator.
    func testTheSetupShowsWhatIsMissing() {
        app.launch()
        let models = app.buttons["Choose model"]
        XCTAssertTrue(models.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Allow mic"].exists)
        XCTAssertFalse(app.staticTexts["setup-done"].exists)
        screenshot("setup")
        models.tap()
        XCTAssertTrue(app.tabBars.buttons["Models"].isSelected)
    }

    /// The tab bar floats above the page, so the end of each page must stop before it.
    func testTheEndOfEachPageIsClearOfTheTabBar() {
        app.launchArguments = ["--demo"]
        app.launch()
        let last = [
            "Setup": app.descendants(matching: .any)["sample"].firstMatch,
            "Models": app.staticTexts["Speed and accuracy compare these models with each other."],
            "Customize": app.staticTexts["Version"],
        ]
        for page in ["Setup", "Models", "Customize"] {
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
