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

        // Dictation explains, and does nothing else.
        XCTAssertEqual(app.staticTexts["status"].label.prefix(18), "Full Access is off")
        XCTAssertTrue(app.staticTexts["detail"].label.contains("Turn on Full Access to dictate"))
        screenshot("no-full-access")
        app.buttons["mic-button"].tap()
        XCTAssertFalse(app.staticTexts["elapsed"].waitForExistence(timeout: 1.5), "nothing may record")
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.buttons["cancel"].exists)

        // Keys on the pad.
        type("?", "delete", ".")
        waitForValue(".", of: field)
        type("delete")

        app.buttons["show-keys"].tap()
        XCTAssertTrue(key("q").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["mic-button"].exists, "only one view exists at a time")
        type("shift", "h", "e", "y", "space")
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
        waitForValue("Try the keyboard here", of: field)
        type("space", "z")
        waitForValue(" z", of: field)
    }

    func testModeIsRememberedAndTheGlobeLeaves() {
        openSampleField()
        selectMode("Dictation")
        app.terminate()
        openSampleField()
        XCTAssertTrue(app.segmentedControls["mode"].buttons["Dictation"].isSelected)
        selectMode("Prompt")
        XCTAssertTrue(app.segmentedControls["mode"].buttons["Prompt"].isSelected)

        // iPhones without a home button show Apple's globe below the keyboard, and then ours must be gone.
        let globe = app.buttons["globe-key"]
        if globe.exists {
            globe.tap()
            XCTAssertTrue(app.segmentedControls["mode"].waitForNonExistence(timeout: 5))
        } else {
            XCTAssertTrue(app.buttons["Next keyboard"].exists)
        }
    }
}
