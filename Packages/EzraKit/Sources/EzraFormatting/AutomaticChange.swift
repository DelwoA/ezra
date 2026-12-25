/// What the keyboard writes by itself in place of a finished word: a text replacement of the user, or "I" for "i".
/// One delete right after it brings back what was typed. `WordSuggester` decides what is written.
///
/// Only a word that was typed on the keys can change. So this compares what the keys have typed with what stands in front
/// of the cursor.
public struct AutomaticChange: Equatable, Sendable {
    /// A word that a key is about to finish.
    public struct Word: Equatable, Sendable {
        let typed: String
        /// Everything visible in front of it.
        let front: String
        /// The space, the line break or the mark that finishes it.
        let mark: Character
        let capitals: Capitals

        /// Whether shift was on by itself for the first letter.
        var startsWithCapital: Bool { capitals.shift(after: front) == .nextLetter }
    }

    public struct Change: Equatable, Sendable {
        public let word: Word
        public let text: String
        /// How many characters it takes the place of.
        public var deletions: Int { word.typed.count }
    }

    /// What the keys have typed. Learning takes its words from here too.
    public var typing = TypedText()
    /// The last change, until the next key that types something.
    private var last: Word?
    private var insertion = LastInsertion()
    /// The word that the user wanted as it was. It is not changed again in its place.
    private var kept: Word?

    public init() {}

    // MARK: What the keys do

    /// A key has typed this. Call it after `change`.
    ///
    /// - Parameter before: what stood in front of the cursor.
    public mutating func typed(_ text: String, before: String?, capitals: Capitals = .sentences) {
        // A new message. The place of the last one is gone.
        if before?.isEmpty != false { kept = nil }
        endChange()
        typing.typed(text, before: before, capitals: capitals)
    }

    public mutating func deleted(_ count: Int = 1) {
        endChange()
        typing.deleted(count)
    }

    /// The user has tapped a word, a phrase or an emoji above the keys.
    ///
    /// - Parameter isKept: it is the word as it was typed.
    public mutating func tapped(
        _ edit: SuggestedWord.Edit, at cursor: CursorContext, isKept: Bool = false, capitals: Capitals
    ) {
        endChange()
        typing.tapped(edit, at: cursor, isKept: isKept, capitals: capitals)
    }

    /// Something other than a key has changed the text, or the cursor has moved.
    public mutating func forget() {
        endChange()
        typing.forget()
    }

    private mutating func endChange() {
        last = nil
        insertion.clear()
    }

    // MARK: The change

    /// What a key changes in the word that it finishes. Nil for almost every key.
    ///
    /// - Parameters:
    ///   - mark: what the key types.
    ///   - before: what stands in front of the cursor. iOS may be late with the last letter, and then nothing changes.
    ///   - text: what is written instead of a word, or nil if it stays.
    public func change(
        endedBy mark: String, before: String?, capitals: Capitals, text: (Word) -> String?
    ) -> Change? {
        let typedHere = typing.word
        guard !typedHere.isEmpty, let before, mark.count == 1, let mark = mark.first, Self.isEnd(mark) else {
            return nil
        }
        // All that was typed has to stand there, and not only an end of it: with "part ii", a late iOS shows "part i".
        guard before.hasSuffix(typedHere) else { return nil }
        for (front, typed) in Self.lastWords(of: before) where typedHere.hasSuffix(typed) {
            let word = Word(typed: String(typed), front: String(front), mark: mark, capitals: capitals)
            let isKept = kept?.typed == word.typed && kept?.front == word.front
            if !isKept, let text = text(word) { return Change(word: word, text: text) }
        }
        return nil
    }

    /// Whether the change fits what stands around the cursor. Nothing changes in the middle of a word.
    public static func isPossible(at cursor: CursorContext) -> Bool {
        !cursor.hasSelection && !WordContext.isInsideWord(cursor.after)
    }

    /// Call right after `typed`. One delete can take the change back.
    ///
    /// - Parameter cursor: what was visible before the change.
    public mutating func record(_ change: Change, at cursor: CursorContext) {
        typing.replaced(change.word.typed, with: change.text, before: change.word.mark)
        guard !change.text.contains(where: Self.mayGoInParts) else { return }
        var place = cursor
        place.before = change.word.front
        last = change.word
        insertion.recordCopy(change.text + String(change.word.mark), insertedAt: place)
    }

    /// A finger has landed on delete. If the last key has changed a word, that is all it takes back.
    ///
    /// - Returns: how many characters go, and what comes back. Nil if delete does what it always does.
    public mutating func takeBack(at cursor: CursorContext) -> (deletions: Int, typed: String)? {
        guard let last, let deletions = insertion.deletionCount(in: cursor) else { return nil }
        forget()
        kept = last
        return (deletions, last.typed)
    }

    /// In scripts such as Sinhala, a delete may remove only the last sign of a character. Counting characters would then
    /// leave half of the text behind. An emoji goes as a whole.
    private static func mayGoInParts(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        return character.unicodeScalars.count > 1 && !first.properties.isEmoji
    }

    // MARK: Words

    /// An apostrophe can still belong to the word.
    private static func isEnd(_ mark: Character) -> Bool {
        mark.isWhitespace || mark == "\"" || mark != "’" && InsertionSpacing.closingMarks.contains(mark)
    }

    /// Two readings of what stands there: all characters since the last space, because "@@" can be an abbreviation too,
    /// and the letters at the end, as in "(omw".
    private static func lastWords(of text: String) -> [(front: Substring, typed: Substring)] {
        let start = text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        guard start < text.endIndex else { return [] }
        let whole = (text[..<start], text[start...])
        let (rest, word) = WordContext.split(text)
        // The end of an address, a number or "well-known" is no word of its own.
        guard word.startIndex != start, !word.isEmpty, let last = rest.last,
            last != "-", !last.isLetter, !last.isNumber, !WordContext.marksInNames.contains(last)
        else { return [whole] }
        return [whole, (rest, word)]
    }
}
