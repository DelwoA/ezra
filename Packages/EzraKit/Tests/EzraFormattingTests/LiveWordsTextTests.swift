import CoreGraphics
import Foundation
import Testing

@testable import EzraFormatting

@Suite struct LiveWordsTextTests {
    /// What stands in orange after the last of these drafts.
    private func changed(_ drafts: String...) -> [String] {
        var words = LiveWords()
        for draft in drafts { _ = words.show(draft, isSolid: false) }
        return words.changed.map { (words.text as NSString).substring(with: $0) }
    }

    private func soft(_ text: String) -> String? {
        var words = LiveWords()
        _ = words.show(text, isSolid: false)
        return words.soft.map { (text as NSString).substring(with: $0) }
    }

    /// Catches orange for every word that is only the next one, also when it takes the place of a half heard one.
    @Test func newWordsAtTheEndAreNoCorrection() {
        #expect(changed("write a", "write a function that").isEmpty)
        #expect(changed("write a fun", "write a function that").isEmpty)
        #expect(changed("", "write").isEmpty)
    }

    @Test func aCorrectedWordFurtherUpIsMarked() {
        #expect(changed("function that passes the date", "function that parses the date and") == ["parses"])
    }

    /// Catches a comparison place by place, where one word more moves all the others.
    @Test func anInsertedWordMarksOnlyItself() {
        #expect(changed("write function that parses the", "write a function that parses the date") == ["a"])
    }

    /// Catches a panel full of orange each time the app forgets the oldest words.
    @Test func wordsThatLeaveAtTheFrontMarkNothing() {
        #expect(changed("one two three four five", "three four five six").isEmpty)
    }

    /// Catches a flash with almost every draft: the model sets commas and capitals anew each time.
    @Test func aCommaOrACapitalIsNoCorrection() {
        #expect(changed("parse the date. And add a test", "parse the date, and add a test for").isEmpty)
        // An apostrophe inside a word is another word.
        #expect(changed("its raining today again", "it's raining today again") == ["it's"])
    }

    /// Catches a panel that turns orange when a finished part replaces its drafts.
    @Test func manyCorrectionsAtOnceAreNotMarked() {
        #expect(changed("1 2 3 4 5 6 7 8 end", "a b c d e f g h end").count == 8)
        #expect(changed("1 2 3 4 5 6 7 8 9 end", "a b c d e f g h i end").isEmpty)
    }

    /// Catches a correction that loses its mark because the same draft also brings many new words at the end.
    @Test func newWordsAtTheEndDoNotCountAsCorrections() {
        #expect(changed("one too three", "one two three 1 2 3 4 5 6 7 8 9") == ["two"])
    }

    /// The ranges count as `NSString` does. Counted in characters, they would colour the wrong letters after an emoji, or
    /// end behind the text and with it the keyboard.
    @Test func rangesFitTextWithLineBreaksAndEmoji() {
        #expect(changed("👩‍👩‍👧 one\n\ntoo three four", "👩‍👩‍👧 one\n\ntwo three four") == ["two"])
        #expect(soft("👩‍👩‍👧 one\ntwo  three\n") == "two  three")
    }

    @Test func theLastTwoWordsAreSoft() {
        #expect(soft("write a function that") == "function that")
        #expect(soft("write") == "write")
        #expect(soft("") == nil)
        #expect(soft(" \n") == nil)
    }

    /// Catches a whole dictation in the soft grey, in a language that puts no spaces between its words.
    @Test func withoutSpacesOnlyTheLastCharactersAreSoft() {
        #expect(soft(String(repeating: "今日は天気", count: 7)) == "天気")
    }

    /// Catches words that stay soft or orange although they are final.
    @Test func afterTheTickNothingIsSoftOrMarked() {
        var words = LiveWords()
        _ = words.show("one too three", isSolid: false)
        _ = words.show("one two three", isSolid: false)
        #expect(words.changed.count == 1, "without a mark this test proves nothing")
        #expect(words.show("one two three", isSolid: true) == true)
        #expect(words.soft == nil && words.changed.isEmpty)
        #expect(words.isSolid)
    }

    /// Catches drawing five times a second although nothing is new, and marks that such a repetition would end early.
    @Test func theSameTextIsNoWork() {
        var words = LiveWords()
        _ = words.show("one too three", isSolid: false)
        _ = words.show("one two three", isSolid: false)
        #expect(words.show("one two three", isSolid: false) == false)
        #expect(words.changed.count == 1)
        #expect(words.show("one two three", isSolid: true) == true, "the tick makes the same words solid")
    }
}

@Suite struct LineWindowTests {
    /// Lines that are full, and so read the same in every draft.
    private func lines(_ count: Int, last: String = "growing") -> [String] {
        (1..<max(1, count)).map { "line \($0)" } + [last]
    }

    @Test func aTextThatFitsStaysAtTheTop() {
        var window = LineWindow()
        for count in 1...4 {
            #expect(window.show(lines(count), capacity: 4) == .fade)
            #expect(window.first == 0 && !window.isCut)
        }
    }

    /// Catches a text that jumps up, and a picture that leaves its place before the lines have arrived.
    @Test func oneLineMoreMovesAllLinesUp() {
        var window = LineWindow()
        _ = window.show(lines(4), capacity: 4)
        #expect(window.show(lines(5), capacity: 4) == .slide)
        #expect(window.first == 1 && window.isCut)
        #expect(window.offset == 1, "the picture still begins with the line that leaves")
        #expect(window.settle() == true)
        #expect(window.offset == 0)
        #expect(window.settle() == false, "nothing is left to draw")
        #expect(window.show(lines(6), capacity: 4) == .slide)
    }

    /// Catches a slide of lines that have broken in other places, which would look like two texts at once.
    @Test func linesThatReadDifferentlyDoNotMove() {
        var window = LineWindow()
        _ = window.show(lines(4), capacity: 4)
        #expect(window.show(["line 1", "other", "line 3", "line 4", "growing"], capacity: 4) == .fade)
        #expect(window.first == 1 && window.offset == 0)
    }

    /// Catches a line that is compared although nobody can see it any more.
    @Test func aCorrectionAboveTheEdgeDoesNotStopTheSlide() {
        var window = LineWindow()
        _ = window.show(lines(6), capacity: 4)
        var next = lines(7)
        next[0] = "corrected"
        #expect(window.show(next, capacity: 4) == .slide)
    }

    /// Catches a slide that would need more lines above the edge than the picture has.
    @Test func twoLinesMoreDoNotSlide() {
        var window = LineWindow()
        _ = window.show(lines(4), capacity: 4)
        #expect(window.show(lines(6), capacity: 4) == .fade)
        #expect(window.first == 2 && window.offset == 0)
    }

    /// Two drafts within a third of a second. Catches a fade between pictures of two places.
    @Test func aDraftDuringASlide() {
        var window = LineWindow()
        _ = window.show(lines(4), capacity: 4)
        _ = window.show(lines(5), capacity: 4)
        #expect(window.show(lines(5, last: "grown"), capacity: 4) == .fade)
        #expect(window.offset == 1, "the slide goes on")
        #expect(window.show(lines(6), capacity: 4) == .atOnce)
        #expect(window.first == 2 && window.offset == 0)
    }

    /// Catches a text that goes down and up again while the last word is heard as a longer and as a shorter one.
    @Test func aLineThatGoesAgainLeavesTheOthersInPlace() {
        var window = LineWindow()
        _ = window.show(lines(5), capacity: 4)
        _ = window.settle()
        for count in [4, 4, 5, 4] {
            #expect(window.show(lines(count, last: "\(count)"), capacity: 4) == .fade)
            #expect(window.first == 1)
        }
        #expect(window.show(lines(6), capacity: 4) == .slide)
    }

    /// Catches an empty last line after the app has forgotten the oldest words and all lines break anew.
    @Test func aShorterTextThatReadsDifferentlyFillsThePanel() {
        var window = LineWindow()
        _ = window.show(lines(6), capacity: 4)
        #expect(window.show((1...5).map { "other \($0)" }, capacity: 4) == .fade)
        #expect(window.first == 1 && window.offset == 0)
    }

    /// Catches words that begin above the edge, where nobody sees them.
    @Test func afterMuchShorterTextTheFirstLineIsThereAgain() {
        var window = LineWindow()
        _ = window.show(lines(5), capacity: 4)
        _ = window.show([], capacity: 4)
        #expect(window.first == 0)
        _ = window.show(lines(1), capacity: 4)
        #expect(window.first == 0)
        _ = window.show(lines(9), capacity: 4)
        _ = window.show(lines(2), capacity: 4)
        #expect(window.first == 0)
    }

    /// Catches half a line at the edge, and a division by zero before the first layout.
    @Test(arguments: [(172.0, 28.33, 6), (114, 28.33, 4), (114, 37.66, 3), (0, 28.33, 1), (100, 0, 1)])
    func onlyWholeLinesCount(height: Double, lineHeight: Double, expected: Int) {
        #expect(LineWindow.capacity(height: height, lineHeight: lineHeight) == expected)
    }
}

@Suite struct ListeningLayoutTests {
    private let opened = Date(timeIntervalSinceReferenceDate: 0)

    /// The sheet opens, and hears after some seconds whether the app sends words.
    private func change(
        _ layout: inout ListeningLayout, after seconds: TimeInterval, offersWords: Bool,
        isRecording: Bool = true
    ) -> ListeningLayout.Change {
        layout.follow(offersWords: offersWords, isRecording: isRecording, now: opened + seconds)
    }

    /// Catches a sheet that shows the large waveform each time until the app has answered.
    @Test func itWaitsForTheAnswerOfTheApp() {
        var layout = ListeningLayout(hasWords: true, now: opened)
        #expect(change(&layout, after: 0, offersWords: false, isRecording: false) == .none)
        #expect(change(&layout, after: 0.1, offersWords: true, isRecording: false) == .none)
        #expect(layout.hasWords)
        // The app is still starting, and says nothing for seconds.
        #expect(change(&layout, after: 5, offersWords: false, isRecording: false) == .none)
    }

    /// Catches a movement that nobody asked for right after the sheet has opened, and a jump later.
    @Test func onlyALateChangeIsAnimated() {
        var early = ListeningLayout(hasWords: false, now: opened)
        #expect(change(&early, after: 0.2, offersWords: true) == .atOnce)
        var late = ListeningLayout(hasWords: false, now: opened)
        #expect(change(&late, after: 2, offersWords: true) == .animated)
        #expect(late.hasWords)
        #expect(change(&late, after: 2.2, offersWords: true) == .none)
    }

    /// Catches a panel that keeps an empty space for words that no longer come.
    @Test func whenWordsEndTheWaveformComesBack() {
        var layout = ListeningLayout(hasWords: true, now: opened)
        #expect(change(&layout, after: 9, offersWords: false) == .animated)
        #expect(!layout.hasWords)
    }

    /// Catches a panel that turns into the large waveform and back whenever the user returns to it.
    @Test func aKeyboardThatComesBackWaitsAgain() {
        var layout = ListeningLayout(hasWords: true, now: opened)
        layout.appear(now: opened + 60)
        #expect(change(&layout, after: 60.1, offersWords: false) == .none)
        #expect(change(&layout, after: 60.5, offersWords: false) == .animated)
    }

    /// Catches a sheet that waits until the clock has caught up again.
    @Test func aClockThatWasSetBackEndsTheWait() {
        var layout = ListeningLayout(hasWords: true, now: opened)
        #expect(change(&layout, after: -600, offersWords: false) == .animated)
    }
}

@Suite struct SpeechHintTests {
    /// Catches "Say something" while the first words are on their way.
    @Test func itGoesWithTheFirstVoiceAndStaysAway() {
        var hint = SpeechHint()
        hint.hear(0.19)
        #expect(hint.isShown(elapsed: 3, words: ""))
        hint.hear(0.2)
        hint.hear(0)
        #expect(!hint.isShown(elapsed: 9, words: ""))
    }

    /// Catches a hint while the microphone is not on yet, and one that flashes in front of somebody who speaks at once.
    @Test func itWaitsForTheRecording() {
        let hint = SpeechHint()
        #expect(!hint.isShown(elapsed: nil, words: ""))
        #expect(!hint.isShown(elapsed: 0.1, words: ""))
        #expect(hint.isShown(elapsed: 0.4, words: ""))
        #expect(!hint.isShown(elapsed: 3, words: "quiet words"))
        #expect(!hint.isShown(elapsed: 3, words: nil), "the app has not answered yet")
    }
}
