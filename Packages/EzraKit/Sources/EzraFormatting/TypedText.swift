/// What the keys have typed in this message: the end of the text in front of the cursor, as far back as nothing else has
/// changed it. There is no other record of it. `AutomaticChange` looks at the word at the cursor, and learning takes the
/// words before it.
///
/// It holds the last two or three words, never more than eight, and nothing once the message ends.
///
/// **When a word is learned:** when the next one is finished too, or when the message ends. It has to stand in the text
/// then, so what the app has changed, or what the user has deleted, does not count. A word that is alone in its field can
/// be a password that the app shows, and is never learned.
public struct TypedText: Equatable, Sendable {
    /// The characters between two spaces, and the spaces behind them.
    private struct Piece: Equatable {
        var letters = ""
        var gap = ""
        /// Some of it did not come from the keys, or the record has only the end of it.
        var isBroken = false
        /// A part of it came from the bar.
        var isTapped = false
        /// It came from the bar, or the user has kept it there, and has not changed it since.
        var isChosen = false
        var isLearned = false
        /// The field wants capitals everywhere, so they say nothing about the word.
        var hasForcedCapitals = false
        /// The words that the bar had for it, in small letters.
        var offered: Set<String> = []

        var length: Int { letters.count + gap.count }
    }

    /// Longer than any abbreviation. A web address must not fill the memory.
    static let longestPiece = 64
    /// Room for a phrase from the bar.
    private static let mostPieces = 8
    /// In fast typing iOS shows the last letters a moment later.
    private static let mostLateLetters = 3

    /// The field is for a password, a code or a card, or wants no words. Then nothing is remembered. Say so before each key.
    public var isPrivate = false { didSet { if isPrivate { forget() } } }

    private var pieces: [Piece] = []
    /// How many characters of the record stood in the text when it was looked at last.
    private var seen = 0
    /// Letters follow right behind the cursor.
    private var isInsideWord = false
    /// The field has more than one word.
    private var hasOthers = false
    /// The next word is not joined to the one that was learned last.
    private var isCut = true
    /// What the bar has for the word that comes next.
    private var coming: Set<String> = []

    public init() {}

    private var text: String { pieces.map { $0.letters + $0.gap }.joined() }

    /// What was typed since the last space. Empty if a part of it came from the bar, because that is what the user wanted.
    var word: String {
        guard let last = pieces.last, last.gap.isEmpty, !last.isTapped else { return "" }
        return last.letters
    }

    // MARK: What changes the text

    /// - Parameter before: what stood in front of the cursor, as far as the keyboard knows.
    mutating func typed(_ text: String, before: String?, capitals: Capitals = .sentences) {
        guard !isPrivate else { return }
        follow(before)
        for character in text {
            append(character)
            pieces[pieces.count - 1].hasForcedCapitals = capitals.areForced
        }
        shorten()
    }

    mutating func deleted(_ count: Int = 1) {
        for _ in 0..<count {
            guard var last = pieces.popLast(), last.length > 0 else { return forget() }
            if !last.gap.isEmpty {
                last.gap.removeLast()
            } else {
                last.letters.removeLast()
                last.isChosen = false
                reopen(&last)
            }
            if last.length > 0 { pieces.append(last) }
        }
        seen = min(seen, text.count)
        if pieces.isEmpty { isCut = true }
    }

    /// Something other than a key has changed the text, or the cursor has moved.
    mutating func forget() {
        pieces = []
        coming = []
        seen = 0
        isCut = true
    }

    /// The user has tapped a word, a phrase or an emoji above the keys.
    ///
    /// - Parameters:
    ///   - edit: what the tap does.
    ///   - cursor: what was around the cursor before it.
    ///   - isKept: it is the word as it was typed.
    mutating func tapped(
        _ edit: SuggestedWord.Edit, at cursor: CursorContext, isKept: Bool = false, capitals: Capitals
    ) {
        guard !isPrivate else { return }
        follow(cursor.before)
        if edit.deletions > 0 { deleted(edit.deletions) }
        if pieces.isEmpty { start() }
        if isKept { choose(capitals) }
        for character in edit.insertion + cursor.after.prefix(edit.steps) {
            append(character)
            if !character.isWhitespace { choose(capitals) }
        }
        if !isKept {
            for index in pieces.indices where pieces[index].isChosen {
                pieces[index].offered.insert(MemoryKey.key(pieces[index].letters))
            }
        }
        shorten()
    }

    private mutating func choose(_ capitals: Capitals) {
        let last = pieces.count - 1
        (pieces[last].isTapped, pieces[last].isChosen) = (true, true)
        pieces[last].hasForcedCapitals = capitals.areForced
    }

    /// The keyboard has written something else for a word that was just finished.
    ///
    /// - Parameter mark: what has finished it, and was typed already.
    mutating func replaced(_ word: String, with text: String, before mark: Character) {
        deleted(word.count + 1)
        if pieces.isEmpty { start() }
        // "I" for "i" is the same word. A text replacement was never typed.
        let isTyped = WordContext.key(text) == WordContext.key(word)
        for character in text + String(mark) {
            append(character)
            if !isTyped { pieces[pieces.count - 1].isBroken = true }
        }
        shorten()
    }

    /// The bar shows these words now.
    public mutating func offered(_ suggestions: Suggestions?) {
        guard let suggestions, !isPrivate else { return }
        let isOpen = pieces.last?.gap.isEmpty == true
        for word in suggestions.places(hasOffer: false).compactMap(\.self) {
            if case .typed = word.kind { continue }
            // Of a phrase, the first word.
            let key = MemoryKey.key(word.text.prefix { !$0.isWhitespace })
            if isOpen, word.kind != .next {
                pieces[pieces.count - 1].offered.insert(key)
            } else {
                coming.insert(key)
            }
        }
    }

    // MARK: What stands in the text

    /// Looks at the text as iOS shows it now. If it shows nothing, the last look counts, because an app that has sent a
    /// message has emptied its field.
    public mutating func see(_ cursor: CursorContext) {
        isInsideWord = WordContext.isInsideWord(cursor.after)
        let words = (cursor.before + cursor.after).split(maxSplits: 2, whereSeparator: \.isWhitespace)
        if !words.isEmpty { hasOthers = words.count > 1 }
        see(cursor.before)
    }

    private mutating func see(_ before: String?) {
        guard let before, !before.isEmpty, !pieces.isEmpty else { return }
        let text = text
        let count = text.count
        // The cursor can also have moved back over some of the words.
        let ends = (0...Self.mostLateLetters).map { count - $0 } + ends.reversed()
        seen = ends.first { $0 > 0 && stands(text.prefix($0), in: before) } ?? 0
        if seen > 0, let last = before.dropLast(seen).last, !last.isWhitespace { pieces[0].isBroken = true }
    }

    /// iOS may show only the last line.
    private func stands(_ part: Substring, in before: String) -> Bool {
        before.hasSuffix(part)
            || part.hasSuffix(before) && part.dropLast(before.count).last?.isNewline == true
    }

    /// Makes sure that the record belongs to this text.
    private mutating func follow(_ before: String?) {
        if let before, !before.isEmpty, !pieces.isEmpty {
            see(before)
            // The cursor is somewhere else, or something else has written here.
            if text.count - seen > Self.mostLateLetters { forget() }
        }
        if pieces.isEmpty { start() }
    }

    // MARK: What is learned

    /// The words that are finished, and that another finished one follows. Each comes once. Call it when a key was typed.
    ///
    /// - Parameter before: what iOS showed in front of the cursor when the key was pressed.
    public mutating func finishedWords(before: String?) -> TypedWords {
        guard pieces.last?.gap.isEmpty == false else { return TypedWords() }
        see(before)
        return take(ends.dropLast().prefix { $0 <= seen }.count)
    }

    /// The message was sent, or the user has left it. Its last words are finished now too.
    public mutating func endMessage() -> TypedWords {
        defer {
            let isPrivate = isPrivate
            self = TypedText()
            self.isPrivate = isPrivate
        }
        guard hasOthers || pieces.count(where: { !$0.letters.isEmpty }) > 1 else { return TypedWords() }
        // The last one needs no space behind it.
        let ends = zip(ends, pieces).map { $0 - $1.gap.count }
        return take(ends.dropLast(isInsideWord ? 1 : 0).prefix { $0 <= seen }.count)
    }

    /// Where each piece ends in the record.
    private var ends: [Int] {
        pieces.reduce(into: []) { ends, piece in ends.append((ends.last ?? 0) + piece.length) }
    }

    /// The words of the first pieces that were not learned yet.
    private mutating func take(_ count: Int) -> TypedWords {
        var words: [FinishedWord] = []
        var front = ""
        for index in 0..<count {
            let piece = pieces[index]
            let known = FinishedWord.words(in: front).count
            front += piece.letters + piece.gap
            guard !piece.isLearned else { continue }
            pieces[index].isLearned = true
            guard !piece.isBroken else {
                isCut = true
                continue
            }
            for word in FinishedWord.words(in: front).dropFirst(known) {
                words.append(
                    FinishedWord(
                        text: word.text, isJoined: word.isJoined && !isCut,
                        startsSentence: word.startsSentence || piece.hasForcedCapitals,
                        wasOffered: piece.offered.contains(MemoryKey.key(word.text)),
                        isChosen: piece.isChosen))
                isCut = false
            }
        }
        // The last one says whether the next is joined to it.
        while pieces.count > 1, pieces[0].isLearned, pieces[1].isLearned { drop() }
        return TypedWords(words: words)
    }

    // MARK: Pieces

    private mutating func start() {
        pieces = [Piece()]
        pieces[0].offered = coming
        coming = []
        seen = 0
        isCut = true
    }

    private mutating func append(_ character: Character) {
        if pieces.isEmpty { start() }
        var last = pieces.removeLast()
        if character.isWhitespace {
            last.gap.append(character)
        } else if last.gap.isEmpty {
            last.letters.append(character)
            last.isChosen = false
            // A full stop behind a word does not make another one of it.
            if WordContext.isInWord(character) || character.isNumber { reopen(&last) }
            if last.letters.count > Self.longestPiece {
                last.letters.removeFirst()
                last.isBroken = true
            }
        } else {
            pieces.append(last)
            last = Piece(letters: String(character), offered: coming)
            coming = []
        }
        pieces.append(last)
    }

    /// It becomes another word.
    private mutating func reopen(_ piece: inout Piece) {
        guard piece.isLearned else { return }
        piece.isLearned = false
        isCut = true
    }

    private mutating func shorten() {
        while pieces.count > Self.mostPieces { drop() }
    }

    private mutating func drop() {
        let first = pieces.removeFirst()
        if !first.isLearned { isCut = true }
        seen = max(0, seen - first.length)
    }
}

extension Capitals {
    /// Then they say nothing about how a word is written.
    fileprivate var areForced: Bool { self == .words || self == .all }
}

/// What the user has typed and the keyboard may learn. Only `TypedMemory` looks into it.
public struct TypedWords: Sendable {
    var words: [FinishedWord] = []
    /// An emoji that the user has taken for a word, and that word.
    var emoji: (text: String, name: String)?

    init(words: [FinishedWord] = []) { self.words = words }

    public init(_ emoji: SuggestedEmoji) { self.emoji = (emoji.emoji.text, emoji.name) }

    public var isEmpty: Bool { words.isEmpty && emoji == nil }
}
