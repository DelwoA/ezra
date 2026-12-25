import XCTest

/// Finds its way through the emoji and their search. What the search does is the same with and without Full Access,
/// although the field is another one, so the checks of both are here.
@MainActor
class EmojiTestCase: KeyboardTestCase {
    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// In its group.
    func emoji(_ text: String) -> XCUIElement { element("emoji-\(text)") }

    /// On the first page, and in the row of a search without a word.
    func frequent(_ text: String) -> XCUIElement { element("frequent-\(text)") }

    func group(_ name: String) -> XCUIElement { element("emoji-group-\(name)") }

    func openEmoji(file: StaticString = #filePath, line: UInt = #line) {
        key("emoji").tap()
        XCTAssertTrue(group("smileys").waitForExistence(timeout: 5), "no emoji", file: file, line: line)
        // The keys leave with an animation.
        XCTAssertTrue(
            key("a").waitForNonExistence(timeout: 5), "only one view exists", file: file, line: line)
    }

    func closeEmoji(file: StaticString = #filePath, line: UInt = #line) {
        type("letters")
        XCTAssertTrue(key("a").waitForExistence(timeout: 5), "ABC leads back", file: file, line: line)
        XCTAssertTrue(
            group("smileys").waitForNonExistence(timeout: 5), "the emoji stay", file: file, line: line)
    }

    /// The field at the top, and what the keys have written into it.
    var search: XCUIElement { element("emoji-search") }
    var cross: XCUIElement { app.buttons["emoji-search-cross"].firstMatch }

    /// In the row below the field.
    func result(_ text: String) -> XCUIElement { element("result-\(text)") }

    func openSearch(file: StaticString = #filePath, line: UInt = #line) {
        search.tap()
        waitUntilHittable(key("a"), "no letters for the search", file: file, line: line)
        XCTAssertTrue(
            group("smileys").waitForNonExistence(timeout: 5), "only one view exists", file: file, line: line)
    }

    // MARK: Checks

    /// Catches letters that go into the app instead of the search, a result that goes nowhere, a search that closes
    /// after the first one, keys that jump when the keyboard grows, and one that stays higher.
    func checkThatTheSearchTypesWhatItFinds() {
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
        let used = NSPredicate(format: "identifier BEGINSWITH 'frequent-'")
        XCTAssertTrue(
            app.descendants(matching: .any).matching(used).firstMatch.waitForExistence(timeout: 5),
            "without a word, the ones that are used most are there")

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
    func checkTheWaysOutOfTheSearch() {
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

    /// Catches a field that covers the results or the keys with the phone on its side, and a search that a turn ends.
    func checkThatTheSearchFollowsAPhoneThatTurns() {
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
}
