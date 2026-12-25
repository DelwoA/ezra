import XCTest

/// The page that shows what was learned. In demo mode all entries are made up, and each start begins with the same ones.
@MainActor
final class MemoryUITests: KeyboardTestCase {
    private var question: XCUIElement { app.staticTexts["memory-question"] }
    private var message: XCUIElement { app.staticTexts["memory-message"] }
    private var text: XCUIElement { app.textFields["memory-text"] }

    private func openMemory(_ arguments: String...) {
        app.launchArguments = ["--demo"] + arguments
        app.launch()
        let tab = app.tabBars.buttons["Memory"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        XCTAssertTrue(question.waitForExistence(timeout: 10))
    }

    private func openList() {
        let button = app.buttons["memory-see-all"]
        scroll(to: button)
        button.tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5))
    }

    /// A learned word in one of the sentences.
    private func word(_ text: String) -> XCUIElement { app.buttons["memory-word-\(text)"] }

    private func row(_ text: String) -> XCUIElement {
        app.descendants(matching: .any)["memory-row-\(text)"].firstMatch
    }

    private func replaceText(with new: String) {
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        let old = text.value as? String ?? ""
        // Behind the last letter.
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        text.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + new)
    }

    /// The keyboard may write the first letter as a capital.
    private func waitForText(_ text: String, in field: XCUIElement) {
        wait(
            for: [expectation(for: .init(format: "value ==[c] %@", text), evaluatedWith: field)], timeout: 10)
    }

    private func save() {
        app.buttons["memory-save"].tap()
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertTrue(message.label.hasPrefix("Saved"), message.label)
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))
    }

    /// The words are why the field is there. iOS keeps only the field above the keyboard, and once they were behind the
    /// title.
    private func waitForOffers(_ situation: String) {
        let title = app.navigationBars.firstMatch
        let offer = app.buttons["memory-offer-1"]
        let field = app.textFields["memory-try"]
        let areThere = NSPredicate { _, _ in
            MainActor.assumeIsolated {
                offer.exists && offer.isHittable && field.isHittable
                    && offer.frame.minY >= (title.exists ? title.frame.maxY : 0)
                    && offer.frame.maxY <= field.frame.minY
            }
        }
        XCTAssertEqual(
            XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: areThere, object: nil)], timeout: 10), .completed,
            "\(situation): title \(title.exists ? title.frame : .zero), words \(offer.exists ? offer.frame : .zero), field \(field.frame)"
        )
    }

    /// Catches a word that cannot be hit or opens another one, and a "Saved" that leaves the sentence as it was.
    func testAWordIsChangedWhereItStands() {
        openMemory()
        screenshot("memory-page")
        scroll(to: word("machan"))
        // The shortest ones. They are as high as their line, which is less than the 44 points of other buttons, because
        // the sentences have to read as one text.
        for name in ["ela", "oya"] {
            let size = word(name).frame.size
            XCTAssertGreaterThan(size.width, 43.5, name)
            XCTAssertGreaterThan(size.height, 36, name)
        }
        word("machan").tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "machan")
        XCTAssertEqual(app.staticTexts["memory-history"].label, "Used 58 times: 58 typed, 0 spoken.")
        screenshot("memory-entry")
        replaceText(with: "machang")
        XCTAssertFalse(
            app.switches["memory-in-dictations"].exists, "speech recognition has never written this word")
        save()
        XCTAssertTrue(word("machang").waitForExistence(timeout: 5))
        XCTAssertFalse(word("machan").exists)
        screenshot("memory-changed")
    }

    /// Catches a new entry that only the sheet knows, and a search that does not find it.
    func testAnAddedWordIsFound() {
        openMemory()
        app.buttons["memory-add"].tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Karstenberg")
        save()
        openList()
        screenshot("memory-list")
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("karst")
        XCTAssertTrue(row("Karstenberg").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Karstenberg").label.contains("Added by you"), row("Karstenberg").label)
        XCTAssertTrue(row("Nethmi").waitForNonExistence(timeout: 5))
        screenshot("memory-search")
        search.typeText("xyz")
        XCTAssertTrue(app.buttons["memory-add-found"].waitForExistence(timeout: 5))
    }

    /// Catches a row that stays, and an Undo that brings nothing back.
    func testWhatIsForgottenComesBackWithUndo() {
        openMemory()
        openList()
        XCTAssertTrue(row("kohomada").waitForExistence(timeout: 5))
        row("kohomada").swipeLeft()
        let forget = app.buttons["Forget"].firstMatch
        if forget.waitForExistence(timeout: 2) { forget.tap() }
        XCTAssertTrue(app.buttons["memory-undo"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("kohomada").waitForNonExistence(timeout: 2))
        screenshot("memory-forgotten")
        app.buttons["memory-undo"].tap()
        XCTAssertTrue(row("kohomada").waitForExistence(timeout: 5))
    }

    /// Catches an answer that does not count, so that the page asks the same again, and a corrected word that the next
    /// dictation still gets wrong.
    func testAQuestionIsAnswered() {
        openMemory("-appearance", "light")
        XCTAssertEqual(question.label, "Is \"Carsun\" right?")
        screenshot("memory-question-light")
        app.buttons["memory-fix"].tap()
        replaceText(with: "Karsten")
        waitForValue("1", of: app.switches["memory-in-dictations"])
        screenshot("memory-correct")
        save()
        wait(
            for: [expectation(for: .init(format: "label CONTAINS 'Netmi'"), evaluatedWith: question)],
            timeout: 10)
        scroll(to: app.buttons["memory-right"])
        app.buttons["memory-right"].tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        openList()
        // Used only four times, so it stands further down than the list has loaded.
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("karst")
        XCTAssertTrue(row("Karsten").waitForExistence(timeout: 5))
    }

    /// Catches a button that erases without a question, and an "Erased" above words that are still there.
    func testErasingLeavesNothing() {
        openMemory()
        let erase = app.buttons["memory-erase"]
        scroll(to: erase)
        erase.tap()
        let confirm = app.buttons["Erase"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["memory-erased"].firstMatch.waitForExistence(timeout: 5))
        screenshot("memory-erased")
        XCTAssertTrue(app.staticTexts["memory-empty"].waitForExistence(timeout: 5))
        XCTAssertFalse(question.exists)
        XCTAssertFalse(word("Nethmi").exists)
        for _ in 0..<3 { app.swipeDown() }
        screenshot("memory-empty")
    }

    /// The field has to use the same files as the keyboard. Catches one that knows only English, an entry that counts
    /// only after the next start, and offers that nobody sees while they type.
    func testTheFieldOffersWhatWasTaught() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        openMemory()
        let teach = app.textFields["memory-teach"]
        scroll(to: teach)
        teach.tap()
        teach.typeText("usually around noon\n")
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        let field = app.textFields["memory-try"]
        scroll(to: field)
        field.tap()
        field.typeText("usually ")
        let phrase = app.buttons["memory-offer-2"]
        wait(
            for: [expectation(for: .init(format: "label == 'around noon'"), evaluatedWith: phrase)],
            timeout: 10)
        waitForOffers("upright")
        screenshot("memory-try")
        phrase.tap()
        waitForText("usually around noon ", in: field)
        field.typeText("neth")
        let best = app.buttons["memory-offer-1"]
        wait(for: [expectation(for: .init(format: "label == 'Nethmi'"), evaluatedWith: best)], timeout: 10)
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForOffers("on its side")
        screenshot("memory-try-landscape")
        best.tap()
        waitForText("usually around noon Nethmi ", in: field)
    }

    /// Catches words that run out of the screen, where nobody can read or hit them.
    func testTheLargestTextStaysOnTheScreen() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        openMemory("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        screenshot("memory-largest")
        func assertInside(_ element: XCUIElement) {
            scroll(to: element)
            XCTAssertTrue(element.isHittable, element.identifier)
            XCTAssertGreaterThanOrEqual(element.frame.minX, 0, element.identifier)
            XCTAssertLessThanOrEqual(element.frame.maxX, app.frame.maxX, element.identifier)
        }
        for name in ["memory-right", "memory-fix", "memory-wrong"] { assertInside(app.buttons[name]) }
        for name in ["kohomada", "can we move the call", "congrats 🎉"] { assertInside(word(name)) }
        screenshot("memory-largest-sentences")
        let field = app.textFields["memory-try"]
        scroll(to: field)
        field.tap()
        field.typeText("neth")
        waitForOffers("largest text")
        screenshot("memory-try-largest")
        app.terminate()

        openMemory()
        XCUIDevice.shared.orientation = .landscapeLeft
        assertInside(word("can we move the call"))
        screenshot("memory-landscape")
    }

    /// Catches a switch that leaves the learned words in use, and one that erases them although the user keeps them.
    func testWithoutLearningNothingLearnedIsOffered() {
        openMemory()
        let learns = app.switches["memory-on"].firstMatch
        scroll(to: learns)
        flip(learns)
        let keep = app.buttons["Turn off and keep"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        screenshot("memory-off-question")
        keep.tap()
        waitForValue("0", of: learns)
        XCTAssertTrue(app.switches["memory-from-typing"].waitForNonExistence(timeout: 5))
        screenshot("memory-off")

        let field = app.textFields["memory-try"]
        for _ in 0..<6 where !field.isHittable { app.swipeDown(velocity: .slow) }
        field.tap()
        field.typeText("neth")
        let typed = app.buttons["memory-offer-0"]
        XCTAssertTrue(typed.waitForExistence(timeout: 10))
        for index in 0..<3 {
            let offer = app.buttons["memory-offer-\(index)"]
            if offer.exists { XCTAssertNotEqual(offer.label, "Nethmi") }
        }
        XCTAssertTrue(word("Nethmi").exists, "it is kept")
    }
}
