import XCTest

/// Finds its way through iOS: adds the keyboard, sets Full Access, and brings the keyboard on screen.
///
/// Every step checks what is already there, so each test works alone and in any order.
@MainActor
class KeyboardTestCase: XCTestCase {
    /// Made-up speech and a made-up transcript, so the tests need no microphone and no model.
    static let rawTranscript = "Um, write a function that parses the date, uh, and add a test for it."
    static let cleanTranscript = "Write a function that parses the date and add a test for it."

    let app = XCUIApplication()
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    var keyboardName: String {
        Bundle(for: Self.self).infoDictionary?["KeyboardDisplayName"] as? String ?? ""
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    // MARK: The Settings app

    /// Xcode installs the app when a run starts it for the first time. That fails if the keyboard was switched on in
    /// Settings just before, so a run that begins in Settings starts the app once first.
    private static var isInstalled = false

    private func openKeyboardSettings() {
        if !Self.isInstalled {
            // Not `app`, so that the arguments of the test stay as they are.
            let first = XCUIApplication()
            first.launchArguments = ["--demo"]
            first.launch()
            first.terminate()
            Self.isInstalled = true
        }
        settings.terminate()
        settings.launch()
        tapSettingsRow("General")
        tapSettingsRow("Keyboard")
        let list = settings.cells["KEYBOARDS"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10))
        list.tap()
        XCTAssertTrue(settings.buttons["Edit"].waitForExistence(timeout: 10))
    }

    private func settingsCell(_ name: String) -> XCUIElement {
        settings.cells.containing(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func tapSettingsRow(_ name: String) {
        let row = settingsCell(name)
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
        turn(settings.switches.firstMatch, isOn: isOn)
        settings.terminate()
        Self.fullAccess = isOn
    }

    /// A switch in Settings. Turning Full Access on brings a warning.
    private func turn(_ toggle: XCUIElement, isOn: Bool) {
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        guard (toggle.value as? String == "1") != isOn else { return }
        flip(toggle)
        let allow = settings.alerts.buttons["Allow"]
        if isOn, allow.waitForExistence(timeout: 5) { allow.tap() }
        let changed = NSPredicate(format: "value == %@", isOn ? "1" : "0")
        expectation(for: changed, evaluatedWith: toggle)
        waitForExpectations(timeout: 5)
    }

    /// Does what the introduction says, after its button has opened Settings.
    func turnOnKeyboardOnAppPage() {
        let keyboards = settingsCell("Keyboards")
        if !keyboards.waitForExistence(timeout: 5) {
            // The Simulator opens the first page of Settings. The introduction names the way from there.
            tapSettingsRow("Apps")
            tapSettingsRow(keyboardName)
        }
        XCTAssertTrue(keyboards.waitForExistence(timeout: 10), "this is not the page of the app")
        screenshot("settings-app-page")
        keyboards.tap()
        turn(settings.switches[keyboardName].firstMatch, isOn: true)
        turn(settings.switches["Allow Full Access"].firstMatch, isOn: true)
        screenshot("settings-keyboards")
        Self.fullAccess = true
    }

    /// Settings has this row only after iOS has asked once. Returns false if it is not there.
    func allowPastingFromOtherApps() -> Bool {
        settings.terminate()
        settings.launch()
        tapSettingsRow("Apps")
        tapSettingsRow(keyboardName)
        let row = settingsCell("Paste from Other Apps")
        guard row.waitForExistence(timeout: 5) else { return false }
        row.tap()
        tapSettingsRow("Allow")
        settings.terminate()
        return true
    }

    /// As on an iPhone where nobody has added it.
    func removeKeyboard() {
        openKeyboardSettings()
        if keyboardRow.waitForExistence(timeout: 2) {
            keyboardRow.swipeLeft()
            settings.buttons["Delete"].firstMatch.tap()
            XCTAssertTrue(keyboardRow.waitForNonExistence(timeout: 5))
        }
        settings.terminate()
        Self.fullAccess = nil
    }

    /// The middle of a row with a switch does not react everywhere, but the switch inside it does.
    func flip(_ toggle: XCUIElement) {
        let knob = toggle.switches.firstMatch
        (knob.exists ? knob : toggle).tap()
    }

    // MARK: The keyboard

    /// Opens the app, which starts on its home page, with the keyboard under the test field.
    /// - Parameter arguments: more of them, such as a choice that counts for this start only.
    @discardableResult
    func openSampleField(_ arguments: String...) -> XCUIElement {
        app.launchArguments = ["--demo"] + arguments
        app.launch()
        let field = app.descendants(matching: .any)["sample"].firstMatch
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        scroll(to: field)
        field.tap()
        showKeyboard(in: app)
        // The keyboard grows once it has loaded, and the page has to follow.
        waitUntilHittable(field, "the keyboard covers the field")
        return field
    }

    /// The search field of the Settings app stands for any other app.
    func openSearchInAnotherApp() -> XCUIElement {
        XCUIDevice.shared.press(.home)
        settings.launch()
        let search = settings.searchFields.firstMatch
        for _ in 0..<3 where !search.waitForExistence(timeout: 3) { settings.swipeDown() }
        search.tap()
        showKeyboard(in: settings)
        return search
    }

    /// Something may still cover it, or move away with an animation.
    func waitUntilHittable(
        _ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        wait(for: NSPredicate(format: "hittable == true"), on: element, file: file, line: line) { message }
    }

    /// Down the page, until the element is above the floating tab bar. Below the bar iOS calls it hittable too, but
    /// the tap lands on the bar.
    func scroll(to element: XCUIElement) {
        let bar = app.tabBars.firstMatch
        let title = app.navigationBars.firstMatch
        for _ in 0..<12 {
            if element.waitForExistence(timeout: 1) {
                if element.isHittable, element.frame.maxY < bar.frame.minY { return }
                let top = title.exists ? title.frame.maxY : 0
                let distance = (top + bar.frame.minY) / 2 - element.frame.midY
                // In landscape one swipe is longer than what is on the screen, and carries it behind the title.
                if !element.frame.isEmpty, element.frame.midY < top {
                    dragDown(by: min(distance, bar.frame.minY - top - 20), from: top + 10)
                    continue
                }
            }
            // A faster one can fly past it on a small iPhone.
            app.swipeUp(velocity: .slow)
        }
    }

    /// Beside the cards, so that it moves no switch. The finger rests at the end, so the page does not go on by itself.
    private func dragDown(by distance: CGFloat, from y: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.maxX - 6, dy: y))
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
            withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// The page with every step of the setup and the session, from any tab.
    func openSetupPage() {
        app.tabBars.buttons["Customize"].tap()
        let row = app.buttons["setup"].firstMatch
        scroll(to: row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Setup"].waitForExistence(timeout: 5))
    }

    /// A switch on the Customize page.
    func setSwitch(_ identifier: String, isOn: Bool) {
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

    /// Switches from whatever keyboard iOS shows.
    func showKeyboard(in host: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let mic = host.buttons["mic-button"]
        for _ in 0..<4 where !mic.waitForExistence(timeout: 4) {
            throwAwayOldDictation(in: host)
            if mic.exists { break }
            // iOS takes its tip away by itself, perhaps between the question and the tap. That would end the test.
            let tip = host.buttons["Continue"].firstMatch
            if tip.exists, let place = try? tip.snapshot().frame {
                host.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
            }
            for name in ["Next keyboard", "Next Keyboard", "Emoji"] where host.buttons[name].exists {
                host.buttons[name].firstMatch.press(forDuration: 1.5)
                let choice = host.cells.containing(NSPredicate(format: "label BEGINSWITH %@", keyboardName))
                    .firstMatch
                if choice.waitForExistence(timeout: 4) { choice.tap() }
                break
            }
        }
        if !mic.exists { screenshot("no-keyboard") }
        XCTAssertTrue(mic.exists, "the keyboard did not appear", file: file, line: line)
    }

    /// One that an earlier run has left behind stands in front of the keys.
    private func throwAwayOldDictation(in host: XCUIApplication) {
        for name in ["sheet-close", "sheet-throw-away", "sheet-confirm"] where host.buttons[name].exists {
            waitUntilTouchesCount()
            host.buttons[name].tap()
        }
    }

    /// The sheet of a stopped dictation ignores every touch for half a second after a change.
    func waitUntilTouchesCount() { RunLoop.current.run(until: .now + 0.7) }

    func key(_ name: String, in host: XCUIApplication? = nil) -> XCUIElement {
        (host ?? app).keys["key-\(name)"].firstMatch
    }

    /// A place on the screen. It stays the same when what is there moves or goes away, unlike a coordinate that was
    /// made from an element.
    func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    func type(_ keys: String...) {
        for name in keys { key(name).tap() }
    }

    /// Shift turns itself on at the start of a text. For tests that need a word in small letters.
    func takeBackCapital(in host: XCUIApplication? = nil) {
        let shift = key("shift", in: host)
        if shift.isSelected { shift.tap() }
    }

    func middle(of key: XCUIElement) -> XCUICoordinate { point(key.frame.midX, key.frame.midY) }

    /// So slow that the cursor moves one character for every 9 points. A quicker finger takes it further.
    static let exact: XCUIGestureVelocity = 50

    /// Holds a key, slides by this much, and lets go.
    func hold(_ name: String, slide x: CGFloat, _ y: CGFloat = 0, velocity: XCUIGestureVelocity = .slow) {
        let start = middle(of: key(name))
        // Longer than a Row or the trackpad needs to start, also on a slow machine.
        start.press(
            forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)), withVelocity: velocity,
            thenHoldForDuration: 0.1)
    }

    /// Taps the microphone and waits for the listening sheet to show a recording.
    func startListening() {
        app.buttons["mic-button"].tap()
        XCTAssertTrue(app.staticTexts["elapsed"].waitForExistence(timeout: 10), "nothing is recorded")
        XCTAssertTrue(app.buttons["cancel"].exists)
        XCTAssertTrue(app.buttons["done"].isEnabled)
        XCTAssertFalse(key("a").exists, "the keys are gone while the sheet is there")
    }

    /// Everything that is not a key is large enough for a finger, however the phone is held.
    func assertFingersFit(
        _ names: String..., file: StaticString = #filePath, line: UInt = #line
    ) {
        for name in names {
            let size = app.buttons[name].frame.size
            XCTAssertGreaterThanOrEqual(size.width, 44, name, file: file, line: line)
            XCTAssertGreaterThanOrEqual(size.height, 44, name, file: file, line: line)
        }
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

    /// An empty field may report its placeholder as its value.
    func waitUntilEmpty(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let isEmpty = NSPredicate(format: "value == nil OR value == '' OR value == placeholderValue")
        wait(for: isEmpty, on: element, file: file, line: line) {
            "text is \"\(element.value ?? "nothing")\", expected none"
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
