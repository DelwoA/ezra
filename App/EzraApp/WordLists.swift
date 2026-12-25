import EzraFormatting
import Foundation

/// The keyboard's lists, which `project.yml` copies into the app too. They stay in their files, and iOS loads the few
/// pages that a search touches.
extension Vocabulary {
    static func bundled() throws -> Vocabulary {
        Vocabulary(words: try .wordList("words"), nextWords: try .wordList("next-words"))
    }
}

extension EmojiNames {
    static func bundled(language: String) throws -> EmojiNames {
        EmojiNames(try .wordList(fileName(for: language)))
    }
}

extension Data {
    fileprivate static func wordList(_ name: String) throws -> Data {
        guard let file = Bundle.main.url(forResource: name, withExtension: "txt") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: file, options: .alwaysMapped)
    }
}
