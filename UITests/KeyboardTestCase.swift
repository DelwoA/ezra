import XCTest

/// Finds its way through iOS: adds the keyboard, sets Full Access, and brings the keyboard on screen.
///
/// Every step checks what is already there, so each test works alone and in any order.
@MainActor
class KeyboardTestCase: XCTestCase {
    /// Made-up speech and a made-up transcript, so the tests need no microphone and no model.
    static let rawTranscript = "Um, write a function that parses the date, uh, and add a test for it."
    static let promptTranscript = "Write a function that parses the date and add a test for it."

    let app = XCUIApplication()
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    var keyboardName: String {
        Bundle(for: Self.self).infoDictionary?["KeyboardDisplayName"] as? String ?? ""
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: The Settings app

    private func openKeyboardSettings() {
        settings.terminate()
        settings.launch()
        tapSettingsRow("General")
        tapSettingsRow("Keyboard")
        let list = settings.cells["KEYBOARDS"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        list.tap()
        XCTAssertTrue(settings.buttons["Edit"].waitForExistence(timeout: 10))
    }

    private func tapSettingsRow(_ name: String) {
        let row = settings.cells.containing(NSPredicate(format: "label == %@", name)).firstMatch
        for _ in 0..<5 where !(row.waitForExistence(timeout: 3) && row.isHittable) { settings.swipeUp() }
        XCTAssertTrue(row.exists, "no row \(name)")
        row.tap()
    }

    private var keyboardRow: XCUIElement {
        settings.cells.containing(NSPredicate(format: "label BEGINSWITH %@", keyboardName)).firstMatch
    }

    /// What the last test left behind. The walk through Settings is slow, so it happens only on a change.
    private static var fullAccess: Bool?

    func setFullAccess(_ isOn: Bool) {
        guard Self.fullAccess != isOn else { return }
        XCUIDevice.shared.press(.home)
        openKeyboardSettings()
        if !keyboardRow.waitForExistence(timeout: 2) {
            settings.cells.containing(NSPredicate(format: "label BEGINSWITH 'Add New Keyboard'")).firstMatch
                .tap()
            for _ in 0..<14 where !(keyboardRow.exists && keyboardRow.isHittable) {
                settings.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(keyboardRow.exists, "iOS does not list the keyboard")
            keyboardRow.tap()
            XCTAssertTrue(settings.buttons["Edit"].waitForExistence(timeout: 10))
        }
        keyboardRow.tap()
        let toggle = settings.switches.firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        if (toggle.value as? String == "1") != isOn {
            let knob = toggle.switches.firstMatch
            (knob.exists ? knob : toggle).tap()
            let allow = settings.alerts.buttons["Allow"]
            if isOn, allow.waitForExistence(timeout: 5) { allow.tap() }
            let changed = NSPredicate(format: "value == %@", isOn ? "1" : "0")
            expectation(for: changed, evaluatedWith: toggle)
            waitForExpectations(timeout: 5)
        }
        settings.terminate()
        Self.fullAccess = isOn
    }

    // MARK: The keyboard

    /// Opens the app, which starts on its Setup page, with the keyboard under the test pad.
    @discardableResult
    func openSampleField() -> XCUIElement {
        app.launchArguments = ["--demo"]
        app.launch()
        let field = app.descendants(matching: .any)["sample"].firstMatch
        XCTAssertTrue(app.tabBars.buttons["Setup"].waitForExistence(timeout: 10))
        for _ in 0..<4 where !(field.exists && field.isHittable) { app.swipeUp() }
        field.tap()
        showKeyboard(in: app)
        // The keyboard grows once it has loaded, and the page has to follow.
        let visible = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: field)
        XCTAssertEqual(
            XCTWaiter().wait(for: [visible], timeout: 5), .completed, "the keyboard covers the pad")
        return field
    }

    /// Switches from whatever keyboard iOS shows.
    func showKeyboard(in host: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let mode = host.buttons["mode"]
        for _ in 0..<4 where !mode.waitForExistence(timeout: 4) {
            let tip = host.buttons["Continue"]
            if tip.exists { tip.tap() }
            for name in ["Next keyboard", "Next Keyboard", "Emoji"] where host.buttons[name].exists {
                host.buttons[name].firstMatch.press(forDuration: 1.5)
                let choice = host.cells.containing(NSPredicate(format: "label BEGINSWITH %@", keyboardName))
                    .firstMatch
                if choice.waitForExistence(timeout: 4) { choice.tap() }
                break
            }
        }
        if !mode.exists { screenshot("no-keyboard") }
        XCTAssertTrue(mode.exists, "the keyboard did not appear", file: file, line: line)
    }

    func key(_ name: String, in host: XCUIApplication? = nil) -> XCUIElement {
        (host ?? app).keys["key-\(name)"].firstMatch
    }

    func type(_ keys: String...) {
        for name in keys { key(name).tap() }
    }

    func selectMode(_ name: String, in host: XCUIApplication? = nil) {
        let mode = (host ?? app).buttons["mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        if mode.value as? String != name { mode.tap() }
        waitForValue(name, of: mode)
    }

    /// Taps the microphone and waits for the listening sheet to show a recording.
    func startListening() {
        app.buttons["mic-button"].tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10), "nothing is recorded")
        XCTAssertTrue(app.buttons["cancel"].exists)
        XCTAssertTrue(app.buttons["done"].isEnabled)
        XCTAssertFalse(key("a").exists, "the keys are gone while the sheet is there")
    }

    /// Records for a moment and stops.
    func dictate() {
        startListening()
        app.buttons["done"].tap()
    }

    /// The sheet is gone, and the keys are back.
    func waitForKeys(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["mic-button"].waitForExistence(timeout: 10), file: file, line: line)
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertFalse(app.buttons["done"].exists, file: file, line: line)
    }

    // MARK: Waiting

    func waitForValue(
        _ value: String, of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        wait(for: NSPredicate(format: "value == %@", value), on: element, file: file, line: line) {
            "text is \"\(element.value ?? "nothing")\", expected \"\(value)\""
        }
    }

    private func wait(
        for predicate: NSPredicate, on element: XCUIElement, file: StaticString, line: UInt,
        message: () -> String
    ) {
        let done = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [done], timeout: 10)
        XCTAssertEqual(result, .completed, message(), file: file, line: line)
    }

    func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
