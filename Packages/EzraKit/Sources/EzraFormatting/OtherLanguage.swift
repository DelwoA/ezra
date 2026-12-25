/// Notices that the user writes another language in English letters. The bar is then quiet: the word as it was typed
/// stands in the middle, and the English guesses beside it.
///
/// A stranger is a word that nobody knows as English. `WordSuggester` says which words are strangers, and one that has
/// not been judged yet is none. The words are held only while they stand in front of the cursor. Of the messages before,
/// only marks stay in memory: a stranger or not, for the last 20 words.
public struct OtherLanguage: Equatable, Sendable {
    /// How many words back count, in this message and over all of them.
    static let reach = 20
    /// With fewer words here, the messages before have a say. If they had one for longer, an English message after them
    /// would get no help.
    private static let firstWords = 4
    private static let mostEarlierStrangers = 2

    /// The marks of the messages before, oldest first.
    private var earlier: [Bool] = []
    /// The finished words of this message in front of the cursor.
    private var words: [String] = []
    /// Not finished yet, so it has no say before the message ends.
    private var typed = ""
    private var verdicts: [String: Bool] = [:]
    /// How many words were there already when the keyboard first saw this message. They were counted before, or
    /// somebody else wrote them. Nil until then.
    private var alreadyThere: Int?
    /// iOS shows nothing, but says that there is text. What comes next tells whether the message was sent.
    private var isBlank = false

    public init() {}

    /// Follows the text in front of the cursor.
    ///
    /// - Returns: the finished words that still have to be judged.
    public mutating func follow(_ context: WordContext) -> [String] {
        if context.showsNothing, !context.isFieldEmpty {
            isBlank = true
        } else {
            // An app that sends a message empties its field.
            if context.isFieldEmpty {
                endMessage()
            } else if isBlank, !isContinued(in: context) {
                endMessage()
                // A few letters are the next message. Whole words are a text that was there before.
                alreadyThere = context.words.isEmpty ? 0 : nil
            }
            isBlank = false
            words = context.words
            typed = context.typed
            if alreadyThere == nil { alreadyThere = words.count + (typed.isEmpty ? 0 : 1) }
            verdicts = verdicts.filter { $0.key == typed || words.contains($0.key) }
        }
        var seen: Set<String> = []
        return words.filter { verdicts[$0] == nil && seen.insert($0).inserted }
    }

    /// Whether the same text stands there as before, with at most one character less.
    private func isContinued(in context: WordContext) -> Bool {
        (context.words + [context.typed]).joined(separator: " ")
            .hasPrefix((words + [typed]).joined(separator: " ").dropLast())
    }

    public mutating func judge(_ word: String, isStranger: Bool) { verdicts[word] = isStranger }

    /// The user's names have changed, so every word is judged again.
    public mutating func forgetVerdicts() { verdicts = [:] }

    /// The message was sent, or the user has left it. Its last word is now finished too.
    public mutating func endMessage() {
        let own = (words + (typed.isEmpty ? [] : [typed])).dropFirst(alreadyThere ?? 0)
        earlier = (earlier + own.map { verdicts[$0] == true }).suffix(Self.reach)
        (words, typed, verdicts, alreadyThere, isBlank) = ([], "", [:], nil, false)
    }

    public var isQuiet: Bool {
        words.contains { verdicts[$0] == true } || isQuietFromBefore(wordsHere: words.count)
    }

    /// False if the checker still owes an answer about a word.
    public var isSure: Bool { words.allSatisfy { verdicts[$0] != nil } }

    /// Whether these words in front of the cursor are all known, and the bar is not quiet. For a change that nobody
    /// has asked for: here, a word that has not been judged yet counts against it.
    func isSurelyEnglish(_ words: [String], isKnown: (String) -> Bool) -> Bool {
        !isQuietFromBefore(wordsHere: words.count)
            && words.allSatisfy { verdicts[$0].map(!) ?? isKnown($0) }
    }

    private func isQuietFromBefore(wordsHere count: Int) -> Bool {
        count < Self.firstWords
            && earlier.suffix(Self.reach - count).count(where: \.self) > Self.mostEarlierStrangers
    }
}

extension WordContext {
    /// Room for 20 long words. An app may show the keyboard a whole letter.
    private static let longestReach = 500

    /// The last finished words of a text, as they were typed. An address, a tag, a number and "b4" are no words.
    static func lastWords(of text: String) -> [String] {
        let end = text.suffix(longestReach)
        var pieces = end.split(whereSeparator: \.isWhitespace)
        // The first one may have lost its beginning.
        if end.startIndex != text.startIndex, end.first?.isWhitespace == false { pieces.removeFirst() }
        return pieces.flatMap(words(in:)).suffix(OtherLanguage.reach)
    }

    /// The words of a text without spaces: "well-known" has two, and so has "eka..mata".
    private static func words(in piece: Substring) -> [String] {
        // People put a star or a tilde around a word.
        guard !piece.contains(where: { $0.isNumber || marksInNames.contains($0) && !".*~".contains($0) })
        else { return [] }
        return piece.split { !isInWord($0) && $0 != "." }.flatMap { $0.split(separator: "..") }.compactMap {
            var word = $0
            while let first = word.first, !first.isLetter { word.removeFirst() }
            while let last = word.last, !last.isLetter { word.removeLast() }
            // "example.org"
            return word.isEmpty || word.contains(".") ? nil : String(word)
        }
    }
}
