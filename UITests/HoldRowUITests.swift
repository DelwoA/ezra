import XCTest

/// Holding a key opens the Row above it. This works without Full Access, like all typing.
@MainActor
final class HoldRowUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(false)
    }

    /// Longer than the Row needs to open, also on a slow machine.
    private static let hold: TimeInterval = 0.8

    /// Catches a held letter that is typed twice, when the Row opens and when the finger lifts, or not at all. Also
    /// an accent that comes with the plain letter, one that leaves shift on, and one that the finger had left.
    func testAHeldLetterTypesItselfOnceOrAnAccent() {
        let field = openSampleField()
        key("e").press(forDuration: Self.hold)
        waitForValue("E", of: field)
        hold("e", slide: -42)
        waitForValue("Eé", of: field)
        type("shift")
        hold("e", slide: -42)
        waitForValue("EéÉ", of: field)
        type("a")
        waitForValue("EéÉa", of: field)

        // Far below the bar there is no item. A letter without accents is typed as ever.
        hold("e", slide: 0, 120)
        key("t").press(forDuration: Self.hold)
        waitForValue("EéÉat", of: field)
        XCTAssertFalse(app.keys["row-e"].exists)
    }

    /// Catches a symbol that takes the user to the numbers, and a short tap that no longer does.
    func testASlideFrom123TypesASymbolAndStaysOnLetters() {
        let field = openSampleField()
        type("a")
        // The third of seven items. The bar starts 5 points from the edge.
        hold("numbers", slide: 5 + 2.5 * 42 - key("numbers").frame.midX)
        waitForValue("A?", of: field)
        XCTAssertTrue(key("a").exists, "the letters stay")
        type("numbers", "1")
        waitForValue("A?1", of: field)

        // The numbers have Rows too: °, with 0 above the finger.
        hold("0", slide: -42)
        waitForValue("A?1°", of: field)
        XCTAssertTrue(key("0").exists, "the numbers stay")
    }

    /// Catches a hold that is the only way to a symbol, and an open Row that cannot be closed or that stays in front
    /// of the keys after the phone has turned. Every touch would then land in it.
    func testARowThatStaysOpenIsForTaps() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        let q = middle(of: key("q"))
        let item = app.keys["row-!"]

        key("numbers").press(forDuration: Self.hold)
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the Row stays open")
        screenshot("row-open")
        item.tap()
        waitForValue("!", of: field)
        XCTAssertFalse(item.exists)
        XCTAssertTrue(key("a").exists, "the letters stay")

        key("numbers").press(forDuration: Self.hold)
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        q.tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "a tap beside it closes it")
        type("a")
        waitForValue("!a", of: field)

        key("numbers").press(forDuration: Self.hold)
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(item.waitForNonExistence(timeout: 5), "the keys have moved")
        type("b")
        waitForValue("!ab", of: field)
    }
}
