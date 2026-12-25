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
    private var forgotten: [UInt64] = []
    // The same two, for looking up. Everything that changes them ends with `index`.
    private var hidden: Set<UInt64> = []
    private var spellings: [String: String] = [:]
    /// By the code of each spelling that the user has corrected or wants: all that mean the same.
    private var sameWords: [UInt64: [String]] = [:]
    private var places: [String: Int] = [:]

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

    /// Changes how something is written, and whether it comes first. What was counted for the old spelling counts for the
    /// new one from now on.
    public mutating func save(_ item: MemoryItem, as text: String, isPinned: Bool) throws(Problem) {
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

    /// One line, with single spaces.
    private static func clean(_ text: String) throws(Problem) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        let text = words.joined(separator: " ")
        guard !text.isEmpty else { throw .empty }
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
        let codes = Set(allSpellings(of: MemoryKey.words(of: entry.name)[...]).map { code($0) })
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
        places = Dictionary(
            entries.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
        (spellings, sameWords) = ([:], [:])
        for entry in entries where entry.emoji == nil {
            guard let was = entry.was else { continue }
            for spelling in was { spellings[spelling] = entry.key }
            for spelling in [entry.key] + was { sameWords[code(spelling)] = [entry.key] + was }
        }
    }

    // MARK: What it means

    private func code(_ name: some StringProtocol) -> UInt64 { MemoryKey.code(name, salt: salt) }

    var hasForgotten: Bool { !forgotten.isEmpty }
    var hasCorrections: Bool { !spellings.isEmpty }

    /// - Parameter name: a word, a phrase, or an emoji with its word.
    func entry(_ name: String) -> Entry? { places[name].map { entries[$0] } }

    func contains(_ key: String) -> Bool { entry(key) != nil }

    /// The words and phrases that go on after these letters, the oldest first.
    func entries(after start: String) -> [Entry] {
        // The name of an emoji's entry starts with the emoji.
        places.filter { $0.key.hasPrefix(start) && $0.key != start }.values.sorted().map { entries[$0] }
    }

    /// Whether the user wants to see none of this, or of any words in it.
    func hides(_ key: String) -> Bool {
        var key = key
        return key.withUTF8 { hides(UnsafeRawBufferPointer($0)) }
    }

    /// The same for letters where they lie.
    func hides(_ key: UnsafeRawBufferPointer) -> Bool {
        guard hasForgotten else { return false }
        if MemoryKey.hasPart(key, salt: salt, where: hidden.contains) { return true }
        // A mark is made from the spelling of its time, and the files have the spelling of theirs.
        guard hasCorrections, MemoryKey.hasPart(key, salt: salt, where: { sameWords[$0] != nil }) else {
            return false
        }
        let words = MemoryKey.words(of: String(decoding: key, as: UTF8.self))
        return words.indices.contains { first in
            words.indices[first...].contains { last in
                allSpellings(of: words[first...last]).contains { hidden.contains(code($0)) }
            }
        }
    }

    /// A text in every mixture of the spellings that mean the same. One of them can be several words.
    private func allSpellings(of words: ArraySlice<String>) -> [String] {
        (1...words.count).flatMap { length -> [String] in
            let start = words.prefix(length).joined(separator: " ")
            guard let starts = sameWords[code(start)] ?? (length == 1 ? [start] : nil) else { return [] }
            let rest = words.dropFirst(length)
            guard !rest.isEmpty else { return starts }
            return allSpellings(of: rest).flatMap { end in starts.map { $0 + " " + end } }
        }
    }

    /// The spelling that the user wants, for one word or several.
    func corrected(_ key: String) -> String {
        guard hasCorrections else { return key }
        if let text = spellings[key] { return text }
        guard key.contains(" ") else { return key }
        let text = MemoryKey.words(of: key).map { spellings[$0] ?? $0 }.joined(separator: " ")
        return spellings[text] ?? text
    }
}
