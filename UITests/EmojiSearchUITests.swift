import UIKit
import XCTest

/// The search for emoji with Full Access. Its field is then a text field of iOS, with a cursor that the user can move.
@MainActor
final class EmojiSearchUITests: EmojiTestCase {
    override func setUp() async throws {
        try await super.setUp()
        #if targetEnvironment(simulator)
            // An iPhone has the keyboard already, and needs Full Access for these.
            setFullAccess(true)
        #endif
    }

    func testTheSearchTypesWhatItFinds() { checkThatTheSearchTypesWhatItFinds() }
    func testTheWaysOutOfTheSearch() { checkTheWaysOutOfTheSearch() }
    func testTheSearchFollowsAPhoneThatTurns() { checkThatTheSearchFollowsAPhoneThatTurns() }

    /// Where the text begins in the field.
    private static let textStart: CGFloat = 45.7

    /// The place in the field that is right behind this text, if the field begins with it. In the standard text size.
    private func place(after text: String, _ offset: CGFloat = 0) -> XCUICoordinate {
        let width = (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 17)]).width
        return point(app.frame.minX + Self.textStart + width + offset, search.frame.midY)
    }

    /// On the magnifier. The cursor goes to the start of the text.
    private var magnifier: XCUICoordinate { place(after: "", -20) }

    /// A letter for each key, and a space for the space bar.
    private func write(_ text: String) {
        for letter in text { type(letter == " " ? "space" : String(letter)) }
    }

    private func waitForValue(
        in values: [String], of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let isOne = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value IN %@", values), object: element)
        XCTAssertEqual(
            XCTWaiter().wait(for: [isOne], timeout: 10), .completed,
            "text is \"\(element.value ?? "nothing")\", expected one of \(values)", file: file, line: line)
    }

    /// Catches letters that go to the end although the cursor is elsewhere, a tap that closes the search, an emoji that
    /// goes into the search, and a cursor of the app that has moved when the keys write there again.
    func testATapPutsTheCursorWhereTheKeysWrite() {
        let field = openSampleField()
        type("a", "b")
        hold("space", slide: -11, velocity: Self.exact)
        openEmoji()
        openSearch()
        write("heart")
        waitForValue("heart", of: search)
        magnifier.tap()
        write("red ")
        waitForValue("red heart", of: search)
        screenshot("emoji-search-cursor")

        // iOS puts the cursor at the end of a word that is nearest.
        place(after: "red", 2).tap()
        type("x")
        waitForValue(in: ["redx heart", "red xheart"], of: search)
        type("delete")
        waitForValue("red heart", of: search)

        waitUntilHittable(result("❤️"), "the heart is not found")
        result("❤️").tap()
        waitForValue("A❤️b", of: field)
        waitForValue("red heart", of: search)
        type("return")
        waitUntilHittable(app.buttons["mic-button"], "the bar above the keys is back")
        type("c")
        waitForValue("A❤️cb", of: field)
    }

    /// Catches a double tap that selects nothing, a letter that is typed beside the selection, and a delete that takes
    /// only one letter of it.
    func testTheKeysReplaceWhatIsSelected() {
        let field = openSampleField()
        openEmoji()
        openSearch()
        write("warm weather now")
        waitForValue("warm weather now", of: search)
        place(after: "warm wea").doubleTap()
        screenshot("emoji-search-selection")
        write("summer")
        waitForValue("warm summer now", of: search)
        // In the middle of the field, where the text still is.
        search.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        screenshot("emoji-search-all-selected")
        type("delete")
        waitUntilEmpty(search)
        waitUntilEmpty(field)
    }

    /// Catches a cursor that no finger can drag, and one that is not where the finger let go.
    func testAFingerDragsTheCursor() {
        openSampleField()
        openEmoji()
        openSearch()
        write("mmmmmm")
        waitForValue("mmmmmm", of: search)
        place(after: "mmmmmm").press(
            forDuration: 0.6, thenDragTo: place(after: "mm"), withVelocity: .slow, thenHoldForDuration: 0.5)
        screenshot("emoji-search-dragged")
        type("z")
        // iOS decides which side of a letter is nearer.
        waitForValue(in: ["mzmmmmm", "mmzmmmm", "mmmzmmm"], of: search)
    }

    /// Catches a held space bar that types a space, one that moves the cursor of the app, a cursor that goes past the ends,
    /// and a held delete that takes what is to the right of the cursor.
    func testTheSpaceBarMovesTheCursorOfTheSearch() {
        let field = openSampleField()
        type("a", "b")
        openEmoji()
        openSearch()
        write("abc")
        hold("space", slide: -22, velocity: Self.exact)
        type("x")
        waitForValue("axbc", of: search)
        hold("space", slide: -80)
        type("y")
        waitForValue("yaxbc", of: search)
        hold("space", slide: 80)
        type("z")
        waitForValue("yaxbcz", of: search)

        hold("space", slide: -11, velocity: Self.exact)
        key("delete").press(forDuration: 2)
        waitForValue("z", of: search)
        type("return")
        waitUntilHittable(app.buttons["mic-button"], "the bar above the keys is back")
        type("c")
        waitForValue("Abc", of: field)
    }

    /// In long texts the start is out of sight. Catches a cursor that leaves the part that can be seen.
    func testALongTextFollowsTheCursor() {
        openSampleField()
        openEmoji()
        openSearch()
        let text = "sun moon star rain snow wind fire sea"
        write(text)
        waitForValue(text, of: search)
        screenshot("emoji-search-long-end")
        hold("space", slide: -160, velocity: .fast)
        hold("space", slide: -160, velocity: .fast)
        screenshot("emoji-search-long-start")
        type("x")
        waitForValue("x" + text, of: search)
    }

    /// In the edit menu of iOS.
    private func menu(_ name: String) -> XCUIElement { app.menuItems[name].firstMatch }

    /// Holds a finger on the field until the menu comes.
    private func paste(at place: XCUICoordinate, file: StaticString = #filePath, line: UInt = #line) {
        place.press(forDuration: 1)
        XCTAssertTrue(menu("Paste").waitForExistence(timeout: 5), "no Paste", file: file, line: line)
        screenshot("emoji-search-paste")
        menu("Paste").tap()
    }

    /// Catches a menu that does not come up in a keyboard, one with commands that need a page of their own, a paste that
    /// goes into the app, and one that is longer than a search may be or has more than one line.
    func testCutAndPasteWork() {
        let field = openSampleField()
        openEmoji()
        openSearch()
        write("red heart")
        place(after: "red hea").doubleTap()
        XCTAssertTrue(menu("Cut").waitForExistence(timeout: 5), "no menu")
        XCTAssertTrue(menu("Copy").exists)
        for name in ["Translate", "Look Up", "AutoFill", "Writing Tools"] {
            XCTAssertFalse(menu(name).exists, name)
        }
        screenshot("emoji-search-menu")
        menu("Cut").tap()
        waitForValue("red ", of: search)
        // Holding a finger on the magnifier brings no menu on an iPhone. The field has to be held behind its text.
        paste(at: place(after: "red ", 60))
        waitForValue("red heart", of: search)

        #if targetEnvironment(simulator)
            // On an iPhone, iOS refuses what the test runner copies.
            UIPasteboard.general.string = "sun\nmoon\n" + String(repeating: "star ", count: 20)
            cross.tap()
            waitUntilEmpty(search)
            paste(at: place(after: "", 60))
            waitForValue("sun moon star star star star star star star star star star s", of: search)
        #endif
        waitUntilEmpty(field)
    }

    /// Catches a globe that does nothing while the search has the focus, and keys that write nowhere, or still into the
    /// search, once the keyboard is back.
    func testTheGlobeWorksDuringASearch() {
        let field = openSampleField()
        type("a")
        openEmoji()
        openSearch()
        type("p")
        waitForValue("p", of: search)
        let own = app.buttons["globe-key"]
        // iPhones without a home button have Apple's globe below the keyboard.
        (own.exists ? own : app.buttons["Next keyboard"]).tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5), "the globe does nothing")
        showKeyboard(in: app)
        type("b")
        waitForValue("Ab", of: field)
    }

    /// The same for somebody who leaves the app and comes back.
    func testTheKeysWriteIntoTheAppAfterLeavingIt() {
        let field = openSampleField()
        type("a")
        openEmoji()
        openSearch()
        type("p")
        waitForValue("p", of: search)
        XCUIDevice.shared.press(.home)
        app.activate()
        waitUntilHittable(field, "the app is not back")
        if !key("a").waitForExistence(timeout: 5) { field.tap() }
        // It looks for the bar above the keys, which a search does not have.
        showKeyboard(in: app)
        type("b")
        waitForValue("Ab", of: field)
    }
}
