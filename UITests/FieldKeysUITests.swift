import XCTest

/// The keys that other fields get. The field of the app is of another kind for these.
@MainActor
final class FieldKeysUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(false)
    }

    /// Longer than the Row needs to open, also on a slow machine.
    private static let hold: TimeInterval = 0.8

    /// Catches an address field with the keys of a text, an ending that comes twice or with a capital, a held full stop
    /// that types instead of moving the cursor, and keys that are gone with the phone on its side.
    func testAnAddressHasItsOwnLastRow() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField("--field", "address")
        XCTAssertTrue(key(".com").waitForExistence(timeout: 5))
        XCTAssertFalse(key("space").exists)
        screenshot("field-address")
        type("a", ".com", "/")
        waitForValue("a.com/", of: field)

        // Two characters back, and no full stop.
        hold(".", slide: -22, velocity: Self.exact)
        type("b")
        waitForValue("a.cobm/", of: field)

        // The ordinary last row, and back.
        type("numbers")
        XCTAssertTrue(key("space").waitForExistence(timeout: 5))
        XCTAssertFalse(key(".com").exists)
        type("letters")

        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(key("space"), "the left half keeps its space bar")
        screenshot("field-address-on-its-side")
        type(".com")
        waitForValue("a.cob.comm/", of: field)
    }

    /// Catches a held ".com" that only types itself, and a Row whose items are cut or in the wrong place.
    func testAHeldDotComOffersOtherEndings() {
        let field = openSampleField("--field", "address")
        XCTAssertTrue(key(".com").waitForExistence(timeout: 5))
        key(".com").press(forDuration: Self.hold)
        waitForValue(".com", of: field)

        // One place to the left. Which ending that is depends on the width of the phone.
        hold(".com", slide: -60)
        let isAnother = NSPredicate(format: "value IN %@", [".com.edu", ".com.org"])
        expectation(for: isAnother, evaluatedWith: field)
        waitForExpectations(timeout: 5)
    }

    /// Catches a mail field without "@", and a held full stop that does not offer the endings there.
    func testAMailFieldHasTheAtSign() {
        let field = openSampleField("--field", "mail")
        XCTAssertTrue(key("@").waitForExistence(timeout: 5))
        screenshot("field-mail")
        type("a", "@", "b")
        key(".").press(forDuration: Self.hold)
        type("c")
        waitForValue("a@b.comc", of: field)
    }

    /// Catches a full stop that is missing beside Return, on the letters or on 123, where there is another one.
    func testAWebSearchHasAFullStop() {
        let field = openSampleField("--field", "web-search")
        XCTAssertTrue(key(".").waitForExistence(timeout: 5))
        screenshot("field-web-search")
        type("a", ".", "numbers", "1", ".", ".-right")
        waitForValue("A.1..", of: field)
    }

    /// Catches a field for numbers that opens on the letters, one where a space leads to them, and letters that go away
    /// again although the user asked for them.
    func testAFieldForNumbersOpensOnNumbers() {
        let field = openSampleField("--field", "numbers")
        XCTAssertTrue(key("1").waitForExistence(timeout: 5))
        XCTAssertFalse(key("emoji").exists)
        screenshot("field-numbers")
        type("1", "space", "2", "letters", "space", "b")
        type("numbers", "3")
        waitForValue("1 2 b3", of: field)
    }

    /// Catches a number field with letters, a digit that is typed twice, and a pad that is not there again after the phone
    /// was on its side.
    func testAFieldForDigitsHasAPad() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        // Apple's own pad has no key that leads to another keyboard. So Ezra has to be the one that was used last.
        openSampleField()
        let field = openSampleField("--field", "decimal")
        XCTAssertTrue(key("5").waitForExistence(timeout: 5))
        XCTAssertFalse(key("space").exists)
        XCTAssertGreaterThan(key("5").frame.width, 90)
        screenshot("field-decimal")
        let sign = Locale.current.decimalSeparator ?? "."
        type("1", sign, "0", "5", "delete")
        waitForValue("1\(sign)0", of: field)

        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(key("letters"), "on its side it is 123")
        type("7")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(key("letters").waitForNonExistence(timeout: 10), "upright it is a pad again")
        type("8")
        waitForValue("1\(sign)078", of: field)
    }

    /// Catches straight quotes in a text, a quote that opens where it has to close, a dash of the wrong length or beside
    /// the first hyphen, a delete that takes more than the dash, and a held quote that is no longer straight.
    func testQuotesAreCurlyAndTwoHyphensAreADash() {
        let field = openSampleField()
        type("numbers", "\"", "1", "\"", "-", "-")
        waitForValue("“1”\u{2014}", of: field)
        screenshot("curly-quotes")
        type("delete", "2", "-", "-")
        waitForValue("“1”2\u{2013}", of: field)
        key("\"").press(forDuration: Self.hold)
        waitForValue("“1”2\u{2013}\"", of: field)
    }

    /// Catches a user name or a code that the app refuses because of a curly quote or a dash.
    func testAFieldForPlainCharactersKeepsThem() {
        let field = openSampleField("--field", "ascii")
        type("numbers", "\"", "1", "-", "-")
        waitForValue("\"1--", of: field)
    }
}

/// The switch for curly quotes is in the app, so this needs Full Access.
@MainActor
final class SmartPunctuationUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(true)
    }

    /// Catches a switch that the keyboard does not follow, in either direction.
    func testTheSwitchKeepsQuotesStraight() {
        setSwitch("smart-punctuation", isOn: false)
        screenshot("smart-punctuation-switch")
        var field = openSampleField()
        type("numbers", "\"", "-", "-")
        waitForValue("\"--", of: field)

        setSwitch("smart-punctuation", isOn: true)
        field = openSampleField()
        type("numbers", "\"", "-", "-")
        waitForValue("“\u{2014}", of: field)
    }
}
