import Testing

@testable import EzraWhisper

@Suite struct CutTests {
    private func cut(_ tokens: [Int], start: Int = 0, silence: Float = 0, sureness: Float = 0) -> Cut {
        Cut(
            Written(tokens: [Token.start] + tokens + [Token.end], sureness: sureness, silence: silence),
            start: start, size: 480_000)
    }

    /// The end of the window has cut off "13", so the next window hears it again as a whole.
    @Test func theNextWindowStartsAfterTheLastPair() {
        let cut = cut(
            [Token.time(0), 10, 11, Token.time(4), Token.time(4.5), 12, Token.time(20), Token.time(20), 13])
        #expect(
            cut.pieces == [
                Piece(start: 0, end: 4, words: [10, 11]), Piece(start: 4.5, end: 20, words: [12]),
            ])
        #expect(cut.step == 320_000)
    }

    @Test func aTextThatEndsWithItsTimeGoesOnFromThere() {
        let cut = cut([Token.time(0), 10, Token.time(4), Token.time(4), 11, Token.time(6)], start: 160_000)
        #expect(
            cut.pieces == [Piece(start: 10, end: 14, words: [10]), Piece(start: 14, end: 16, words: [11])])
        #expect(cut.step == 96_000)
    }

    /// Nothing was cut off, or nobody knows where.
    @Test func withoutAPairTheNextWindowFollowsThisOne() {
        #expect(
            cut([Token.time(0), 10, 11, Token.time(3)]).pieces == [Piece(start: 0, end: 3, words: [10, 11])])
        #expect(cut([Token.time(0), 10, 11, Token.time(3)]).step == 480_000)
        #expect(cut([10, 11]) == cut([Token.noTimes, 10, 11]))
        #expect(cut([10, 11]).pieces == [Piece(start: 0, end: 30, words: [10, 11])])
    }

    /// Whisper has reached its longest text. The rest of the window is not heard again.
    @Test func moreThanAWordAfterTheLastPairIsKept() {
        let cut = cut([Token.time(0), 10, Token.time(4), Token.time(4), 11, 12])
        #expect(
            cut.pieces == [Piece(start: 0, end: 4, words: [10]), Piece(start: 4, end: 4, words: [11, 12])])
        #expect(cut.step == 480_000)
    }

    @Test func aSilentWindowHasNoText() {
        let words = [Token.time(0), 10, Token.time(3)]
        #expect(cut(words, silence: 0.9, sureness: -2).pieces.isEmpty)
        #expect(cut(words, silence: 0.9, sureness: -2).step == 480_000)
        #expect(!cut(words, silence: 0.9, sureness: -0.2).pieces.isEmpty)
        #expect(!cut(words, silence: 0.1, sureness: -2).pieces.isEmpty)
    }

    /// A step of nothing would hear the same window forever.
    @Test func everyWindowMovesOn() {
        #expect(cut([Token.time(0), Token.time(0), 10]).step > 0)
        #expect(cut([Token.time(0), 10, Token.time(0), Token.time(0), 11]).step > 0)
    }
}
