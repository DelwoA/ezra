import Testing

@testable import EzraInference

/// The rules for the words on screen one by one. `DictationAudioTests` plays whole dictations.
@Suite struct LiveTextTests {
    private var text = LiveText()

    /// Catches words around a cut that vanish while the audio after it is still to be drafted.
    @Test mutating func aFinishedChunkWaitsForTheNextDraft() {
        text.draftIsDone("Right a function that", from: .zero, to: .seconds(26), isLast: false)
        #expect(text.takeChange() == "Right a function that")
        text.chunkIsDone("Write a function")
        #expect(text.takeChange() == nil)
        text.draftIsDone("that parses", from: .seconds(23), to: .seconds(29), isLast: false)
        #expect(text.takeChange() == "Write a function that parses")
    }

    /// Catches a panel that blinks when somebody coughs or closes a door.
    @Test mutating func aDraftWithoutWordsChangesNothing() {
        text.draftIsDone("Ship it", from: .zero, to: .seconds(3), isLast: false)
        #expect(text.takeChange() == "Ship it")
        text.draftIsDone("", from: .zero, to: .seconds(5), isLast: false)
        text.draftIsDone("", from: .zero, to: .seconds(6), isLast: true)
        #expect(text.takeChange() == nil)
    }

    /// Catches words that leave the screen one draft after the last draft of their piece heard nothing, and words of one
    /// piece that stand in for another.
    @Test mutating func aLastDraftWithoutWordsKeepsThoseOfTheDraftBefore() {
        text.draftIsDone("one two three", from: .zero, to: .seconds(5), isLast: false)
        text.draftIsDone("", from: .zero, to: .seconds(6), isLast: true)
        #expect(text.takeChange() == "one two three")
        text.draftIsDone("", from: .seconds(6), to: .seconds(12), isLast: true)
        text.draftIsDone("four", from: .seconds(12), to: .seconds(13), isLast: false)
        #expect(text.takeChange() == "one two three four")
    }

    /// Catches an empty panel for somebody who stops speaking in a noisy room. The model was still loading while they
    /// spoke, so there were no drafts.
    @Test mutating func finishedTextAppearsInANoisyRoom() {
        text.chunkIsDone("Call me tomorrow.")
        text.draftIsDone("", from: .seconds(16), to: .seconds(19), isLast: false)
        #expect(text.takeChange() == "Call me tomorrow.")
    }

    /// Catches the finished text being held back at a pause. The last draft reached a moment past the cut.
    @Test mutating func quietAudioCounts() {
        text.draftIsDone("Done", from: .zero, to: .milliseconds(16_400), isLast: false)
        _ = text.takeChange()
        text.chunkIsDone("Done.")
        text.wasQuiet(until: .milliseconds(16_350))
        #expect(text.takeChange() == nil, "less of the recording than before")
        text.wasQuiet(until: .seconds(19))
        #expect(text.takeChange() == "Done.")
    }

    /// Catches text without a limit, which later goes into a file, and lines that jump with every draft.
    @Test mutating func oldTextGoesFromTheFront() {
        let sentence = String(repeating: "a", count: 299)
        text.chunkIsDone("first " + sentence)
        text.chunkIsDone("second " + sentence)
        text.wasQuiet(until: .seconds(40))
        #expect(text.takeChange()?.hasPrefix("first") == true, "without it, too little would remain")
        text.draftIsDone(sentence, from: .seconds(40), to: .seconds(50), isLast: true)
        text.draftIsDone(sentence, from: .seconds(50), to: .seconds(55), isLast: false)
        #expect(text.takeChange()?.hasPrefix("first") == true, "only a finished chunk moves the lines")
        text.chunkIsDone("third " + sentence)
        text.draftIsDone("fourth", from: .seconds(60), to: .seconds(61), isLast: false)
        #expect(text.takeChange() == "second \(sentence) third \(sentence) fourth")
    }
}
