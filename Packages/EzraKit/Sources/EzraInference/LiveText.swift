/// The words to show while the user speaks: the finished chunks, then the last draft of each closed piece, then the
/// draft of the piece that is still open.
///
/// It knows no audio, no clock and no formatter. Times are counted from the start of the recording.
struct LiveText: Equatable, Sendable {
    /// The finished text keeps at least this many characters. That fills the panel in every layout, so what goes was
    /// not on screen any more.
    static let shortestFinishedText = 600

    private struct Draft: Equatable {
        let start: Duration
        let words: String
    }

    private var chunks: [String] = []
    private var pieces: [String] = []
    /// The newest one with words. Its piece can be closed by now.
    private var openPiece: Draft?
    /// What is on screen, and how much of the recording it covers.
    private var text = ""
    private var reach = Duration.zero
    /// The last text that was taken.
    private var taken = ""

    /// Its text is better than the drafts of the same audio, and replaces them. On screen that happens together with the
    /// next draft. Until then the words after the cut would vanish.
    mutating func chunkIsDone(_ words: String) {
        pieces = []
        if !words.isEmpty { chunks.append(words) }
        // Only here, because the lines move now anyway.
        while chunks.dropFirst().reduce(0, { $0 + $1.count }) >= Self.shortestFinishedText {
            chunks.removeFirst()
        }
    }

    /// - Parameters:
    ///   - start: where the audio of the draft begins. Everything before it is in a chunk or a closed piece.
    ///   - isLast: true for the last draft of a closed piece, whose words stay.
    mutating func draftIsDone(_ words: String, from start: Duration, to end: Duration, isLast: Bool) {
        // Whisper answers noise with nothing. That says nothing about the audio, and the text must not blink.
        guard !words.isEmpty else {
            // The words of the draft before stay in its place. They can reach past the end of the piece, and are then
            // there twice until the chunk is done. That is better than a hole.
            if isLast, let openPiece, openPiece.start == start { pieces.append(openPiece.words) }
            return show(reaching: start)
        }
        if isLast { pieces.append(words) } else { openPiece = Draft(start: start, words: words) }
        show(isLast ? nil : words, reaching: end)
    }

    /// Nobody spoke from the last chunk or piece until here.
    mutating func wasQuiet(until end: Duration) { show(reaching: end) }

    /// The text, once for each change. Nil if it is still the same.
    mutating func takeChange() -> String? {
        guard text != taken else { return nil }
        taken = text
        return text
    }

    /// Never shows less of the recording than a moment before. After a cut at the quietest place, the words behind the
    /// cut are on screen already.
    private mutating func show(_ openPiece: String? = nil, reaching end: Duration) {
        guard end >= reach else { return }
        reach = end
        text = (chunks + pieces + [openPiece].compactMap(\.self)).joined(separator: " ")
    }
}
