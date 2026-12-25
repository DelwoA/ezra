import Foundation

/// What `yours.json` holds: the words that the user has added, corrected or kept, and marks for those to be forgotten.
/// The app is its only writer.
///
/// An undo is the value from before, saved again.
public struct YourWords: Equatable, Sendable {
    /// One word, phrase or emoji of the user.
    public struct Entry: Codable, Equatable, Sendable {
        /// As it is to be written.
        public fileprivate(set) var text: String
        /// Other spellings, in small letters. What was counted for them counts for this one.
        public fileprivate(set) var was: [String]?
        /// What the text stands for. Then nothing but the emoji is offered.
        public fileprivate(set) var emoji: String?
        private var pinned: Bool?
        private var addedByUser: Bool?

        /// It is offered before everything else.
        public fileprivate(set) var isPinned: Bool {
            get { pinned == true }
            set { pinned = newValue ? true : nil }
        }
        public fileprivate(set) var isAddedByUser: Bool {
            get { addedByUser == true }
            set { addedByUser = newValue ? true : nil }
        }

        fileprivate init(text: String, emoji: String? = nil) { (self.text, self.emoji) = (text, emoji) }

        var key: String { MemoryKey.key(text) }
        /// What it is found by. An emoji and its word are something else than the word.
        var name: String { emoji.map { "\($0) \(key)" } ?? key }
    }

    public enum Problem: Error, Equatable {
        /// No letter, no digit and no emoji.
        case empty
        /// More than 60 characters or six words.
        case tooLong
        /// There are a thousand entries.
        case full
    }

    public static let mostEntries = 1_000
    static let mostForgotten = 1_000
    public static let longestText = 60
    public static let mostWords = 6
    /// An emoji and six words. Nothing that can be forgotten has more pieces, and no line of a file.
    private static let mostPieces = mostWords + 1
    /// So that the look for forgotten words ends soon, whatever the user has corrected.
    private static let mostMixtures = 1_000
    private static let mostSpellings = 50
    private static let version = 1

    private struct Header: Decodable { let v: Int }
    private struct File: Codable {
        let v: Int
        let salt: String
        let words: [Entry]
        /// Codes and not the words, because nobody wants to find here what he wanted forgotten.
        let forgotten: [String]
    }

    public private(set) var entries: [Entry] = []
    private var salt = MemoryKey.newSalt()
    /// Oldest first.
    private(set) var forgotten: [UInt64] = []
    // The same two, for looking up. Everything that changes them ends with `index`.
    private var hidden: Set<UInt64> = []
    /// For each entry its name, and then everything else that counts for it.
    private var spellings: [[String]] = []
    /// The entry that each of them belongs to.
    private var places: [String: Int] = [:]
    /// The codes of those that are not the only spelling of their entry.
    private var corrections: Set<UInt64> = []
    /// How many words the longest of them has.
    private var longest = 0

    /// Without any words.
    public init() {}

    /// - Parameter data: nil if there is no file yet.
    public init(_ data: Data?) throws(MemoryError) {
        guard let data else { return }
        let decoder = JSONDecoder()
        let file = try? decoder.decode(File.self, from: data)
        // A later build may have other fields.
        guard let version = file?.v ?? (try? decoder.decode(Header.self, from: data).v) else {
            throw .damaged
        }
        guard version <= Self.version else { throw .newerVersion }
        guard let file, let salt = UInt64(file.salt, radix: 16) else { throw .damaged }
        entries = file.words
        self.salt = salt
        forgotten = file.forgotten.compactMap { UInt64($0, radix: 16) }
        guard forgotten.count == file.forgotten.count else { throw .damaged }
        index()
    }

    /// The whole file.
    public var data: Data {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(
                File(
                    v: Self.version, salt: String(salt, radix: 16), words: entries,
                    forgotten: forgotten.map { String($0, radix: 16) }))
        }
    }

    // MARK: What the user does

    /// Adds a word or a phrase by hand.
    ///
    /// - Parameter emoji: if the text is to stand for one.
    public mutating func add(_ text: String, emoji: String? = nil, isPinned: Bool = false) throws(Problem) {
        var entry = Entry(text: try Self.clean(text), emoji: emoji)
        entry.isAddedByUser = true
        entry.isPinned = isPinned
        try put(entry)
    }

    /// "It is right."
    public mutating func confirm(_ item: MemoryItem) throws(Problem) {
        try save(item, as: item.text, isPinned: item.isPinned)
    }

    /// For `Memory.save`, which also knows what could be seen until then.
    mutating func save(_ item: MemoryItem, as text: String, isPinned: Bool) throws(Problem) {
        let old = entries.first { $0.name == item.name }
        var entry = old ?? Entry(text: item.text, emoji: item.emoji)
        entry.text = try Self.clean(text)
        entry.isPinned = isPinned
        var changed = self
        changed.entries.removeAll { $0.name == item.name }
        if entry.key != item.key {
            // An emoji has no other spellings: its old word just stops to stand for it.
            if item.emoji == nil {
                entry.was = (entry.was ?? []) + [item.key]
            } else {
                changed.mark(item.name)
            }
        }
        try changed.put(entry)
        self = changed
    }

    /// It is not learned again, not offered and not shown, until the user adds it by hand.
    public mutating func forget(_ item: MemoryItem) {
        let entry = entries.first { $0.name == item.name }
        entries.removeAll { $0.name == item.name }
        for name in [item.name] + (entry?.was ?? []) { mark(name) }
        index()
    }

    /// One line, with single spaces. Nobody could find a text again in which there is nothing to see, and some letters are
    /// invisible.
    private static func clean(_ text: String) throws(Problem) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        let text = words.joined(separator: " ")
        let hasContent = text.contains { character in
            (character.isLetter || character.isNumber || character.isPicture)
                && character.unicodeScalars.first?.properties.isDefaultIgnorableCodePoint == false
        }
        guard hasContent else { throw .empty }
        guard text.count <= longestText, words.count <= mostWords else { throw .tooLong }
        return text
    }

    private mutating func put(_ new: Entry) throws(Problem) {
        var entry = new
        let place = entries.firstIndex { $0.name == new.name }
        guard place != nil || entries.count < Self.mostEntries else { throw .full }
        if let place {
            let old = entries.remove(at: place)
            entry.was = (old.was ?? []) + (entry.was ?? [])
            entry.isAddedByUser = entry.isAddedByUser || old.isAddedByUser
            // Two become one here. Only the user's own switch for this one takes its pin away, see `save`.
            entry.isPinned = entry.isPinned || old.isPinned
        }
        // Each spelling belongs to one entry, and none to itself.
        var seen: Set<String> = [entry.key]
        let was = (entry.was ?? []).filter { seen.insert($0).inserted }
        entry.was = was.isEmpty ? nil : was
        if entry.emoji == nil {
            for index in entries.indices {
                let left = entries[index].was?.filter { !seen.contains($0) }
                entries[index].was = left?.isEmpty == false ? left : nil
            }
        }
        entries.append(entry)
        index()
        // What the user writes by hand is no longer forgotten.
        let codes = Set(spellings[entries.count - 1].map { code($0) })
        forgotten.removeAll(where: codes.contains)
        hidden = Set(forgotten)
    }

    private mutating func mark(_ name: String) {
        let code = code(name)
        forgotten.removeAll { $0 == code }
        forgotten.append(code)
    }

    private mutating func index() {
        // The file must not grow for ever, and what was forgotten long ago is the least that can be lost.
        forgotten = forgotten.suffix(Self.mostForgotten)
        hidden = Set(forgotten)
        (places, corrections, longest) = ([:], [], 0)
        // A name comes before the other spellings of another entry.
        remember(entries.map { [$0.name] })
        guard entries.contains(where: { $0.was != nil }) else { return }
        remember(entries.map { [$0.name] + ($0.was ?? []) })
        remember(
            spellings.enumerated().map { place, names in
                var seen: Set<String> = []
                return (names + names.flatMap { mixtures(of: $0, besides: [place]) })
                    .filter { seen.insert($0).inserted }
            })
    }

    /// A spelling that two entries have belongs to the one that had it first.
    private mutating func remember(_ new: [[String]]) {
        spellings = new
        for (place, names) in new.enumerated() {
            for name in names {
                if names.count > 1 { corrections.insert(code(name)) }
                guard places[name] == nil else { continue }
                places[name] = place
                longest = max(longest, name.utf8.count { $0 == UInt8(ascii: " ") } + 1)
            }
        }
    }

    /// The text with the other spellings of the entries in it. "velvet thunder" counts for something, and "thundar" for
    /// "thunder". Then so does "velvet thundar".
    ///
    /// - Parameter known: entries that are not looked for, because they are the ones that this is about.
    private func mixtures(of text: String, besides known: Set<Int>) -> [String] {
        guard text.contains(" "), hasCorrection(in: text) else { return [] }
        let words = MemoryKey.words(of: text)
        var mixtures: [String] = []
        var begun = [(text: [String](), next: 0)]
        while let (start, next) = begun.popLast(), mixtures.count < Self.mostSpellings {
            guard next < words.count else {
                mixtures.append(start.joined(separator: " "))
                continue
            }
            begun.append((start + [words[next]], next + 1))
            for (end, place) in texts(at: next, in: words) where !known.contains(place) {
                let names = spellings[place]
                let others = names.flatMap { self.mixtures(of: $0, besides: known.union([place])) }
                let old = words[next..<end].joined(separator: " ")
                for name in names + others where name != old { begun.append((start + [name], end)) }
            }
        }
        // No line of a file is longer.
        return mixtures.filter { $0 != text && MemoryKey.words(of: $0).count <= Self.mostPieces }
    }

    // MARK: What it means

    private func code(_ name: some StringProtocol) -> UInt64 { MemoryKey.code(name, salt: salt) }

    var hasForgotten: Bool { !forgotten.isEmpty }
    var hasCorrections: Bool { !corrections.isEmpty }

    /// - Parameter name: a word, a phrase, or an emoji with its word, as the user wants it.
    func entry(_ name: String) -> Entry? {
        places[name].flatMap { spellings[$0][0] == name ? entries[$0] : nil }
    }

    func contains(_ key: String) -> Bool { entry(key) != nil }

    /// The words and phrases that go on after these letters, the oldest first.
    func entries(after start: String) -> [Entry] {
        // The name of an emoji's entry starts with the emoji.
        spellings.indices.filter { spellings[$0][0].hasPrefix(start) && spellings[$0][0] != start }
            .map { entries[$0] }
    }

    /// A part of a text: something that the user has added or corrected, or else one word.
    struct Piece {
        /// As the user wants it, in small letters.
        let name: String
        let isOfUser: Bool
    }

    /// The whole text. What the user has added or corrected stays together, and the longest of it comes first.
    func pieces(of key: String) -> [Piece] {
        var (text, pieces) = (key, piecesOnce(of: key))
        guard hasCorrections else { return pieces }
        // What was corrected can be a part of something else that was corrected.
        for _ in 0..<Self.mostPieces {
            let new = pieces.map(\.name).joined(separator: " ")
            guard new != text else { break }
            (text, pieces) = (new, piecesOnce(of: new))
        }
        return pieces
    }

    private func piecesOnce(of key: String) -> [Piece] {
        let words = MemoryKey.words(of: key)
        var pieces: [Piece] = []
        var first = 0
        while first < words.count {
            let found = texts(at: first, in: words).first { _ in true }
            pieces.append(
                Piece(name: found.map { spellings[$0.place][0] } ?? words[first], isOfUser: found != nil))
            first = found?.end ?? first + 1
        }
        return pieces
    }

    /// What the user has added or corrected and that starts with this word, the longest first.
    private func texts(at first: Int, in words: [String]) -> some Sequence<(end: Int, place: Int)> {
        stride(from: min(first + longest, words.count), to: first, by: -1).lazy.compactMap { end in
            let text = end == first + 1 ? words[first] : words[first..<end].joined(separator: " ")
            guard let place = places[text] else { return nil }
            // "👍 thumbs" says nothing about "👍 thumbs up".
            let isWhole = first == 0 && end == words.count
            return entries[place].emoji == nil || isWhole ? (end, place) : nil
        }
    }

    /// The text that the user wants, whatever spellings it has.
    func corrected(_ key: String) -> String {
        guard hasCorrections, hasCorrection(in: key) else { return key }
        return pieces(of: key).map(\.name).joined(separator: " ")
    }

    /// Whether one spelling is a part of another, as "zanthe" is if the user wants "Zanthe Perera" for it. Then the shorter
    /// one was counted each time that the longer one was.
    func isInItself(_ name: String) -> Bool {
        pieces(of: name).contains { piece in
            guard piece.isOfUser, let place = places[piece.name] else { return false }
            return spellings[place].dropFirst().contains {
                " \(piece.name) ".contains(" \($0) ") || " \($0) ".contains(" \(piece.name) ")
            }
        }
    }

    private func hasCorrection(in key: String) -> Bool {
        var key = key
        return key.withUTF8 {
            MemoryKey.hasPart(
                UnsafeRawBufferPointer($0), salt: salt, longest: longest, where: corrections.contains)
        }
    }

    // MARK: What is forgotten

    /// Whether the user wants to see none of this, or of any words in it.
    func hides(_ key: String) -> Bool {
        var key = key
        return key.withUTF8 { hides(UnsafeRawBufferPointer($0)) }
    }

    /// The same for letters where they lie.
    func hides(_ key: UnsafeRawBufferPointer) -> Bool {
        // Most lines have nothing of this in them, and need no strings.
        guard hasForgotten,
            MemoryKey.hasPart(
                key, salt: salt, longest: Self.mostPieces,
                where: { hidden.contains($0) || corrections.contains($0) })
        else { return false }
        return hasPart(String(decoding: key, as: UTF8.self), where: hidden.contains)
    }

    /// Whether the user had already forgotten some words of this in the old one, once they are written as they are here.
    func hasPart(of key: String, forgottenIn old: YourWords) -> Bool {
        [key, corrected(key)].contains { text in
            let words = MemoryKey.words(of: text)
            return words.indices.contains { first in
                words[first...].indices.contains { last in
                    old.hides(corrected(words[first...last].joined(separator: " ")))
                }
            }
        }
    }

    /// Takes away the marks that hide this.
    mutating func show(_ key: String) {
        var found: Set<UInt64> = []
        _ = hasPart(key) { code in
            if hidden.contains(code) { found.insert(code) }
            return false
        }
        forgotten.removeAll(where: found.contains)
        hidden.subtract(found)
    }

    /// Whether some words of a text have such a code, one behind the other and in any mixture of their spellings. A mark
    /// is made from the spelling of its time, and the files have the spelling of theirs.
    ///
    /// Not if they are a part of something that the user has added or corrected. He wants that, whatever words are in it.
    func hasPart(_ key: String, where isWanted: (UInt64) -> Bool) -> Bool {
        let name = corrected(key)
        return hasPart(MemoryKey.words(of: key), where: isWanted)
            || name != key && hasPart(MemoryKey.words(of: name), where: isWanted)
    }

    private func hasPart(_ words: [String], where isWanted: (UInt64) -> Bool) -> Bool {
        let ofUser = words.indices.map { Array(texts(at: $0, in: words)) }
        // How the text can go on from each word.
        let ways = words.indices.map { first in
            // The word as it stands here comes first, so that the text itself is always one of the mixtures looked at.
            [(end: first + 1, spellings: [words[first]])]
                + ofUser[first].map { end, place in
                    let names = spellings[place]
                    return (
                        end: end, spellings: end > first + 1 ? names : names.filter { $0 != words[first] }
                    )
                }
        }
        // Where the last one ends of all that the user has added and that has begun by then.
        var end = 0
        for first in words.indices {
            end = max(end, ofUser[first].first?.end ?? 0)
            var codes = [(code: MemoryKey.Code(salt: salt), next: first)]
            for length in 1...Self.mostPieces {
                var longer: [(code: MemoryKey.Code, next: Int)] = []
                for (start, next) in codes where next < words.count {
                    for way in ways[next] {
                        for spelling in way.spellings where longer.count < Self.mostMixtures {
                            var code = start
                            if length > 1 { code.add(" ") }
                            code.add(spelling)
                            if way.end > end, isWanted(code.value) { return true }
                            longer.append((code, way.end))
                        }
                    }
                }
                codes = longer
            }
        }
        return false
    }
}
