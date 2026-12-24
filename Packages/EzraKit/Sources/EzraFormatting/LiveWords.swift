import CoreGraphics
import Foundation

// What the listening panel shows while the user speaks. The drawing is in the keyboard, every decision is here.

/// The words of a running dictation, and how each of them stands there.
///
/// Every draft is a new version of the whole text. The last words are often half heard, so they are softer until more
/// arrive. A word further up that a later draft corrects is marked for a moment.
public struct LiveWords: Equatable, Sendable {
    static let softCount = 2
    /// When a finished part replaces its drafts, many words change at once. Then none is marked.
    static let mostChanges = 8
    /// No word is this long. Such text comes from a language without spaces, where each character counts as a word.
    static let longestWord = 30

    public private(set) var text = ""
    /// After the tick. Nothing will change any more.
    public private(set) var isSolid = false
    public private(set) var soft: NSRange?
    public private(set) var changed: [NSRange] = []

    public init() {}

    /// Returns false if everything stays as it is.
    public mutating func show(_ newText: String, isSolid: Bool) -> Bool {
        guard newText != text || isSolid != self.isSolid else { return false }
        let words = Self.words(of: newText)
        changed = isSolid ? [] : Self.changes(from: Self.words(of: text), to: words, in: newText)
        soft = isSolid ? nil : Self.range(of: words.suffix(Self.softCount), in: newText)
        text = newText
        self.isSolid = isSolid
        return true
    }

    /// The marks have been seen.
    public mutating func unmark() { changed = [] }

    private static func words(of text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace).flatMap { run in
            run.count <= longestWord ? [run] : run.indices.map { run[$0...$0] }
        }
    }

    private static func range(of words: ArraySlice<Substring>, in text: String) -> NSRange? {
        guard let first = words.first, let last = words.last else { return nil }
        return NSRange(first.startIndex..<last.endIndex, in: text)
    }

    /// The new words that have an old one after them. Those at the end are only the next ones, and words that have left
    /// at the front change nothing for the others.
    private static func changes(from old: [Substring], to new: [Substring], in text: String) -> [NSRange] {
        // The model moves commas and capitals with almost every draft. As marks, they would only flicker.
        let inserted = new.map(plain).difference(from: old.map(plain)).insertions.map(\.offset)
        let places = Set(inserted)
        guard let lastOld = new.indices.last(where: { !places.contains($0) }) else { return [] }
        let changed = inserted.filter { $0 < lastOld }
        guard changed.count <= mostChanges else { return [] }
        return changed.map { NSRange(new[$0].startIndex..<new[$0].endIndex, in: text) }
    }

    private static func plain(_ word: Substring) -> String {
        word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }
}

extension CollectionDifference.Change {
    fileprivate var offset: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }
}

/// Which lines of the words can be seen: the newest ones, and only whole lines from the top, so that a text that fits
/// never moves. When it needs one more line, all of them move up by one.
public struct LineWindow: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case atOnce
        /// Every line stays in its place. What is different fades over.
        case fade
        /// The same, while the lines move up by one.
        case slide
    }

    /// The first line in the picture. It stands one line above the edge after a slide, until `settle`.
    public private(set) var base = 0
    public private(set) var first = 0
    private var lines: [String] = []

    public init() {}

    /// How many whole lines fit.
    public static func capacity(height: CGFloat, lineHeight: CGFloat) -> Int {
        lineHeight > 0 ? max(1, Int(height / lineHeight)) : 1
    }

    /// Above the first line there is more. It is softer then, as if the text went on behind the edge.
    public var isCut: Bool { first > 0 }

    /// By how many lines the picture stands above the edge.
    public var offset: Int { first - base }

    public mutating func show(_ newLines: [String], capacity: Int) -> Change {
        let old = self
        // The last line is still growing. All others that can be seen have to read the same.
        let finished = min(old.lines.count, newLines.count) - 1
        let isSameText = zip(old.lines, newLines).prefix(max(0, finished)).dropFirst(old.first).allSatisfy(==)
        lines = newLines
        first = max(0, newLines.count - capacity)
        // A draft that is one line shorter again must not pull the text down, only for the next one to push it up.
        if isSameText, capacity > 1, newLines.count == old.first + capacity - 1 { first = old.first }

        if first == old.first { return .fade }
        if isSameText, first == old.first + 1, old.offset == 0 { return .slide }
        base = first
        // The picture is in another place now, and a fade would show both.
        return old.offset == 0 ? .fade : .atOnce
    }

    /// The slide is over. Returns true if the picture has to be drawn again, one line further down in the text. That
    /// changes nothing on screen, and leaves room for the next slide.
    public mutating func settle() -> Bool {
        guard offset != 0 else { return false }
        base = first
        return true
    }
}

/// Whether the listening sheet leaves room for words, or shows the large waveform instead.
///
/// The keyboard hears a moment after the sheet has opened whether words will come, and again a moment after it has come
/// back from another app. The sheet should not change its mind in front of the user, so it starts with what the last
/// dictation had, and believes in "no words" only when a recording runs and the app had time to answer.
public struct ListeningLayout: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case none
        /// Nobody has seen the other layout yet.
        case atOnce
        case animated
    }

    static let timeToAnswer: TimeInterval = 0.3

    public private(set) var hasWords: Bool
    private var appearedAt: Date

    public init(hasWords: Bool, now: Date) {
        self.hasWords = hasWords
        appearedAt = now
    }

    /// The keyboard is back on screen.
    public mutating func appear(now: Date) { appearedAt = now }

    /// - Parameter offersWords: whether the app says that there are words, or that some will come.
    public mutating func follow(offersWords: Bool, isRecording: Bool, now: Date) -> Change {
        guard offersWords != hasWords else { return .none }
        // Below zero after the clock was set back.
        let isEarly = 0..<Self.timeToAnswer ~= now.timeIntervalSince(appearedAt)
        if !offersWords, isEarly || !isRecording { return .none }
        hasWords = offersWords
        return isEarly ? .atOnce : .animated
    }
}

/// "Say something", in the place of the words until the microphone has heard a voice. The first words come a second or two
/// later, and whoever has spoken by then must not read that nobody hears them.
public struct SpeechHint: Equatable, Sendable {
    /// 40 dB below full scale, where speech near the phone begins.
    static let voice: Float = 0.2
    /// Most people speak at once. For them it would only flash.
    static let delay: TimeInterval = 0.4

    private var hasHeard = false

    public init() {}

    /// - Parameter level: from 0 to 1, as the waveform shows it.
    public mutating func hear(_ level: Float) {
        if level >= Self.voice { hasHeard = true }
    }

    /// - Parameters:
    ///   - elapsed: since the recording began, or nil while nothing is recorded.
    ///   - words: nil while the app has not said that some will come.
    public func isShown(elapsed: TimeInterval?, words: String?) -> Bool {
        !hasHeard && words == "" && elapsed ?? 0 >= Self.delay
    }
}
