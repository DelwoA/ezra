import EzraFormatting
import UIKit

/// Finds the words above the keys. What to offer is decided in `WordSuggester`; this decides when, and asks iOS.
///
/// The text is read, used and dropped, and nothing of it is logged. Of the words before, only 20 marks stay in memory, see
/// `OtherLanguage`. What was learned comes from `MemoryKeeper`, and nothing here adds to it.
final class WordLookup {
    /// Nil where no words are offered. The bar is then quiet.
    var onWords: ((Suggestions?) -> Void)?

    /// Reads what stands at the cursor. Nil where no words are wanted.
    private let read: () -> WordContext?
    private var turn = LookupTurn()
    private var task: Task<Void, Never>?
    /// What the words on screen belong to. A key press reports the same text up to three times.
    private var shown: WordContext?
    /// False until the first words are there, and while the checker still owes an answer about them.
    private var isSettled = false
    /// Nil if the word lists are missing. The keyboard then types as ever.
    let vocabulary: Vocabulary?
    private var suggester: WordSuggester?
    private let checker = Speller()
    private var language = OtherLanguage()
    /// Nil if the file is missing. The bar then has words only.
    private let emojiNames = EmojiNames.bundled(language: "en")
    private let emojiMemory: () -> EmojiMemory

    /// - Parameters:
    ///   - emojiMemory: which emoji the user types often, and in which skin tone.
    ///   - read: what stands at the cursor, or nil where no words are wanted.
    init(emojiMemory: @escaping () -> EmojiMemory, read: @escaping () -> WordContext?) {
        self.emojiMemory = emojiMemory
        self.read = read
        vocabulary = .bundled
        suggester = vocabulary.map(WordSuggester.init)
    }

    /// What the bar may use from now on. The words on screen stay until the text or something else asks for new ones.
    func use(_ memory: Memory?) {
        suggester?.memory = memory
        isSettled = false
    }

    /// Call after everything that may have changed the text or the cursor. Returns at once.
    func textChanged() {
        guard suggester != nil, turn.textChanged() else { return }
        // It has finished, or it waits for the checker.
        task?.cancel()
        task = Task { [weak self] in
            while await self?.lookUp() == .startOver {}
            // Without this, a mistake would not be corrected until the next key.
            guard let rest = self?.restBeforeAskingAgain, (try? await Task.sleep(for: .seconds(rest))) != nil
            else { return }
            self?.textChanged()
        }
    }

    /// Nil if the checker has said all it was asked.
    private var restBeforeAskingAgain: TimeInterval? { isSettled ? nil : checker.rest }

    /// The keyboard goes. The next field starts with a quiet bar and not with the words of this one.
    func stop() {
        forgetText()
        onWords?(nil)
    }

    /// The cursor is in another field, and so in another message.
    func fieldChanged() { forgetText() }

    /// Of the text, only the marks stay. A lookup that still runs belongs to the old text.
    private func forgetText() {
        task?.cancel()
        task = nil
        turn = LookupTurn()
        isSettled = false
        shown = nil
        language.endMessage()
    }

    /// What a key writes by itself in place of the word that it finishes. The checker is not asked: a key never waits.
    func automaticText(for word: AutomaticChange.Word) -> String? {
        suggester?.automaticText(for: word, in: language)
    }

    /// Names from the contacts and text replacements. iOS gives them to every keyboard, also without Full Access.
    func use(_ lexicon: UILexicon) {
        suggester?.personal = PersonalWords(lexicon.entries.map { ($0.userInput, $0.documentText) })
        language.forgetVerdicts()
        isSettled = false
    }

    private func lookUp() async -> LookupTurn.Result? {
        // The key press is drawn first. This also turns the reports about one key into one lookup.
        try? await Task.sleep(for: .seconds(LookupTurn.pause))
        guard !Task.isCancelled, let suggester else { return nil }
        defer { checker.forgetWord() }
        turn.willRead()
        let context = read()
        guard !isSettled || context != shown else { return turn.finish() }
        var words: Suggestions?
        if let context {
            for word in language.follow(context) { await judge(word, with: suggester) }
            words = await suggester.suggestions(for: context, isQuiet: language.isQuiet, asking: checker)
            words?.emoji =
                emojiNames?.suggestions(
                    for: context, memory: emojiMemory, learned: suggester.memory,
                    canDraw: EmojiPainter.canDraw) ?? []
            // It costs no second question, and is known when the word is finished.
            if !context.typed.isEmpty { await judge(context.typed, with: suggester) }
        }
        guard !Task.isCancelled else { return nil }
        let result = turn.finish()
        if result == .show {
            shown = context
            isSettled = words?.isUnsure != true && (context == nil || language.isSure)
            onWords?(words)
            // Its first answer takes longest, because iOS loads its dictionary. Better now than under the first key.
            if words != nil { checker.wake() }
        }
        return result
    }

    /// Without an answer, the word stays unjudged, and is asked about again. An answer that comes late still belongs to
    /// its word, whatever stands at the cursor by then.
    private func judge(_ word: String, with suggester: WordSuggester) async {
        guard let isStranger = await suggester.isStranger(word, asking: checker), !Task.isCancelled else {
            return
        }
        language.judge(word, isStranger: isStranger)
    }
}

/// iOS's spelling checker, which knows far more words than the list of the keyboard. It has to be used on the main
/// thread, so it rests after a slow answer. The words then come from the list alone.
@MainActor
private final class Speller: SpellingChecker {
    private let checker = UITextChecker()
    private var pace = CheckerPace()
    private var isAwake = false
    /// The suggestions and the quiet bar ask about the same word in one lookup.
    private var last: (word: String, isWord: Bool)?
    /// The user's own English comes first, for example British.
    private let language = UITextChecker.availableLanguages.first { $0.hasPrefix("en") } ?? "en_US"

    func wake() {
        guard !isAwake else { return }
        isAwake = true
        _ = isWord("hello")
    }

    func forgetWord() { last = nil }

    /// How long it gives no answer.
    var rest: TimeInterval { pace.wait(at: CACurrentMediaTime()) }

    func isWord(_ word: String) -> Bool? {
        if let last, last.word == word { return last.isWord }
        let isWord = ask { checker, language in
            checker.rangeOfMisspelledWord(
                in: word, range: Self.whole(word), startingAt: 0, wrap: false, language: language
            ).location == NSNotFound
        }
        last = isWord.map { (word, $0) }
        return isWord
    }

    func completions(of word: String) -> [String] {
        ask { checker, language in
            checker.completions(forPartialWordRange: Self.whole(word), in: word, language: language)
        } ?? []
    }

    func guesses(for word: String) -> [String] {
        ask { checker, language in
            checker.guesses(forWordRange: Self.whole(word), in: word, language: language)
        } ?? []
    }

    private static func whole(_ word: String) -> NSRange { NSRange(location: 0, length: word.utf16.count) }

    private func ask<Answer>(_ question: (UITextChecker, String) -> Answer?) -> Answer? {
        let start = CACurrentMediaTime()
        guard pace.wait(at: start) == 0 else { return nil }
        let answer = question(checker, language)
        pace.answered(from: start, to: CACurrentMediaTime())
        return answer
    }
}

extension Vocabulary {
    /// The lists stay in their files, and iOS loads the few pages that a search touches.
    fileprivate static var bundled: Vocabulary? {
        guard let words = Data.mappedList("words"), let nextWords = Data.mappedList("next-words") else {
            return nil
        }
        return Vocabulary(words: words, nextWords: nextWords)
    }
}

extension EmojiNames {
    fileprivate static func bundled(language: String) -> EmojiNames? {
        Data.mappedList(fileName(for: language)).map(EmojiNames.init)
    }
}

extension Data {
    /// One of the word lists of the keyboard. It stays in its file, and iOS can drop its pages again.
    static func mappedList(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "txt")
            .flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
    }
}

extension UITextDocumentProxy {
    /// False in fields that ask for no help with words, and in those where words make no sense: addresses, numbers,
    /// user names and passwords.
    var wantsWords: Bool {
        guard autocorrectionType != .no, spellCheckingType != .no, isSecureTextEntry != true else {
            return false
        }
        switch keyboardType ?? .default {
        case .URL, .emailAddress, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad,
            .numbersAndPunctuation:
            return false
        case .default, .asciiCapable, .namePhonePad, .twitter, .webSearch: break
        @unknown default: break
        }
        return !holdsNoWords
    }

    /// Whether the app says that the field is for an address, a number, a user name or a password.
    var holdsNoWords: Bool {
        let types: [UITextContentType] = [
            .username, .password, .newPassword, .oneTimeCode, .emailAddress, .URL, .telephoneNumber,
            .creditCardNumber, .postalCode,
        ]
        guard let type = textContentType ?? nil else { return false }
        return types.contains(type)
    }
}
