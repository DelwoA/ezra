/// One word above the keys.
public struct SuggestedWord: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Completes or replaces what was typed.
        case word
        /// What was typed looks like a mistake, and this is what was meant.
        case correction
        /// Exactly what was typed. Nil if nobody could say whether it is a word.
        case typed(isKnown: Bool?)
        /// Comes after what is there.
        case next
    }

    public let text: String
    public let kind: Kind
    /// The letters before the cursor when this was found.
    let atCursor: String

    /// What a tap does. Never anything to the text after the cursor.
    public struct Edit: Equatable, Sendable {
        /// Characters to delete before the cursor.
        public let deletions: Int
        public let insertion: String
        /// How far the cursor moves on afterwards: over a space that is there already.
        public let steps: Int
    }

    /// The same word with curly apostrophes, as the keys type them. What was typed stays as it is, and so does everything
    /// that is more than a word, such as an address.
    fileprivate var withCurlyApostrophes: SuggestedWord {
        if case .typed = kind { return self }
        guard text.allSatisfy(WordContext.isInWord) else { return self }
        return SuggestedWord(text: text.replacing("'", with: "’"), kind: kind, atCursor: atCursor)
    }

    /// Nil if the text has changed so much that the word no longer fits. Words are looked up a moment after a key, so
    /// one more or one fewer letter is still the same word.
    public func edit(at cursor: CursorContext) -> Edit? {
        guard !cursor.hasSelection else { return nil }
        let (_, current) = WordContext.split(cursor.before)
        guard current.isEmpty || !WordContext.isInsideWord(cursor.after) else { return nil }
        let after = cursor.after.first
        let hasSpace = after.map { $0.isWhitespace && !$0.isNewline } ?? false
        let isBeforeMark = after.map(InsertionSpacing.closingMarks.contains) ?? false
        let space = hasSpace || isBeforeMark ? "" : " "

        let isStillTyped = current.hasPrefix(atCursor) || atCursor.hasPrefix(current)
        let deletions: Int
        let insertion: String
        if kind == .next, current == atCursor || current.isEmpty {
            deletions = 0
            insertion = InsertionSpacing.fit(text, before: cursor.before, after: nil)
        } else if kind == .next, atCursor.isEmpty, WordContext.key(text).hasPrefix(WordContext.key(current)) {
            // The first letters of the word came while it was already on offer.
            (deletions, insertion) = Self.replace(current, with: text)
        } else if kind != .next, !current.isEmpty, isStillTyped {
            (deletions, insertion) = Self.replace(current, with: text)
        } else {
            return nil
        }
        return Edit(deletions: deletions, insertion: insertion + space, steps: hasSpace ? 1 : 0)
    }

    /// Keeps the letters that are right already.
    private static func replace(_ typed: Substring, with text: String) -> (deletions: Int, insertion: String)
    {
        let kept = zip(typed, text).prefix { $0 == $1 }.count
        return (typed.count - kept, String(text.dropFirst(kept)))
    }
}

/// Up to three words, the best guess first.
public struct Suggestions: Equatable, Sendable {
    public let words: [SuggestedWord]

    /// Nobody could say whether what was typed is a word. Worth asking again a little later.
    public var isUnsure: Bool { words.contains { $0.kind == .typed(isKnown: nil) } }

    /// For a field where the keys type curly quotes.
    public var withCurlyApostrophes: Suggestions {
        Suggestions(words: words.map(\.withCurlyApostrophes))
    }

    /// The words from left to right. The best guess is in the middle.
    ///
    /// - Parameter hasOffer: Undo, or a dictation that waits, takes the first place. The best guess stays where it is.
    public func places(hasOffer: Bool) -> [SuggestedWord?] {
        func word(_ index: Int) -> SuggestedWord? { index < words.count ? words[index] : nil }
        return hasOffer ? [nil, word(0), word(1)] : [word(1), word(0), word(2)]
    }
}

/// The space that comes with a suggested word. The next character may not need it, or need its place.
public struct AutomaticSpace: Equatable, Sendable {
    public enum Meeting: Equatable, Sendable {
        case nothing
        /// The user typed the space that is there already.
        case isAlreadyThere
        /// A comma or a full stop belongs to the word, so the space goes.
        case hasToGo
    }

    /// The word and its space: how the text before the cursor ends while the space is still the last thing that was
    /// typed.
    private var expected: String?

    public init() {}

    /// A suggested word was typed.
    ///
    /// - Parameter before: the text before the cursor when the word was tapped.
    public init(after edit: SuggestedWord.Edit, before: String) {
        guard edit.steps == 0, edit.insertion.hasSuffix(" ") else { return }
        // The edit alone may be no more than the space, which stands in many places. More than the word would be too
        // much, because iOS does not always show the same length of text.
        let text = (before.dropLast(edit.deletions) + edit.insertion).dropLast()
        let start = text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex
        expected = text[start...] + " "
    }

    /// Call with every key, before it types. Only the first one that types something can meet the space.
    ///
    /// - Parameter before: the text before the cursor. The cursor may have moved since.
    public mutating func meets(_ key: Key, before: String?) -> Meeting {
        // The full stop is on another layer. The keys on the way to it type nothing.
        switch key {
        case .shift, .layer: return .nothing
        case .character, .space, .enter, .delete, .globe: break
        }
        defer { expected = nil }
        guard let expected, before?.hasSuffix(expected) == true else { return .nothing }
        switch key {
        case .space: return .isAlreadyThere
        case .character(let text) where text.first.map(InsertionSpacing.closingMarks.contains) == true:
            return .hasToGo
        default: return .nothing
        }
    }
}
