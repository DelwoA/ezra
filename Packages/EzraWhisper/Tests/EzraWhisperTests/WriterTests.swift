import Foundation
import Testing

@testable import EzraWhisper

/// Answers as a test wants it. Its answers are as sure as their score is high.
private final class Script: NextToken {
    let context: Int
    var scores = [Float](repeating: 0, count: Token.count)
    var attention: [Float16] = [1, 0]
    /// What was read, one text for each attempt.
    private(set) var texts: [[Int]] = []
    private let answer: (_ attempt: Int, _ text: [Int]) -> [Int: Float]
    private let look: (_ index: Int) -> [Float16]

    /// - Parameters:
    ///   - answer: the scores of the next tokens after this text. All others have a score of 0.
    ///   - look: where the token at this index looks. By default each looks at another moment than the one before.
    init(
        context: Int = 224, look: @escaping (Int) -> [Float16] = { $0 % 2 == 0 ? [1, 0] : [0, 1] },
        answer: @escaping (Int, [Int]) -> [Int: Float]
    ) {
        self.context = context
        self.look = look
        self.answer = answer
    }

    func read(_ token: Int, at index: Int) throws {
        if index == 0 { texts.append([]) }
        // As the real one: a text is read in order and never beyond what fits.
        #expect(index == texts.last?.count && index < context)
        texts[texts.count - 1].append(token)
        scores = [Float](repeating: 0, count: Token.count)
        for (token, score) in answer(texts.count, texts.last!) { scores[token] = score }
        attention = look(index)
    }
}

/// A script that always says the same words, whatever is asked before them.
private func saying(_ words: [Int], score: Float = 30) -> (Int, [Int]) -> [Int: Float] {
    { _, text in
        [
            (text.count > 2 + words.count - 1 ? Token.end : text.count < 2 ? words[0] : words[text.count - 2])
            : score
        ]
    }
}

/// Three words, the first of them with a share of about 10 %.
private func unsureFirst(_ attempt: Int, _ text: [Int]) -> [Int: Float] {
    switch text.count {
    case 1: [Token.zeroSeconds: 30]
    case 2: [10: 8.6]
    case 3, 4: [text.count + 8: 30]
    case 5: [Token.time(1): 30]
    default: [Token.end: 30]
    }
}

@Suite struct WriterTests {
    private let never = { false }

    private func full(_ script: Script) throws -> Written {
        try Writer(model: script).write(.full, seconds: 5, isCancelled: never)
    }

    // MARK: Drafts

    @Test func aDraftHasNoTimes() throws {
        let script = Script(answer: saying([10, 11, 12]))
        let written = try Writer(model: script).write(.draft, seconds: 5, isCancelled: never)
        #expect(written.tokens == [Token.start, Token.noTimes, 10, 11, 12, Token.end])
        #expect(written.sureness > -0.01)
    }

    /// Whisper can go on forever, and a draft must not take longer than the user can wait.
    @Test func aDraftWithoutAnEndIsCutOff() throws {
        let script = Script { _, text in [100 + text.count: 30] }
        let written = try Writer(model: script).write(.draft, seconds: 2, isCancelled: never)
        #expect(written.tokens.filter(Token.isWord).count == 10 + 2 * 8)
        #expect(written.tokens.last == Token.end)
        #expect(script.texts.count == 1, "a weak draft is not tried again")
    }

    @Test func aTextStopsWhereNothingMoreFits() throws {
        // Another word each time, so that nothing repeats itself.
        let script = Script(context: 20) { _, text in [100 + text.count: 30] }
        let written = try Writer(model: script).write(.draft, seconds: 300, isCancelled: never)
        #expect(written.tokens.count == 20 && written.tokens.last == Token.end)
    }

    // MARK: Times

    @Test func timesComeInPairs() throws {
        // It wants a word after the time that ends a part.
        let script = Script { _, text in
            switch text.count {
            case 1: [Token.time(0.4): 30]
            case 2: [10: 30]
            case 3: [Token.time(1): 30]
            case 4: [11: 30, Token.time(1.2): 20]
            case 5: [11: 30]
            default: [Token.end: 30]
            }
        }
        #expect(
            try full(script).tokens == [
                Token.start, Token.time(0.4), 10, Token.time(1), Token.time(1.2), 11, Token.end,
            ])
    }

    @Test func timesNeverGoBack() throws {
        let script = Script { _, text in
            switch text.count {
            case 1: [Token.time(1): 30]
            case 2: [10: 30]
            case 3: [Token.time(0.5): 30, Token.time(1): 29, Token.time(2): 20]
            default: [Token.end: 30]
            }
        }
        #expect(try full(script).tokens == [Token.start, Token.time(1), 10, Token.time(2), Token.end])
    }

    @Test func theFirstWordComesWithinASecond() throws {
        let script = Script { _, text in
            switch text.count {
            case 1: [Token.time(7): 30, Token.time(0.8): 20]
            case 2: [10: 30]
            default: [Token.end: 30]
            }
        }
        #expect(try full(script).tokens == [Token.start, Token.time(0.8), 10, Token.end])
    }

    /// Each time alone is less likely than the word, but together they are likelier.
    @Test func manyTimesBeatOneWord() throws {
        let script = Script { _, text in
            switch text.count {
            case 1: return [Token.zeroSeconds: 30]
            case 2: return [10: 30]
            case 3:
                let times = (0..<20).map { (Token.time(1 + Double($0) * 0.02), Float(29)) }
                return Dictionary(uniqueKeysWithValues: times + [(11, 30)])
            default: return [Token.end: 30]
            }
        }
        #expect(try full(script).tokens == [Token.start, Token.zeroSeconds, 10, Token.time(1), Token.end])
    }

    // MARK: Weak texts

    @Test func aTextThatRepeatsItselfIsTriedAgain() throws {
        let good = saying([10, 11, 12])
        let script = Script { attempt, text in
            attempt == 1 ? [text.count < 60 ? 7 : Token.end: 30] : good(attempt, text)
        }
        #expect(try full(script).tokens.filter(Token.isWord) == [10, 11, 12])
        #expect(script.texts.count == 2)
    }

    @Test func aTextThatIsUnsureIsTriedSixTimesAtMost() throws {
        let script = Script(answer: saying([10, 11, 12], score: 1))
        _ = try full(script)
        #expect(script.texts.count == 6)
    }

    @Test func silenceIsNotTriedAgain() throws {
        let script = Script { _, text in text.count == 1 ? [Token.noSpeech: 30] : [:] }
        let written = try full(script)
        #expect(written.isSilence)
        #expect(script.texts.count == 1)
    }

    /// Words that Whisper is unsure of and that all look at the same moment were never said.
    @Test func wordsThatNeverMoveInTheSoundGo() throws {
        #expect(
            try full(Script(look: { _ in [1, 0] }, answer: unsureFirst)).tokens == [
                Token.start, Token.zeroSeconds, Token.end,
            ])
        #expect(try full(Script(answer: unsureFirst)).tokens.filter(Token.isWord) == [10, 11, 12])
    }

    /// A draft has no times, so nothing follows its last word.
    @Test func aDraftMadeUpInSilenceGoes() throws {
        // A share of about 10 %.
        let words = { (_: Int, text: [Int]) -> [Int: Float] in text.count == 2 ? [10: 8.6] : [Token.end: 30] }
        let made = Script(look: { _ in [1, 0] }, answer: words)
        #expect(
            try Writer(model: made).write(.draft, seconds: 5, isCancelled: never).tokens == [
                Token.start, Token.noTimes, Token.end,
            ])
        let said = try Writer(model: Script(answer: words)).write(.draft, seconds: 5, isCancelled: never)
        #expect(said.tokens.filter(Token.isWord) == [10])
    }

    /// What counts is where Whisper looked before the first word, and not while it read that word.
    @Test func wordsThatStayWhereTheFirstOneWasSaidAreKept() throws {
        let script = Script(look: { $0 == 0 ? [0, 1] : [1, 0] }, answer: unsureFirst)
        #expect(try full(script).tokens.filter(Token.isWord) == [10, 11, 12])
    }

    // MARK: Ends

    @Test func cancellingStopsAtTheNextToken() throws {
        let script = Script { _, text in [100 + text.count: 30] }
        #expect(throws: CancellationError.self) {
            try Writer(model: script).write(.full, seconds: 5) { script.texts.last?.count == 4 }
        }
        #expect(script.texts == [[Token.start, Token.zeroSeconds, 102, 103]])
    }

    /// Without this, the text would be a row of exclamation marks.
    @Test func numbersThatAreNoneAreAnError() throws {
        let script = Script { _, _ in Dictionary(uniqueKeysWithValues: (0..<Token.count).map { ($0, .nan) }) }
        #expect(throws: WhisperError.noAnswer) { try full(script) }
    }
}
