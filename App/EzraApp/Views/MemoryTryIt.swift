import EzraFormatting
import EzraIPC
import EzraMemory
import SwiftUI
import UIKit

/// A field with the words that the keyboard would offer above it, from the same code and the same files.
struct MemoryTryIt: View {
    let library: MemoryLibrary
    @FocusState.Binding private var isFocused: Bool
    @State private var text = ""
    @State private var suggestions: Suggestions?
    /// Made for the first question and then kept, because it opens the spelling checker and the list of emoji.
    @State private var lookup: MemoryLookup?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(library: MemoryLibrary, isFocused: FocusState<Bool>.Binding) {
        self.library = library
        _isFocused = isFocused
    }

    /// In landscape and with the largest text, the keyboard leaves room for the words and the field, and for nothing
    /// else.
    private var isSmall: Bool { isFocused && (verticalSizeClass == .compact || typeSize.isAccessibilitySize) }

    /// Everything that changes the answer.
    private struct Question: Equatable {
        let text: String
        let options: MemoryOptions?
        let isRead: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            strip
            VStack(alignment: .leading, spacing: 4) {
                if !isSmall {
                    Text("Try it: what the keyboard offers now")
                        .font(.footnote).foregroundStyle(EzraTheme.muted).accessibilityHidden(true)
                }
                TextField("Type here", text: $text)
                    .font(.title3)
                    // The strip helps here, and not the keyboard. It also learns nothing from such a field.
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    .submitLabel(.done)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Try what the keyboard offers")
                    .accessibilityIdentifier("memory-try")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(EzraTheme.card)
        .clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(EzraTheme.hairline) }
        .task(id: Question(text: text, options: library.options, isRead: library.memory != nil)) {
            // The key is drawn first, as in the keyboard.
            guard (try? await Task.sleep(for: .seconds(LookupTurn.pause))) != nil else { return }
            let lookup = lookup ?? MemoryLookup(vocabulary: library.vocabulary)
            self.lookup = lookup
            let memory = library.options?.isOn == true ? library.memory : nil
            let found = await lookup.suggestions(for: text, with: memory)
            if !Task.isCancelled { suggestions = found }
        }
    }

    /// Looks like the bar above the keys: three places, the best word in the middle.
    private var strip: some View {
        let places = suggestions?.places(hasOffer: false) ?? [nil, nil, nil]
        let emoji = suggestions?.emoji.first
        return HStack(spacing: 0) {
            ForEach(places.indices, id: \.self) { index in
                if index > 0 {
                    Rectangle().fill(EzraTheme.wordLine).frame(width: 1, height: 18).accessibilityHidden(true)
                }
                Group {
                    if index == 2, let emoji {
                        place(emoji.text, font: .system(size: 24)) { emoji.edit(at: $0) }
                    } else if let word = places[index] {
                        place(
                            word.kind == .typed(isKnown: false) ? "“\(word.text)”" : word.text,
                            font: .callout.weight(index == 1 ? .semibold : .regular),
                            isQuiet: index != 1, isCorrection: word.kind == .correction
                        ) { word.edit(at: $0) }
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("memory-offer-\(index)")
            }
        }
        .frame(height: 46)
        .background(EzraTheme.keyboard)
        // As far as the words of the keyboard grow.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func place(
        _ word: String, font: Font, isQuiet: Bool = false, isCorrection: Bool = false,
        edit: @escaping (CursorContext) -> SuggestedWord.Edit?
    ) -> some View {
        Button {
            guard let edit = edit(MemoryLookup.cursor(behind: text)) else { return }
            text = text.dropLast(edit.deletions) + edit.insertion
        } label: {
            Text(word)
                .font(font)
                .underline(isCorrection, color: EzraTheme.accent)
                .foregroundStyle(isQuiet ? EzraTheme.secondary : EzraTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Puts it into the field")
    }
}

/// Asks what the keyboard asks. Only the names from the contacts are missing, because iOS gives them to keyboards alone.
private final class MemoryLookup {
    private var suggester: WordSuggester
    private let emojiNames = try? EmojiNames.bundled(language: "en")
    private let speller = Speller()
    private var language = OtherLanguage()

    init(vocabulary: Vocabulary) { suggester = WordSuggester(vocabulary: vocabulary) }

    /// The cursor always counts as standing at the end.
    static func cursor(behind text: String) -> CursorContext {
        CursorContext(before: text, after: "", field: nil)
    }

    func suggestions(for text: String, with memory: Memory?) async -> Suggestions? {
        guard let context = WordContext(Self.cursor(behind: text), hasText: !text.isEmpty) else { return nil }
        suggester.memory = memory
        let suggester = suggester
        for word in language.follow(context) {
            guard let isStranger = await suggester.isStranger(word, asking: speller) else { continue }
            guard !Task.isCancelled else { return nil }
            language.judge(word, isStranger: isStranger)
        }
        var suggestions = await suggester.suggestions(
            for: context, isQuiet: language.isQuiet, asking: speller)
        suggestions.emoji =
            emojiNames?.suggestions(
                for: context, memory: { EmojiMemory() }, learned: memory, canDraw: Self.canDraw) ?? []
        return suggestions
    }

    /// An emoji that this iOS does not know is a box, and that is not as wide.
    private static func canDraw(_ emoji: String) -> Bool {
        func width(_ text: String) -> CGFloat {
            text.size(withAttributes: [.font: UIFont.systemFont(ofSize: 20)]).width
        }
        return abs(width(emoji) - width("😀")) < 0.5
    }
}

/// The spelling checker of iOS, with the same questions as in the keyboard. It needs no rest here, because no key waits
/// for it.
@MainActor
private final class Speller: SpellingChecker {
    private let checker = UITextChecker()
    /// The user's own English comes first, for example British.
    private let language = UITextChecker.availableLanguages.first { $0.hasPrefix("en") } ?? "en_US"

    func isWord(_ word: String) -> Bool? {
        checker.rangeOfMisspelledWord(
            in: word, range: Self.whole(word), startingAt: 0, wrap: false, language: language
        ).location == NSNotFound
    }

    func completions(of word: String) -> [String] {
        checker.completions(forPartialWordRange: Self.whole(word), in: word, language: language) ?? []
    }

    func guesses(for word: String) -> [String] {
        checker.guesses(forWordRange: Self.whole(word), in: word, language: language) ?? []
    }

    private static func whole(_ word: String) -> NSRange { NSRange(location: 0, length: word.utf16.count) }
}
