import XCTest

/// What was copied, as cards in place of the keys.
///
/// The tests also run on an iPhone that somebody uses. There they leave the history switched as it is, erase nothing,
/// and take no picture of the cards. What they copy are made-up words.
@MainActor
final class ClipboardUITests: KeyboardTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        try await super.setUp()
        #if targetEnvironment(simulator)
            setFullAccess(true)
        #endif
    }

    // MARK: The page in the app

    /// Opens it on the way that a user takes, and returns the switch.
    private func openPage() -> XCUIElement {
        app.launchArguments = ["--demo"]
        app.launch()
        app.tabBars.buttons["Customize"].tap()
        let row = app.buttons["clipboard-settings"].firstMatch
        scroll(to: row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Clipboard"].waitForExistence(timeout: 5))
        let toggle = app.switches["clipboard-history"].firstMatch
        scroll(to: toggle)
        return toggle
    }

    private func setHistory(isOn: Bool) throws {
        let toggle = openPage()
        let value = isOn ? "1" : "0"
        guard toggle.value as? String != value else { return }
        #if targetEnvironment(simulator)
            flip(toggle, isOn: isOn)
        #else
            throw XCTSkip("the history of this iPhone is switched the other way")
        #endif
    }

    #if targetEnvironment(simulator)
        private func flip(_ toggle: XCUIElement, isOn: Bool) {
            flip(toggle)
            if !isOn { app.buttons["Turn off and erase"].firstMatch.tap() }
            waitForValue(isOn ? "1" : "0", of: toggle)
        }

        /// Also without what another test has pinned. Leaves the page open.
        private func startWithAnEmptyHistory() {
            let toggle = openPage()
            if toggle.value as? String == "1" { flip(toggle, isOn: false) }
            flip(toggle, isOn: true)
        }

        private func choose(layout: String) {
            let button = app.buttons["clipboard-layout-\(layout)"].firstMatch
            scroll(to: button)
            button.tap()
            XCTAssertTrue(button.isSelected)
        }
    #endif

    // MARK: The panel

    private func element(_ identifier: String, in host: XCUIApplication? = nil) -> XCUIElement {
        (host ?? app).descendants(matching: .any)[identifier].firstMatch
    }

    /// The newest is 0, or the pinned one that was pinned last.
    private func card(_ place: Int, in host: XCUIApplication? = nil) -> XCUIElement {
        element("clip-\(place)", in: host)
    }

    /// The line below the cards.
    private func note(in host: XCUIApplication? = nil) -> XCUIElement { element("clipboard-note", in: host) }

    private func openClipboard(
        in host: XCUIApplication? = nil, file: StaticString = #filePath, line: UInt = #line
    ) {
        (host ?? app).buttons["clipboard"].tap()
        XCTAssertTrue(
            element("clipboard-title", in: host).waitForExistence(timeout: 5), "no clipboard", file: file,
            line: line)
        // The keys leave with an animation.
        XCTAssertTrue(
            key("a", in: host).waitForNonExistence(timeout: 5), "the keys stay", file: file, line: line)
    }

    private func closeClipboard(file: StaticString = #filePath, line: UInt = #line) {
        type("letters")
        waitForKeys(file: file, line: line)
        XCTAssertTrue(
            element("clipboard-title").waitForNonExistence(timeout: 5), "it stays", file: file, line: line)
    }

    /// Copies the word in the field with the edit menu of iOS, as a person does. On an iPhone, iOS refuses what the test
    /// runner copies by itself.
    private func copyWord(in field: XCUIElement, of host: XCUIApplication? = nil) {
        let menu = (host ?? app).menuItems
        let copy = menu["Copy"].firstMatch
        field.press(forDuration: 1)
        let all = menu["Select All"].firstMatch
        if all.waitForExistence(timeout: 3) { all.tap() }
        // If the menu did not come, a double tap selects the word too.
        if !copy.waitForExistence(timeout: 3) { field.doubleTap() }
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "iOS offers no Copy")
        copy.tap()
    }

    /// Returns whether iOS had a question. It comes a moment after the cards.
    private func allowPasteIfAsked(in host: XCUIApplication) -> Bool {
        let answers = [springboard, host].map { $0.alerts.buttons["Allow Paste"].firstMatch }
        guard let answer = answers.first(where: { $0.waitForExistence(timeout: 4) }) else { return false }
        screenshotOfCards("clipboard-question")
        answer.tap()
        return true
    }

    /// The message does not say what is there instead, because on an iPhone that is private.
    private func waitForCard(
        _ text: String, at place: Int = 0, in host: XCUIApplication? = nil, file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let card = card(place, in: host)
        if says(text, card, seconds: 5) { return }
        // An iPhone does not ask about a copy from the app itself. The Simulator may.
        _ = allowPasteIfAsked(in: host ?? app)
        XCTAssertTrue(says(text, card), "card \(place) is another one", file: file, line: line)
    }

    private func says(_ text: String, _ element: XCUIElement, seconds: TimeInterval = 10) -> Bool {
        let isThere = NSPredicate(format: "exists == true AND label == %@", text)
        let done = XCTNSPredicateExpectation(predicate: isThere, object: element)
        return XCTWaiter().wait(for: [done], timeout: seconds) == .completed
    }

    private func waitForNote(
        _ text: String, in host: XCUIApplication? = nil, file: StaticString = #filePath, line: UInt = #line
    ) {
        let note = note(in: host)
        XCTAssertTrue(
            says(text, note), "\"\(note.exists ? note.label : "nothing")\" instead of \"\(text)\"",
            file: file, line: line)
    }

    /// Only where nobody's copies are on it.
    private func screenshotOfCards(_ name: String) {
        #if targetEnvironment(simulator)
            screenshot(name)
        #endif
    }

    /// The field is empty again, and the panel is open with this word on its first card.
    private func copyAndOpenClipboard(_ word: String..., in field: XCUIElement) {
        copy(word, in: field)
        openClipboard()
        waitForCard(word.joined())
    }

    /// Types the word and copies it. The field is empty again.
    private func copy(_ word: [String], in field: XCUIElement, of host: XCUIApplication? = nil) {
        takeBackCapital(in: host)
        for letter in word { key(letter, in: host).tap() }
        copyWord(in: field, of: host)
        key("delete", in: host).tap()
        waitUntilEmpty(field)
    }

    /// Holds a card until the Row is open, and lets go there.
    private func hold(_ card: XCUIElement, at x: CGFloat = 0.5) {
        card.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).press(forDuration: Self.hold)
        XCTAssertTrue(app.buttons["row-0"].waitForExistence(timeout: 5), "no Row")
    }

    /// Longer than the Row needs to open, also on a slow machine.
    private static let hold: TimeInterval = 0.8

    // MARK: Tests

    #if targetEnvironment(simulator)
        /// Catches a page that nobody can reach, a row that says the opposite of the switch, and a switch that erases
        /// everything without a question.
        func testTheSwitchIsInCustomizeAndAsksBeforeItErases() throws {
            try setHistory(isOn: false)
            let toggle = openPage()
            screenshot("page-clipboard")
            flip(toggle)
            waitForValue("1", of: toggle)
            screenshot("page-clipboard-on")
            let back = app.navigationBars.buttons.firstMatch
            back.tap()
            let row = app.buttons["clipboard-settings"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.label.hasSuffix("On"), row.label)
            screenshot("page-customize-clipboard")

            row.tap()
            scroll(to: toggle)
            flip(toggle)
            let erase = app.buttons["Turn off and erase"].firstMatch
            XCTAssertTrue(erase.waitForExistence(timeout: 5), "it asks first")
            screenshot("page-clipboard-question")
            erase.tap()
            waitForValue("0", of: toggle)
            back.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertTrue(row.label.hasSuffix("Off"), row.label)
        }

        /// Catches cards that go without a question, and an erased copy that is back when the panel opens again.
        func testDeleteAllAsksFirstAndNothingComesBack() throws {
            startWithAnEmptyHistory()
            let field = openSampleField()
            copyAndOpenClipboard("p", "l", "u", "m", in: field)
            assertFingersFit("clipboard-erase")
            app.buttons["clipboard-erase"].tap()
            let keep = app.buttons["clipboard-erase-keep"]
            XCTAssertTrue(keep.waitForExistence(timeout: 5))
            assertFingersFit("clipboard-erase-confirm", "clipboard-erase-keep")
            screenshot("clipboard-delete-all")
            keep.tap()
            XCTAssertTrue(app.buttons["clipboard-erase"].waitForExistence(timeout: 5))
            XCTAssertTrue(card(0).exists)

            app.buttons["clipboard-erase"].tap()
            app.buttons["clipboard-erase-confirm"].tap()
            XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 5))
            XCTAssertFalse(card(0).exists)
            XCTAssertFalse(app.buttons["clipboard-erase"].exists, "nothing is left to delete")
            screenshot("clipboard-empty")

            closeClipboard()
            openClipboard()
            XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 5))
            waitForNote("Kept for 24 hours, on this iPhone")
            XCTAssertFalse(card(0).exists, "an erased copy is not even offered")
        }

        /// Catches a hold that types the card, a pin on another card than the held one, a Delete all that takes pinned
        /// copies or does not say that it spares them, and a pin that nobody can take back.
        func testAPinnedCardIsInFrontAndSurvivesDeleteAll() {
            startWithAnEmptyHistory()
            let field = openSampleField()
            copyAndOpenClipboard("f", "i", "r", in: field)
            closeClipboard()
            copyAndOpenClipboard("e", "l", "m", in: field)
            waitForCard("fir", at: 1)

            hold(card(1))
            XCTAssertEqual(app.buttons["row-0"].label, "Pin")
            XCTAssertEqual(app.buttons["row-1"].label, "Delete")
            assertFingersFit("row-0", "row-1")
            screenshot("clipboard-hold")
            app.buttons["row-0"].tap()
            waitForCard("fir")
            waitForCard("elm", at: 1)
            waitUntilEmpty(field)
            XCTAssertTrue((card(0).value as? String ?? "").hasPrefix("Pinned"))
            screenshot("clipboard-pinned")

            app.buttons["clipboard-erase"].tap()
            XCTAssertTrue(says("Delete all but pinned?", element("clipboard-title")))
            screenshot("clipboard-delete-all-but-pinned")
            app.buttons["clipboard-erase-confirm"].tap()
            XCTAssertTrue(card(1).waitForNonExistence(timeout: 5))
            waitForCard("fir")
            XCTAssertFalse(app.buttons["clipboard-erase"].exists, "nothing is left to delete")

            hold(card(0))
            XCTAssertEqual(app.buttons["row-0"].label, "Unpin")
            app.buttons["row-0"].tap()
            XCTAssertTrue(
                app.buttons["clipboard-erase"].waitForExistence(timeout: 5), "it is one of the others")
            XCTAssertFalse((card(0).value as? String ?? "").hasPrefix("Pinned"))
            card(0).tap()
            waitForValue("fir", of: field)
        }

        /// Catches a slide that chooses nothing from the lower edge of a card, a short tap that does not type any more,
        /// and a deleted copy that is back when the panel opens again.
        func testASlideFromAHeldCardDeletesIt() {
            startWithAnEmptyHistory()
            let field = openSampleField()
            copyAndOpenClipboard("a", "s", "h", in: field)
            card(0).tap()
            waitForValue("ash", of: field)
            // Before the Row opens: it is modal, so the cards may not be found behind it.
            let frame = card(0).frame
            hold(card(0))
            let delete = app.buttons["row-1"].frame.midX
            point(frame.midX, frame.maxY + 20).tap()
            XCTAssertTrue(app.buttons["row-0"].waitForNonExistence(timeout: 5), "a tap beside it closes it")

            point(frame.midX, frame.maxY - 5).press(
                forDuration: Self.hold, thenDragTo: point(delete, frame.maxY - 5), withVelocity: .slow,
                thenHoldForDuration: 0.1)
            XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 5))
            XCTAssertFalse(card(0).exists)
            waitForValue("ash", of: field)
            closeClipboard()
            openClipboard()
            XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 5))
            XCTAssertFalse(card(0).exists)
        }

        /// Catches a choice in the app that the keyboard does not follow, and a Row that opens far away from the finger.
        func testTheListHasOneCopyInEachRow() {
            startWithAnEmptyHistory()
            choose(layout: "list")
            screenshot("page-clipboard-list")
            let field = openSampleField()
            copyAndOpenClipboard("f", "i", "r", in: field)
            closeClipboard()
            copyAndOpenClipboard("e", "l", "m", in: field)
            waitForCard("fir", at: 1)
            let (first, second) = (card(0).frame, card(1).frame)
            XCTAssertGreaterThan(first.width, app.frame.width * 0.9)
            XCTAssertEqual(first.minX, second.minX)
            XCTAssertGreaterThanOrEqual(second.minY, first.maxY)
            card(1).tap()
            waitForValue("fir", of: field)
            screenshot("clipboard-list")

            hold(card(1), at: 0.9)
            XCTAssertGreaterThan(app.buttons["row-1"].frame.maxX, second.minX + second.width * 0.9)
            screenshot("clipboard-list-hold")
            app.buttons["row-0"].tap()
            waitForCard("fir")
            screenshot("clipboard-list-pinned")

            _ = openPage()
            choose(layout: "cards")
        }

        /// The last copy is also read when the clipboard opens, so only the one before it shows that the keyboard looks
        /// by itself. Catches a look that runs only while the clipboard is open, one that has stopped, and a keyboard that
        /// never learns that iOS no longer asks.
        func testTwoCopiesJoinByThemselvesOnceIOSNoLongerAsks() throws {
            startWithAnEmptyHistory()
            try makeIOSStopAsking()

            let field = openSampleField()
            // On a slow machine, a read can look like a question, and then the keyboard only offers the next copy. Opening
            // the clipboard reads it, which shows once more that iOS does not ask.
            let pairs = [[["o", "a", "k"], ["i", "v", "y"]], [["e", "l", "m"], ["b", "a", "y"]]]
            let joined = pairs.first { pair in
                for word in pair {
                    copy(word, in: field)
                    // Long enough for two looks.
                    Thread.sleep(forTimeInterval: 2.5)
                }
                openClipboard()
                waitForCard(pair[1].joined())
                if says(pair[0].joined(), card(1), seconds: 5) { return true }
                closeClipboard()
                return false
            }
            let last = try XCTUnwrap(joined, "the first copy of each pair has not joined by itself")[1]
            screenshot("clipboard-joined")

            card(0).tap()
            waitForValue(last.joined(), of: field)
            type("delete")
            waitForValue(last.dropLast().joined(), of: field)
            copyWord(in: field)
            waitForCard(last.dropLast().joined())
            waitForCard(last.joined(), at: 1)
        }

        /// Catches a picture that is not kept or has no card, a tap that types something or says nothing, a tapped picture
        /// that joins as a second copy, and a card in the list or among the pinned ones that is no longer a picture.
        func testATappedPictureIsReadyToPaste() throws {
            startWithAnEmptyHistory()
            try makeIOSStopAsking()

            let field = openSampleField()
            copyPicture()
            openClipboard()
            waitForCard("Photo")
            screenshot("clipboard-picture")
            card(0).tap()
            waitForNote("Tap the field, then Paste")
            XCTAssertTrue(card(0).isSelected, "it has the ring")
            waitUntilEmpty(field)
            screenshot("clipboard-picture-ready")
            // Long enough for two looks.
            Thread.sleep(forTimeInterval: 2.5)
            XCTAssertFalse(says("Photo", card(1), seconds: 1), "it has collected its own picture")
            waitForNote("Tap the field, then Paste")

            hold(card(0))
            app.buttons["row-0"].tap()
            let pinned = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value BEGINSWITH %@", "Pinned"), object: card(0))
            wait(for: [pinned], timeout: 5)
            waitForCard("Photo")
            screenshot("clipboard-picture-pinned")

            _ = openPage()
            choose(layout: "list")
            _ = openSampleField()
            openClipboard()
            waitForCard("Photo")
            XCTAssertGreaterThan(card(0).frame.width, app.frame.width * 0.9)
            screenshot("clipboard-picture-list")
            _ = openPage()
            choose(layout: "cards")
        }

        /// As another app does it. On an iPhone, iOS refuses what the test runner copies.
        private func copyPicture() {
            let size = CGSize(width: 600, height: 400)
            let picture = UIGraphicsImageRenderer(size: size).pngData { context in
                for (index, color) in [UIColor.systemTeal, .systemYellow, .systemPink].enumerated() {
                    color.setFill()
                    context.fill(CGRect(x: 200 * index, y: 0, width: 200, height: 400))
                }
            }
            UIPasteboard.general.setData(picture, forPasteboardType: "public.png")
        }

        private func openClipboardInAnotherApp(afterCopying word: [String]) {
            copy(word, in: openSearchInAnotherApp(), of: settings)
            openClipboard(in: settings)
        }

        /// Until the keyboard reads each copy by itself. The words that this takes stay in the history.
        private func makeIOSStopAsking() throws {
            openClipboardInAnotherApp(afterCopying: ["p", "i", "n", "e"])
            // The row in Settings is only there after a first read, also if iOS refuses that one.
            if allowPasteIfAsked(in: settings) { waitForCard("pine", in: settings) }
            try allowInSettings()
            // A read without a question shows the keyboard that it may read by itself. On a slow machine, a read can look
            // like a question.
            let words = [["r", "o", "s", "e"], ["f", "e", "r", "n"], ["m", "o", "s", "s"]]
            let isFree = words.contains { word in
                openClipboardInAnotherApp(afterCopying: word)
                waitForCard(word.joined(), in: settings)
                return !says("iOS asks each time. Stop that", note(in: settings), seconds: 2)
            }
            XCTAssertTrue(isFree, "the keyboard still thinks that iOS asks")
            // The app's word about its own copy can reach the keyboard a moment before that copy. If the last read was the
            // only sign that iOS does not ask, the keyboard then takes it back and only offers the copy. So here are two.
            openClipboardInAnotherApp(afterCopying: ["f", "i", "g"])
            waitForCard("fig", in: settings)
            settings.terminate()
        }

        private func allowInSettings() throws {
            guard allowPastingFromOtherApps() else {
                throw XCTSkip("Settings has no row for pasting from other apps here")
            }
        }

        /// The Simulator of iOS 27.2 cannot show the question of iOS: its log says that the clipboard has no permission to.
        /// So iOS refuses without asking, and only Settings can allow it. Returns false if iOS did not refuse.
        private func allowInSettingsIfRefused() throws -> Bool {
            let refusal = "iOS did not let \(keyboardName) read the last copy. Try again"
            guard says(refusal, note(in: settings), seconds: 3) else { return false }
            screenshot("clipboard-refused")
            try allowInSettings()
            return true
        }
    #endif

    /// Catches a history that starts without being switched on, and a panel that does not say where the switch is.
    func testWhileItIsOffThePanelSaysWhereTheSwitchIs() throws {
        try setHistory(isOn: false)
        let field = openSampleField()
        type("p", "e", "a", "r")
        copyWord(in: field)
        openClipboard()
        XCTAssertTrue(app.staticTexts["Clipboard history is off."].waitForExistence(timeout: 5))
        XCTAssertFalse(card(0).exists)
        XCTAssertFalse(note().exists)
        let place = NSPredicate(format: "label CONTAINS %@", "under Customize, Clipboard")
        XCTAssertTrue(app.staticTexts.matching(place).firstMatch.exists)
        XCTAssertFalse(app.buttons["clipboard-turn-on"].exists, "nothing in the keyboard opens the app")
        XCTAssertFalse(app.buttons["shortcuts"].exists)
        screenshot("clipboard-off")
    }

    /// Catches a panel that closes with the first card, a card that needs a second step, two cards that run together,
    /// and an Undo that takes more than the last one.
    func testATapTypesACardAndThePanelStays() throws {
        #if targetEnvironment(simulator)
            startWithAnEmptyHistory()
        #else
            try setHistory(isOn: true)
        #endif
        let field = openSampleField()
        assertFingersFit("clipboard", "mic-button")
        copyAndOpenClipboard("w", "o", "n", "d", "e", "r", in: field)
        screenshotOfCards("clipboard")
        card(0).tap()
        waitForValue("wonder", of: field)
        waitForNote("1 added")
        card(0).tap()
        waitForValue("wonder wonder", of: field)
        waitForNote("2 added")
        let value = card(0).value as? String ?? ""
        XCTAssertTrue(value.hasSuffix("Added, number 2"), "the card says when it went in")
        XCTAssertFalse(key("a").exists, "the panel stays")
        screenshotOfCards("clipboard-added")

        closeClipboard()
        XCTAssertTrue(app.buttons["undo"].waitForExistence(timeout: 5))
        app.buttons["undo"].tap()
        waitForValue("wonder", of: field)

        openClipboard()
        waitForCard("wonder")
        type("delete")
        waitForValue("wonde", of: field)
        closeClipboard()
        type("r")
        waitForValue("wonder", of: field)
    }

    /// iOS tells a keyboard nothing about a copy from elsewhere, so it has to look. Catches a look that has stopped, and
    /// an offer that does nothing.
    func testANewCopyIsOfferedOrAddedWhileThePanelIsOpen() throws {
        try setHistory(isOn: true)
        let field = openSampleField()
        copyAndOpenClipboard("m", "a", "p", "l", "e", in: field)
        card(0).tap()
        waitForValue("maple", of: field)
        type("delete")
        waitForValue("mapl", of: field)
        copyWord(in: field)
        // Where iOS does not ask any more, the copy joins by itself. That can be so on an iPhone, and after another test.
        if says("New copy. Add it", note(), seconds: 5) {
            waitForCard("maple")
            screenshotOfCards("clipboard-new-copy")
            note().tap()
        }
        waitForCard("mapl")
        waitForCard("maple", at: 1)
    }

    /// The whole way in another app. Catches a panel that closes behind the question of iOS, a read that does not wait
    /// for the answer, and a user who is never told how to stop the question.
    func testACopyFromAnotherAppComesAfterTheAnswer() throws {
        try setHistory(isOn: true)
        #if targetEnvironment(simulator)
            let appearance = XCUIDevice.shared.appearance
            addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = appearance }
            XCUIDevice.shared.appearance = .light
        #endif
        let search = openSearchInAnotherApp()
        copy(["o", "l", "i", "v", "e"], in: search, of: settings)
        openClipboard(in: settings)
        // Whoever has allowed it for good is not asked, and needs no help.
        let wasAsked = allowPasteIfAsked(in: settings)
        #if targetEnvironment(simulator)
            if !wasAsked, try allowInSettingsIfRefused() {
                openClipboardInAnotherApp(afterCopying: ["o", "l", "i", "v", "e"])
            }
        #endif
        waitForCard("olive", in: settings)
        if wasAsked { waitForNote("iOS asks each time. Stop that", in: settings) }
        screenshotOfCards("clipboard-in-a-light-app")
        card(0, in: settings).tap()
        waitForValue("olive", of: search)
    }

    /// Catches a panel that keeps the size it had before the phone turned, and buttons that are too small then.
    func testTheCardsFollowAPhoneThatTurns() throws {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        try setHistory(isOn: true)
        let field = openSampleField()
        copyAndOpenClipboard("c", "e", "d", "a", "r", in: field)
        XCUIDevice.shared.orientation = .landscapeLeft
        waitUntilHittable(card(0), "the cards are still there")
        XCTAssertLessThanOrEqual(card(0).frame.maxY, key("letters").frame.minY)
        assertFingersFit("clipboard-erase")
        screenshotOfCards("clipboard-landscape")
        card(0).tap()
        waitForValue("cedar", of: field)
        XCUIDevice.shared.orientation = .portrait
        waitUntilHittable(card(0), "and still there after turning back")
        closeClipboard()
        type("s")
        waitForValue("cedars", of: field)
    }
}
