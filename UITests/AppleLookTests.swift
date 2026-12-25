import XCTest

/// Takes pictures of iOS's own keyboard and of this one in the same states. It checks nothing, and is never merged.
@MainActor
final class AppleLookTests: KeyboardTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    private func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: .now + seconds) }

    private func note(_ name: String, _ text: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Pictures while a finger is down, because the call for the finger comes back only once it is up.
    private func pictures(_ name: String, at times: [TimeInterval], during touch: () -> Void) {
        // The timers run on the main thread, while the call for the finger waits.
        nonisolated(unsafe) let test = self
        let timers = times.map { time in
            Timer(timeInterval: time, repeats: false) { _ in
                MainActor.assumeIsolated { test.screenshot("\(name)-\(Int(time * 1000))ms") }
            }
        }
        for timer in timers { RunLoop.main.add(timer, forMode: .common) }
        touch()
        pause(0.4)
    }

    private func frames(_ name: String, in host: XCUIApplication) {
        note(name, host.keyboards.firstMatch.debugDescription)
    }

    private func appleElement(_ names: [String], in host: XCUIApplication) -> XCUIElement? {
        let board = host.keyboards.firstMatch
        for name in names {
            for query in [board.keys, board.buttons, board.otherElements, board.searchFields] {
                let found = query[name].firstMatch
                if found.exists { return found }
            }
        }
        note("missing-\(names[0])", board.debugDescription)
        return nil
    }

    private func place(_ element: XCUIElement) -> XCUICoordinate {
        // From the app in front. The app under test does not run here, and iOS answers nothing about it then.
        settings.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: element.frame.midX, dy: element.frame.midY))
    }

    private func tapApple(_ names: String..., in host: XCUIApplication) {
        guard let element = appleElement(names, in: host) else { return }
        place(element).tap()
        pause(0.6)
    }

    private func openSearch() -> XCUIApplication {
        XCUIDevice.shared.press(.home)
        settings.terminate()
        settings.launch()
        let search = settings.searchFields.firstMatch
        for _ in 0..<3 where !search.waitForExistence(timeout: 5) { settings.swipeDown() }
        search.tap()
        _ = settings.keyboards.firstMatch.waitForExistence(timeout: 20)
        pause(2)
        let tip = settings.buttons["Continue"]
        if tip.exists { place(tip).tap() }
        pause(1.5)
        return settings
    }

    /// The names that iOS gives its keys differ between versions, so a missing one is noted and passed over.
    private func appleTour(_ look: String) {
        let host = openSearch()
        screenshot("\(look)-shift")
        frames("\(look)-frames-letters", in: host)
        tapApple("h", "H", in: host)
        tapApple("e", in: host)
        screenshot("\(look)-letters")
        for letter in ["q", "g", "p", "e", "m"] {
            guard let key = appleElement([letter], in: host) else { continue }
            let middle = place(key)
            pictures("\(look)-hold-\(letter)", at: [0.08, 0.2, 0.8, 1.2]) { middle.press(forDuration: 1.5) }
        }
        if let space = appleElement(["space"], in: host) {
            pictures("\(look)-hold-space", at: [0.8, 1.2]) { place(space).press(forDuration: 1.5) }
        }
        if let shift = appleElement(["shift", "Shift"], in: host) {
            place(shift).doubleTap()
            pause(0.6)
            screenshot("\(look)-caps")
            place(shift).tap()
        }
        tapApple("more", "numbers", "123", in: host)
        screenshot("\(look)-numbers")
        frames("\(look)-frames-numbers", in: host)
        tapApple("shift", "more, symbols", "symbols", "#+=", in: host)
        screenshot("\(look)-symbols")
        frames("\(look)-frames-symbols", in: host)
        tapApple("more", "letters", "ABC", in: host)
        tapApple("Emoji", "Next keyboard", "Next Keyboard", in: host)
        pause(2)
        screenshot("\(look)-emoji")
        frames("\(look)-frames-emoji", in: host)
        host.keyboards.firstMatch.swipeLeft()
        pause(1.5)
        screenshot("\(look)-emoji-scrolled")
        if let search = appleElement(["Search Emoji", "Search emoji", "Search"], in: host) {
            place(search).tap()
            pause(2)
            screenshot("\(look)-emoji-search")
            frames("\(look)-frames-emoji-search", in: host)
            for letter in ["h", "e", "a", "r", "t"] { tapApple(letter, letter.uppercased(), in: host) }
            pause(1)
            screenshot("\(look)-emoji-search-heart")
            frames("\(look)-frames-emoji-search-heart", in: host)
            for letter in ["z", "z", "z"] { tapApple(letter, in: host) }
            pause(1)
            screenshot("\(look)-emoji-search-none")
        }
        host.terminate()
    }

    func testAppleLight() {
        appleTour("apple-light")
    }

    func testAppleDark() {
        appleTour("apple-dark")
    }

    /// In Safari, because Settings does not turn.
    func testAppleOnItsSideDark() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        openAddress(of: safari)
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(3)
        screenshot("apple-side-letters")
        frames("apple-side-frames", in: safari)
        XCUIDevice.shared.orientation = .portrait
        pause(2)
        safari.terminate()
    }

    private func openAddress(of safari: XCUIApplication) {
        safari.launch()
        pause(3)
        for name in ["TabBarItemTitle", "Address"] {
            let bar = safari.descendants(matching: .any)[name].firstMatch
            if bar.exists {
                bar.tap()
                break
            }
        }
        pause(3)
        let tip = safari.buttons["Continue"].firstMatch
        if tip.exists { tip.tap() }
        pause(1)
    }

    /// The fields that change the keys: a web address and an email address.
    func testAppleOtherFields() {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        pause(3)
        for name in ["TabBarItemTitle", "Address"] {
            let bar = safari.descendants(matching: .any)[name].firstMatch
            if bar.exists {
                bar.tap()
                break
            }
        }
        pause(3)
        screenshot("apple-address")
        frames("apple-address-frames", in: safari)
        safari.terminate()
    }

    /// Ours, in the same field and in the same order. Runs last, because it adds the keyboard.
    private func ourTour(_ look: String) {
        _ = openSearchInAnotherApp()
        pause(1)
        screenshot("\(look)-shift")
        frames("\(look)-frames-letters", in: settings)
        for name in ["h", "e"] { key(name, in: settings).tap() }
        pause(0.6)
        screenshot("\(look)-letters")
        for letter in ["q", "g", "p", "e", "m"] {
            let key = place(key(letter, in: settings))
            pictures("\(look)-hold-\(letter)", at: [0.08, 0.2, 0.8, 1.2]) { key.press(forDuration: 1.5) }
        }
        let shift = place(key("shift", in: settings))
        shift.doubleTap()
        pause(0.6)
        screenshot("\(look)-caps")
        shift.tap()
        key("numbers", in: settings).tap()
        pause(0.6)
        screenshot("\(look)-numbers")
        key("symbols", in: settings).tap()
        pause(0.6)
        screenshot("\(look)-symbols")
        key("letters", in: settings).tap()
        pause(0.6)
        key("emoji", in: settings).tap()
        pause(1.5)
        screenshot("\(look)-emoji")
        key("letters", in: settings).tap()
        settings.terminate()
    }

    func testOursLight() {
        setFullAccess(false)
        ourTour("ours-light")
    }

    func testOursDark() {
        setFullAccess(false)
        ourTour("ours-dark")
    }
}
