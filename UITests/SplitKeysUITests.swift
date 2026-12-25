import XCTest

/// The keys in two halves, with the phone on its side. The switch for it is in the app, so this needs Full Access.
@MainActor
final class SplitKeysUITests: KeyboardTestCase {
    override func setUp() async throws {
        try await super.setUp()
        setFullAccess(true)
    }

    /// Opens the test field and turns the phone. It is upright again after the test.
    private func openOnItsSide() -> XCUIElement {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let field = openSampleField()
        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilTurned()
        return field
    }

    /// On a slow machine the phone still turns when the first key is tapped, and the tap lands beside it.
    private func waitUntilTurned() {
        let hasTurned = NSPredicate { [self] _, _ in
            MainActor.assumeIsolated {
                // Upright, no key is further to the right than the phone is wide.
                app.frame.width > app.frame.height && key("p").frame.maxX > app.frame.height
            }
        }
        let turned = XCTNSPredicateExpectation(predicate: hasTurned, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [turned], timeout: 10), .completed, "\(app.frame), \(key("p").frame)")
    }

    private func waitForTwoHalves() {
        waitUntilHittable(key("space-right"), "the keys are not in two halves")
    }

    private var gap: CGFloat { key("y").frame.minX - key("t").frame.maxX }

    /// This far to the right of the key's right edge, or to the left of its left edge.
    private func tap(beside name: String, by distance: CGFloat) {
        let edge = CGVector(dx: distance > 0 ? 1 : 0, dy: 0.5)
        key(name).coordinate(withNormalizedOffset: edge).withOffset(CGVector(dx: distance, dy: 0)).tap()
    }

    /// Catches a G or V that types nothing or twice on one side, a gap that belongs to no key, rows that are not
    /// further in than the one above, and keys that stay in halves after turning back.
    func testTypesOnBothSidesOfTheGap() {
        let field = openOnItsSide()
        waitForTwoHalves()
        screenshot("split-letters")
        type("g", "g-right", "v", "v-right")
        waitForValue("Ggvv", of: field)

        XCTAssertGreaterThan(gap, 88, "two fingers fit into it")
        XCTAssertGreaterThan(key("a").frame.minX, key("q").frame.minX + 10)
        XCTAssertGreaterThan(key("z").frame.minX, key("a").frame.minX + 10)
        XCTAssertLessThan(key("l").frame.maxX, key("p").frame.maxX - 10)
        // Close to the middle, each half has the key that is next to it. Beside A there is only A.
        tap(beside: "t", by: gap / 2 - 12)
        tap(beside: "y", by: 12 - gap / 2)
        tap(beside: "a", by: -12)
        waitForValue("Ggvvtya", of: field)

        type("numbers", "5", "6")
        waitForValue("Ggvvtya56", of: field)
        screenshot("split-numbers")
        type("symbols")
        XCTAssertTrue(key("[").waitForExistence(timeout: 5))
        screenshot("split-symbols")
        type("letters")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(key("space-right").waitForNonExistence(timeout: 10), "upright there is one space bar")
        XCTAssertFalse(key("g-right").exists)
        type("g")
        waitForValue("Ggvvtya56g", of: field)
    }

    /// Catches a second space bar that only looks like one: it types, moves the cursor and makes a full stop.
    func testEachSpaceBarIsAWholeOne() {
        let field = openOnItsSide()
        waitForTwoHalves()
        type("a", "space", "b", "space-right", "c")
        waitForValue("A b c", of: field)

        hold("space", slide: -22, velocity: Self.exact)
        type("x")
        waitForValue("A bx c", of: field)
        hold("space-right", slide: -22, velocity: Self.exact)
        type("y")
        waitForValue("A ybx c", of: field)
        // Back to the end, past which it cannot go.
        hold("space-right", slide: 80)
        key("space-right").doubleTap()
        waitForValue("A ybx c. ", of: field)
    }

    /// Catches a bar that opens at the other half or not at all, and a second G that types nothing after a hold.
    func testAHeldKeyBesideTheGap() {
        let field = openOnItsSide()
        waitForTwoHalves()
        hold("y", slide: 0)
        waitForValue("Y", of: field)
        hold("y", slide: -42)
        waitForValue("Yÿ", of: field)
        hold("g-right", slide: 0)
        waitForValue("Yÿg", of: field)
    }

    /// Catches a switch that the keyboard does not follow, in either direction.
    func testTheSwitchKeepsTheKeysTogether() {
        setSwitch("split-keys", isOn: false)
        screenshot("split-switch")
        let field = openOnItsSide()
        type("g", "space", "h")
        waitForValue("G h", of: field)
        XCTAssertFalse(key("space-right").exists, "the keys are still in two halves")
        XCTAssertLessThan(gap, 20)
        screenshot("landscape-together")

        XCUIDevice.shared.orientation = .portrait
        setSwitch("split-keys", isOn: true)
        _ = openOnItsSide()
        waitForTwoHalves()
    }
}
