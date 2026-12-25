/// What the words above the keys depend on: the word before the cursor, what stands in front of it, and how the next
/// word is written.
public struct WordContext: Equatable, Sendable {
    /// The letters before the cursor that can still become another word, as they were typed. Empty after a space.
    public let typed: String
    /// All letters before the cursor, also those of a finished word.
    let atCursor: String
    /// Up to two words in front of it, in lowercase, or one of the signs that `Vocabulary` has for other places.
    let before: [String]
    /// The last finished words in front of the cursor, as they were typed, also those of other sentences.
    let words: [String]
    /// The last ones of them that a phrase can go on with, in lowercase: nothing but one space lies between them, and
    /// between them and the next word.
    let phrase: [String]
    /// Nothing can be seen before or after the cursor. iOS also says so for a moment while there is text.
    let showsNothing: Bool
    let isFieldEmpty: Bool
    /// Shift was on by itself for the first letter of `typed`.
    let startsWithCapital: Bool
    /// The first letter becomes a capital: at the start of a sentence, or because of shift.
    let isCapitalised: Bool
    let isAllCapitals: Bool
    /// What stands before the cursor was dictated.
    let isDictated: Bool
    /// For an emoji. Nil if no word stands there.
    let ending: WordEnding?

    /// Nil where no word can be offered: with a selection, or in the middle of a word. A tap would then have to
    /// change something after the cursor.
    ///
    /// - Parameters:
    ///   - isFinished: what stands before the cursor was dictated. It is not corrected, and only what comes next is
    ///     offered.
    ///   - capitals: none in fields that switch them off, such as those for code, and where the user has just taken
    ///     back the capital that came by itself.
    ///   - hasText: whether iOS says that the field has text, whatever can be seen of it.
    public init?(
        _ cursor: CursorContext, isFinished: Bool = false, capitals: Capitals = .sentences,
        shift: ShiftState.Mode = .off, hasText: Bool = false
    ) {
        guard !cursor.hasSelection else { return nil }
        let (rest, word) = Self.split(cursor.before)
        guard word.isEmpty || !Self.isInsideWord(cursor.after) else { return nil }
        // The end of an address, a file name or a number is no word that can be completed.
        let isPlain = rest.last.map { !Self.marksInNames.contains($0) && !$0.isNumber } ?? true
        isDictated = isFinished
        ending = WordEnding(cursor.before)
        let isNext = isFinished || !isPlain || word.count > Self.longestWord
        atCursor = String(word)
        typed = isNext ? "" : atCursor
        let front = isNext ? cursor.before : String(rest)
        words = Self.lastWords(of: front)
        phrase = FinishedWord.lastJoined(in: front)
        showsNothing = cursor.before.isEmpty && cursor.after.isEmpty
        isFieldEmpty = showsNothing && !hasText
        startsWithCapital = capitals.shift(after: front) == .nextLetter
        let startsSentence = InsertionSpacing.startsSentence(after: front)
        before = startsSentence ? [Self.sentenceStart] : Self.words(before: front)
        // What is typed already shows what the user wants. In front of it, the field and shift decide. One capital
        // shows nothing yet, as in "I'", and neither do letters that have no capitals.
        let hasSmallLetter = typed.contains(where: \.isLowercase)
        let isShown = hasSmallLetter || typed.filter(\.isUppercase).count > 1
        isAllCapitals =
            isShown ? !hasSmallLetter : shift == .locked || capitals == .all && shift != .off
        isCapitalised =
            startsSentence && capitals != .none || typed.first?.isUppercase ?? (shift == .nextLetter)
    }

    /// Nobody types a word that is longer.
    static let longestWord = 24
    static let sentenceStart = "^"
    private static let afterMark = ","
    private static let afterNumber = "0"
    static let anywhere = "*"

    /// Characters that make the letters after them part of a name, an address or code.
    static let marksInNames: Set<Character> = [
        "@", "#", "_", "/", "\\", ".", "=", "&", "~", "%", "+", "$", "*", "<", ">", "|",
    ]

    /// Cuts off the letters at the end. An apostrophe belongs to them, but not at the start.
    static func split(_ text: String) -> (rest: Substring, word: Substring) {
        var start = text.endIndex
        while start > text.startIndex {
            let previous = text.index(before: start)
            guard isInWord(text[previous]) else { break }
            start = previous
        }
        while start < text.endIndex, !text[start].isLetter { start = text.index(after: start) }
        return (text[..<start], text[start...])
    }

    static func isInsideWord(_ after: String) -> Bool {
        after.first.map { isInWord($0) || $0.isNumber } ?? false
    }

    static func isInWord(_ character: Character) -> Bool {
        character.isLetter || character == "'" || character == "’"
    }

    /// The last two words of a sentence, or what stands there instead.
    private static func words(before text: String) -> [String] {
        let text = text[..<(text.lastIndex { !$0.isWhitespace }.map(text.index(after:)) ?? text.startIndex)]
        if text.last?.isNumber == true { return [afterNumber] }
        let (rest, last) = split(String(text))
        guard !last.isEmpty else { return [text.last == "-" ? anywhere : afterMark] }
        let (_, second) = split(String(rest.dropLast { $0 == " " }))
        return (second.isEmpty || !rest.hasSuffix(" ") ? [last] : [second, last]).map(MemoryKey.key)
    }

    /// As the word lists have it.
    static func key(_ word: some StringProtocol) -> String {
        word.lowercased().withStraightApostrophes
    }

    static func hasOnlyEnglishLetters(_ key: String) -> Bool { key.utf8.allSatisfy(isEnglish) }

    static func isEnglish(_ letter: UInt8) -> Bool {
        UInt8(ascii: "a")...UInt8(ascii: "z") ~= letter || letter == UInt8(ascii: "'")
    }

    /// In the form that the learned words have, whatever the app has made of an "é".
    var typedKey: String { MemoryKey.key(typed) }

    /// Whether this is what was typed. An apostrophe may be curly or straight.
    func isTyped(_ word: String) -> Bool { word.withStraightApostrophes == typed.withStraightApostrophes }

    /// Writes a word as this place needs it. A word with a capital of its own, such as "iPhone", keeps it.
    func written(_ word: String) -> String {
        if isAllCapitals { return word.uppercased() }
        guard isCapitalised, word == word.lowercased() else { return word }
        return word.prefix(1).uppercased() + word.dropFirst()
    }
}

extension StringProtocol {
    fileprivate func dropLast(while isDropped: (Character) -> Bool) -> SubSequence {
        self[..<(lastIndex { !isDropped($0) }.map(index(after:)) ?? startIndex)]
    }
}
