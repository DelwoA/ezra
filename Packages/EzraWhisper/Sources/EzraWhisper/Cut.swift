/// A part of the text that was said between two times.
struct Piece: Equatable {
    /// In seconds from the start of the sound.
    var start: Double
    var end: Double
    var words: [Int]
}

/// What one window gives: its finished parts, and how far the next window lies after it.
struct Cut: Equatable {
    var pieces: [Piece] = []
    /// In samples.
    var step: Int

    /// Cuts the text of a window at its pairs of times. What comes after the last pair was cut off by the end of the
    /// window, so the next one starts there.
    ///
    /// - Parameters:
    ///   - start: where the window lies in the sound, in samples.
    ///   - size: how much of the window is sound, in samples.
    init(_ written: Written, start: Int, size: Int) {
        step = size
        if written.silence > 0.6, written.sureness <= -1 { return }
        let tokens = written.tokens
        let offset = Double(start) / Double(Whisper.rate)
        let isTime = tokens.map(Token.isTime)

        var ends = tokens.indices.dropFirst().filter { isTime[$0 - 1] && isTime[$0] }
        guard !ends.isEmpty else {
            let last = tokens.last { $0 > Token.zeroSeconds }.map(Token.seconds)
            let end = last ?? Double(size) / Double(Whisper.rate)
            pieces = [Piece(start: offset, end: offset + end, words: tokens.filter(Token.isWord))]
            return
        }
        let endsWithOneTime = isTime.suffix(3) == [false, true, false]
        let endsWithoutTime = isTime.suffix(3) == [false, false, false]
        if endsWithOneTime { ends.append(tokens.count - 1) }
        if endsWithoutTime { ends.append(tokens.count) }
        var begin = 0
        for end in ends {
            let part = tokens[begin..<end]
            let times = part.filter(Token.isTime).map(Token.seconds)
            pieces.append(
                Piece(
                    start: offset + times.first!, end: offset + times.last!, words: part.filter(Token.isWord))
            )
            begin = end
        }
        if endsWithoutTime { return }
        let next = Int(Float(Token.seconds(tokens[begin - (endsWithOneTime ? 1 : 0)])) * Float(Whisper.rate))
        if next > 0 { step = next }
    }
}
