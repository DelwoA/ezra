import XCTest

/// The emoji in place of the keys. They work without Full Access, like all typing.
///
/// The tests also run on an iPhone that somebody uses. So they do not count on an empty first row or on yellow hands,
/// change nothing in Settings, and put back the skin tone they change. What they type does stay in the first row.
@MainActor
final class EmojiUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        #if targetEnvironment(simulator)
            // Also adds the keyboard, which an iPhone has already.
            setFullAccess(false)
        #endif
    }

    /// Longer than the bar with the skin tones needs to open, also on a slow machine.
    private static let hold: TimeInterval = 0.8
    /// One skin tone in that bar.
    private static let toneWidth: CGFloat = 42

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// In its group.
    private func emoji(_ text: String) -> XCUIElement { element("emoji-\(text)") }

    /// In the row at the top.
    private func recent(_ text: String) -> XCUIElement { element("recent-\(text)") }

    private func group(_ name: String) -> XCUIElement { element("emoji-group-\(name)") }

    private func openEmoji(file: StaticString = #filePath, line: UInt = #line) {
        key("emoji").tap()
        XCTAssertTrue(group("smileys").waitForExistence(timeout: 5), "no emoji", file: file, line: line)
        // The keys leave with an animation.
        XCTAssertTrue(
            key("a").waitForNonExistence(timeout: 5), "only one view exists", file: file, line: line)
    }

    private func closeEmoji(file: StaticString = #filePath, line: UInt = #line) {
        type("letters")
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), "ABC leads back", file: file, line: line)
        XCTAssertTrue(
            group("smileys").waitForNonExistence(timeout: 5), "the emoji stay", file: file, line: line)
    }

    /// Catches a panel that closes with the first emoji, that types one twice, that has no way back, or whose delete
    /// leaves half an emoji. Also a first row that does not show what was used.
    func testATapTypesAndTheEmojiStay() {
        let field = openSampleField()
        type("a")
        openEmoji()
        screenshot("emoji")
        emoji("😀").tap()
        emoji("😃").tap()
        waitForValue("A😀😃", of: field)
        type("delete")
        waitForValue("A😀", of: field)
        XCTAssertTrue(emoji("😀").exists, "the emoji stay")

        closeEmoji()
        XCTAssertTrue(app.buttons["mic-button"].isHittable, "the bar above the keys is back too")
        type("b")
        waitForValue("A😀b", of: field)

        openEmoji()
        XCTAssertTrue(recent("😃").exists)
        XCTAssertLessThan(recent("😃").frame.minX, recent("😀").frame.minX, "the last one is first")
        screenshot("emoji-recent")
        recent("😀").tap()
        waitForValue("A😀b😀", of: field)
        // Delete goes on while it is held, as on the keys.
        key("delete").press(forDuration: 2)
        emoji("😀").tap()
        waitForValue("😀", of: field)
    }

    /// The field at the top, and what the keys have written into it.
    private var search: XCUIElement { element("emoji-search") }
    private var cross: XCUIElement { app.buttons["emoji-search-cross"].firstMatch }

    /// In the row below the field.
    private func result(_ text: String) -> XCUIElement { element("result-\(text)") }

    private func openSearch(file: StaticString = #filePath, line: UInt = #line) {
        search.tap()
        waitUntilHittable(key("a"), "no letters for the search", file: file, line: line)
        XCTAssertTrue(
            group("smileys").waitForNonExistence(timeout: 5), "only one view exists", file: file, line: line)
    }

    /// Catches letters that go into the app instead of the search, a result that goes nowhere, a search that closes
    /// after the first one, keys that jump when the keyboard grows, and one that stays higher.
    func testTheSearchTypesWhatItFinds() {
        let field = openSampleField()
        type("a")
        let keys = key("a").frame
        let bar = app.buttons["mic-button"].frame
        openEmoji()
        screenshot("emoji-with-search")
        openSearch()
        XCTAssertEqual(key("a").frame.minY, keys.minY, accuracy: 1, "the keys stay where they are")
        XCTAssertEqual(key("a").frame.height, keys.height, accuracy: 1)
        XCTAssertFalse(app.buttons["mic-button"].exists, "no dictation in a search")
        screenshot("emoji-search-empty")

        type("p", "i", "z")
        waitForValue("piz", of: search)
        waitUntilHittable(result("🍕"), "pizza is not found")
        screenshot("emoji-search-pizza")
        result("🍕").tap()
        waitForValue("A🍕", of: field)
        result("🍕").tap()
        waitForValue("A🍕🍕", of: field)
        waitForValue("piz", of: search)

        // The other keys write here too.
        type("delete", "space", "numbers")
        key("1").tap()
        type("space")
        waitForValue("pi 1 ", of: search)
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), "the letters come back after a space")
        key("delete").press(forDuration: 2)
        waitUntilEmpty(search)
        XCTAssertTrue(
            recent("🍕").waitForExistence(timeout: 5), "without a word, the last ones used are there")

        // Return leads back to the text.
        type("return")
        waitUntilHittable(app.buttons["mic-button"], "the bar above the keys is back")
        XCTAssertEqual(key("a").frame.minY, keys.minY, accuracy: 1)
        XCTAssertEqual(app.buttons["mic-button"].frame.minY, bar.minY, accuracy: 1, "as high as before")
        type("b")
        waitForValue("A🍕🍕b", of: field)
    }

    /// Catches an empty strip where nothing is found, a cross that does only one of its two jobs, and an emoji key that
    /// does not lead back.
    func testTheWaysOutOfTheSearch() {
        let field = openSampleField()
        openEmoji()
        group("food").tap()
        openSearch()
        type("x", "q", "z")
        XCTAssertTrue(app.staticTexts["emoji-nothing-found"].waitForExistence(timeout: 5))
        screenshot("emoji-search-nothing")
        assertFingersFit("emoji-search-cross")
        cross.tap()
        waitUntilEmpty(search)
        XCTAssertFalse(app.staticTexts["emoji-nothing-found"].exists)
        XCTAssertTrue(key("a").exists, "the first tap only empties it")
        cross.tap()
        XCTAssertTrue(emoji("🍇").waitForExistence(timeout: 5), "back to the group of before")
        XCTAssertTrue(key("a").waitForNonExistence(timeout: 5))
        XCTAssertFalse(cross.exists)

        openSearch()
        type("p")
        type("emoji")
        XCTAssertTrue(group("food").waitForExistence(timeout: 5))
        XCTAssertTrue(key("a").waitForNonExistence(timeout: 5))
        openSearch()
        waitUntilEmpty(search)
        type("emoji")
        XCTAssertTrue(group("food").waitForExistence(timeout: 5))
        closeEmoji()
        type("a")
        waitForValue("A", of: field)
    }

    /// Catches a result without its skin tones, and a held space bar that moves the cursor of the app.
    func testHoldingInTheSearch() {
        let field = openSampleField()
        type("a")
        openEmoji()
        openSearch()
        type("v", "u", "l", "c")
        let hand = result("🖖")
        waitUntilHittable(hand, "the hand is not found")
        // At the left edge, what a tap types is the first item of the bar, and the others are behind it.
        func pick(_ tone: String) {
            let others = ["🖖", "🖖🏻", "🖖🏼", "🖖🏽", "🖖🏾", "🖖🏿"].filter { $0 != hand.label }
            slide(hand, by: CGFloat((others.firstIndex(of: tone) ?? 0) + 1))
        }
        let before = hand.label
        let other = before == "🖖🏽" ? "🖖🏾" : "🖖🏽"
        pick(other)
        waitForValue("A" + other, of: field)
        XCTAssertEqual(hand.label, other, "a tap types the same tone from now on")
        // The one that somebody had chosen.
        pick(before)
        let typed = "A" + other + before
        waitForValue(typed, of: field)

        hold("space", slide: -60)
        waitForValue("vulc ", of: search)
        type("b")
        waitForValue("vulc b", of: search)
        waitForValue(typed, of: field)
    }

    /// Catches a field that covers the results or the keys with the phone on its side, and a search that a turn ends.
    func testTheSearchFollowsAPhoneThatTurns() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        openEmoji()
        openSearch()
        type("p", "i", "z")
        waitUntilHittable(result("🍕"), "pizza is not found")
        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(result("🍕"), "the search is still there")
        waitForValue("piz", of: search)
        XCTAssertFalse(search.frame.intersects(result("🍕").frame))
        XCTAssertLessThanOrEqual(result("🍕").frame.maxY, key("q").frame.minY)
        screenshot("emoji-search-landscape")
        type("z", "a")
        waitForValue("pizza", of: search)
        result("🍕").tap()
        waitForValue("🍕", of: field)
        XCUIDevice.shared.orientation = .portrait
        waitUntilHittable(result("🍕"), "and after turning back")
        type("return")
        waitUntilHittable(app.buttons["mic-button"], "the bar above the keys is back")
    }

    /// Catches a symbol that leads to another group, a finger that cannot slide along them, a symbol that does not
    /// follow the scrolling, and a finger that types while it scrolls.
    func testTheSymbolsLeadToTheirGroups() {
        let field = openSampleField()
        type("a")
        openEmoji()
        group("food").tap()
        XCTAssertTrue(emoji("🍇").waitForExistence(timeout: 5))
        XCTAssertTrue(emoji("🍇").isHittable)
        XCTAssertTrue(group("food").isSelected)
        XCTAssertFalse(group("smileys").isSelected)
        screenshot("emoji-food")

        group("food").press(forDuration: 0.1, thenDragTo: group("flags"))
        XCTAssertTrue(emoji("🏁").waitForExistence(timeout: 5))
        XCTAssertTrue(group("flags").isSelected)
        screenshot("emoji-flags")

        group("smileys").tap()
        XCTAssertTrue(emoji("😀").waitForExistence(timeout: 5))
        // The first emoji leaves the screen on the way, so the finger starts at a place and not at an emoji.
        let first = emoji("😀").frame
        let list = point(first.midX + 80, first.midY + 90)
        for _ in 0..<15 where !group("people").isSelected {
            list.press(forDuration: 0.05, thenDragTo: list.withOffset(CGVector(dx: 0, dy: -110)))
        }
        XCTAssertTrue(group("people").isSelected, "the symbol follows the scrolling")
        waitForValue("A", of: field)
    }

    /// Catches a held hand without its skin tones, a tone that is forgotten, and one that cannot be taken back.
    func testAHeldHandTakesASkinToneAndKeepsIt() {
        let field = openSampleField()
        type("a")
        openEmoji()
        group("people").tap()
        let hand = emoji("🖖")
        XCTAssertTrue(hand.waitForExistence(timeout: 5))
        let before = hand.label
        var typed = "A"

        // What a tap types is above the finger, with two others on its left. The first of those is yellow, unless the
        // hand is yellow already.
        if hand.label != "🖖" {
            slide(hand, by: -2)
            typed += "🖖"
            waitForValue(typed, of: field)
        }
        slide(hand, by: 1)
        typed += "🖖🏽"
        waitForValue(typed, of: field)
        hand.tap()
        typed += "🖖🏽"
        waitForValue(typed, of: field)
        screenshot("emoji-tone")

        // Also after the panel was closed, and in the row at the top.
        closeEmoji()
        openEmoji()
        XCTAssertEqual(recent("🖖").label, "🖖🏽")
        group("people").tap()
        XCTAssertTrue(hand.waitForExistence(timeout: 5))
        XCTAssertEqual(hand.label, "🖖🏽")
        slide(hand, by: -2)
        typed += "🖖"
        waitForValue(typed, of: field)
        XCTAssertEqual(hand.label, "🖖", "yellow is a choice too")

        // The tone that somebody had chosen. Around yellow, the others are in the order of Unicode.
        let places: [String: CGFloat] = ["🖖🏻": -2, "🖖🏼": -1, "🖖🏽": 1, "🖖🏾": 2, "🖖🏿": 3]
        if let place = places[before] {
            slide(hand, by: place)
            typed += before
            waitForValue(typed, of: field)
        }

        // An emoji without tones is typed when the finger lifts, however long that takes.
        group("food").tap()
        XCTAssertTrue(emoji("🍇").waitForExistence(timeout: 5))
        emoji("🍇").press(forDuration: Self.hold)
        waitForValue(typed + "🍇", of: field)
    }

    /// Holds an emoji, slides by this many places in the bar above it, and lets go.
    private func slide(_ emoji: XCUIElement, by places: CGFloat) {
        let start = emoji.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: Self.hold,
            thenDragTo: start.withOffset(CGVector(dx: places * Self.toneWidth, dy: 0)),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// Catches a panel that keeps the size it had before the phone turned, and one that jumps to another group then.
    func testTheEmojiFollowAPhoneThatTurns() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        openEmoji()
        group("food").tap()
        XCTAssertTrue(emoji("🍇").waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(emoji("🍇"), "the group is still there")
        XCTAssertTrue(group("food").isSelected)
        XCTAssertLessThanOrEqual(emoji("🍇").frame.maxY, key("letters").frame.minY)
        screenshot("emoji-landscape")
        emoji("🍇").tap()
        waitForValue("🍇", of: field)
        XCUIDevice.shared.orientation = .portrait
        waitUntilHittable(emoji("🍇"), "and still there after turning back")
        closeEmoji()
        type("b")
        waitForValue("🍇B", of: field)
    }

    /// Catches keys below the letters that are too small for a finger. The space bar has to stay the widest.
    func testTheKeysOfTheLastRowFitFingers() {
        openSampleField()
        for name in ["numbers", "emoji", "space", "return"] {
            // The frame that is drawn. What reacts is as wide as a finger needs.
            XCTAssertGreaterThan(key(name).frame.width, 37.5, name)
            XCTAssertLessThanOrEqual(key(name).frame.width, key("space").frame.width, name)
        }
        XCTAssertGreaterThan(key("emoji").frame.minX, key("numbers").frame.maxX)
        screenshot("keys-with-emoji")
    }
}
