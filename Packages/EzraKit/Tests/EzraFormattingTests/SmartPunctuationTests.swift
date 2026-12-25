import Foundation
import Testing

@testable import EzraFormatting

private let smart = SmartPunctuation(hasQuotes: true, hasDashes: true)

/// Types one character after the other, as the keys do.
private func typed(_ keys: String, after start: String = "", with rules: SmartPunctuation = smart) -> String {
    keys.reduce(into: start) { text, key in
        let new = rules.typed(String(key), before: text)
        text.removeLast(new.deletions)
        text += new.text
    }
}

@Suite struct SmartPunctuationTests {
    /// What Apple's keyboard types, as measured on an iPhone 12 Pro Max with iOS 27.3. Catches a quote that opens where it
    /// has to close, and a long dash between two years.
    @Test(arguments: [
        ("", "“", "‘", "\u{2014}"), ("a", "”", "’", "\u{2014}"), ("a ", "“", "‘", "\u{2014}"),
        ("(", "“", "‘", "\u{2014}"), ("5", "”", "’", "\u{2013}"), ("a.", "”", "’", "\u{2014}"),
        ("“", "”", "‘", "\u{2014}"),
    ])
    func theyAreApples(before: String, double: String, single: String, dash: String) {
        #expect(typed("\"", after: before) == before + double)
        #expect(typed("'", after: before) == before + single)
        #expect(typed("--", after: before) == before + dash)
    }

    /// After one hyphen, a quote opens. The first of two more makes the dash, and the last one stays.
    @Test func afterAHyphen() {
        #expect(typed("\"", after: "a-") == "a-“")
        #expect(typed("'", after: "a-") == "a-‘")
        #expect(typed("--", after: "a-") == "a\u{2014}-")
    }

    /// What was not measured, by the same rules.
    @Test func whereNobodyHasMeasured() {
        for before in ["\n", "a\t", "[", "{", "a \u{2014}"] {
            #expect(typed("\"", after: before) == before + "“")
            #expect(typed("'", after: before) == before + "‘")
        }
        #expect(typed("'\"hi\"'") == "‘“hi”’")
        #expect(typed("\"'tis\"") == "“‘tis”")
        #expect(smart.typed("\"", before: nil).text == "“", "an empty field")
    }

    /// Catches a line of hyphens that was there already, and that a further one breaks.
    @Test func aLineOfHyphensStays() {
        #expect(typed("-", after: "a--") == "a---")
        #expect(typed("-", after: "a\u{2014}") == "a\u{2014}-")
    }

    /// Catches a field that wants one of the two and gets both.
    @Test func eachCanBeOff() {
        #expect(typed("\"a\"--", with: .init(hasQuotes: false, hasDashes: true)) == "\"a\"\u{2014}")
        #expect(typed("\"a\"--", with: .init(hasQuotes: true, hasDashes: false)) == "“a”--")
        #expect(typed("a.\u{201E}b") == "a.\u{201E}b", "what a held key has offered stays")
    }

    /// Catches a character that the rules change, but that the keyboard never asks them about.
    @Test func theKeyboardAsksAboutEveryCharacterThatChanges() {
        for code in 32..<127 {
            let key = String(UnicodeScalar(UInt8(code)))
            guard !SmartPunctuation.mayChange(key) else { continue }
            for before in ["", "a", "-", "5-"] {
                #expect(smart.typed(key, before: before) == (key, 0))
            }
        }
    }

    /// Catches "--" that stays in fast typing, because iOS still shows the text from before the first hyphen.
    @Test func inFastTypingTheLastKeyCounts() {
        var shift = ShiftState()
        #expect(shift.known("a", at: 9) == "a")
        shift.textChanged(from: "a", inserting: "-", capitals: .none, at: 10)
        #expect(shift.known("a", at: 10.1) == "a-", "iOS is late")
        #expect(shift.known("a-", at: 10.1) == "a-")
        #expect(shift.known("b", at: 11) == "b", "the cursor has moved")
    }

    // MARK: Around curly quotes and dashes

    /// Catches a double space, a swipe on delete and a dictation that know only the straight ones.
    @Test func theRestTreatsThemLikeStraightOnes() {
        for quote in ["'", "’", "\"", "”"] {
            var space = DoubleSpace()
            _ = space.tap(at: 1, before: "a" + quote)
            #expect(space.tap(at: 1.1, before: "a\(quote) ") == true, "\(quote)")
        }
        for dash in ["-", "\u{2013}", "\u{2014}"] {
            #expect(DeleteRepeat.restOfWord(before: "well\(dash)known", hadSelection: false) == 4, "\(dash)")
        }
        #expect(
            WordContext(CursorContext(before: "so\u{2014}tomor", after: "", field: nil))?.typed == "tomor")
    }
}
