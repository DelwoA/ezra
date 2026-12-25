import EzraFormatting
import EzraIPC
import Foundation
import Observation

/// What was learned, for the app: it learns from dictations, and shows and changes what is there.
///
/// `MemoryHost` moves the files and `Memory` understands them. This puts the two together, and decides what happens when
/// two things come at once. It is the only one in the app that changes the files.
@MainActor @Observable
public final class MemoryLibrary {
    public enum State: Equatable, Sendable {
        /// Nobody has asked for it yet.
        case unread
        case open
        /// iOS does not hand out the files now, as while the iPhone is locked.
        case closed
        /// A later build has written them. They are left alone.
        case newerVersion
        /// The user's own words cannot be read. Nothing is written over them, and only erasing helps.
        case damaged
        /// This build has no folder that it shares with the keyboard.
        case unreachable
    }

    /// How the library reaches the app's settings and the keyboard.
    public struct Connection {
        /// The choice in the app's settings. Nil if there is none, or if iOS cannot read it yet.
        let saved: () -> MemoryOptions?
        /// What the keyboard was told last.
        let published: () -> MemoryOptions?
        let save: (MemoryOptions) -> Void
        /// Tells the keyboard what is in the settings. Returns false if it cannot know yet.
        let publish: () -> Bool
        /// Nil if the glossary cannot be read.
        let glossary: () -> [Glossary.Entry]?
        let saveGlossary: ([Glossary.Entry]) throws -> Void

        public init(
            saved: @escaping () -> MemoryOptions?, published: @escaping () -> MemoryOptions?,
            save: @escaping (MemoryOptions) -> Void, publish: @escaping () -> Bool,
            glossary: @escaping () -> [Glossary.Entry]?,
            saveGlossary: @escaping ([Glossary.Entry]) throws -> Void
        ) {
            self.saved = saved
            self.published = published
            self.save = save
            self.publish = publish
            self.glossary = glossary
            self.saveGlossary = saveGlossary
        }
    }

    public enum Problem: Error, Equatable {
        case empty
        /// More than 60 characters or six words.
        case tooLong
        /// There are a thousand entries.
        case full
        case isThereAlready(String)
        /// The file could not be written, so nothing has changed.
        case notSaved
    }

    /// The last change, as long as it can be taken back.
    public struct Change: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case saved
            /// The keyboard knows it, but the glossary could not take it.
            case savedWithoutGlossary
            case forgotten
            /// The glossary wrote the word in dictations, and does so no longer.
            case forgottenInGlossary
            /// The glossary still writes it, because its file could not be changed.
            case forgottenWithoutGlossary
        }

        public fileprivate(set) var kind: Kind
        /// Two changes of the same kind in a row are two changes.
        public let id = UUID()
        fileprivate let yours: YourWords
        /// Nil if the change did not touch the glossary.
        fileprivate var glossary: [Glossary.Entry]?
        fileprivate let forgotten: MemoryItem?

        public var isForgotten: Bool { forgotten != nil }
    }

    private struct Loaded {
        let generation: Stamp
        var memory: Memory
    }

    public private(set) var state = State.unread
    /// Everything that was learned or added, most used first.
    public private(set) var items: [MemoryItem] = []
    public private(set) var lastChange: Change?
    /// A switch or the erase button could not finish: the keyboard does not know, or erased words may still be there. The
    /// app tries again at each visit.
    public private(set) var isUnfinished = false
    /// For the suggested words and the numbers. Nil until the files were read.
    public var memory: Memory? { loaded?.memory }
    private var loaded: Loaded?

    @ObservationIgnored private let host: MemoryHost?
    @ObservationIgnored private let leavesSpoken: Bool
    @ObservationIgnored public let vocabulary: Vocabulary
    /// Nil only while the app starts.
    @ObservationIgnored public var connection: Connection?

    @ObservationIgnored private var learner = DictationLearner()
    /// Dictated texts that are not counted yet. They are nowhere else any more, and each goes within moments.
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private var lesson: Task<Void, Never>?
    @ObservationIgnored private var listing: Task<Void, Never>?
    /// For the tests: what happens between counting a text and writing the file, and between reading the files and
    /// showing them.
    @ObservationIgnored var hasCounted: () -> Void = {}
    @ObservationIgnored var hasRead: () -> Void = {}

    /// - Parameters:
    ///   - host: nil if this build cannot reach the App Group.
    ///   - leavesSpoken: whether `spoken.txt` belongs to the keyboard, as it does if that writes the dictations.
    public init(host: MemoryHost?, vocabulary: Vocabulary, leavesSpoken: Bool = false) {
        self.host = host
        self.leavesSpoken = leavesSpoken
        self.vocabulary = vocabulary
    }

    /// Nil until the app has come to the screen once.
    ///
    /// The newer one of the two counts, as in `MemoryHost.visit`: a dictation can arrive before that, and must not bring
    /// an old choice back.
    public var options: MemoryOptions? {
        [connection?.saved(), connection?.published()].compactMap(\.self).max {
            ($0.generation, $0.revision) < ($1.generation, $1.revision)
        }
    }

    /// Whether `save` can also correct the text of dictations.
    public var canCorrectDictations: Bool { connection?.glossary() != nil }

    // MARK: The switches and the erase button

    /// Call when the app comes to the screen, before anything else publishes. Finishes what was left to do.
    ///
    /// - Parameter published: what the keyboard was told last.
    public func visit(published: MemoryOptions?, now: Date, publish: () -> Bool) {
        guard let host, let connection else { return }
        isUnfinished = !host.visit(
            saved: connection.saved(), published: published, now: now, save: connection.save, publish: publish
        )
        removeForgotten()
    }

    /// The user moves a switch. What was learned stays.
    public func change(isOn: Bool? = nil, fromTyping: Bool? = nil, fromDictation: Bool? = nil) {
        guard let host, let connection, let options else { return }
        isUnfinished = !host.change(
            options, isOn: isOn, fromTyping: fromTyping, fromDictation: fromDictation, save: connection.save,
            publish: connection.publish)
    }

    /// Erases what was learned, and what the user has added.
    ///
    /// - Parameter isOn: nil leaves the switch as it is.
    /// - Returns: whether everything is gone. Only then may the app say so.
    public func erase(isOn: Bool? = nil, now: Date) -> Bool {
        guard let host, let connection, let options else { return false }
        isUnfinished = !host.erase(
            after: options, isOn: isOn ?? options.isOn, now: now, save: connection.save,
            publish: connection.publish)
        // Also what is only in memory, or it would come back with the next dictation.
        waiting = []
        learner = DictationLearner()
        lastChange = nil
        items = []
        loaded = nil
        // The new folder is empty. Said at once, so that the page does not go and come back.
        if !isUnfinished, let options = self.options, let empty = try? Memory() {
            loaded = Loaded(generation: options.generation, memory: empty)
        }
        state = loaded == nil ? .unread : .open
        reload()
        return !isUnfinished
    }

    // MARK: Reading

    /// Reads the files again. Call it when the page appears, and when iOS opens the files.
    public func refresh() async {
        guard let host else {
            state = .unreachable
            return
        }
        while let options {
            let found = await Self.read(options.generation, from: host, with: vocabulary)
            guard !Task.isCancelled else { return }
            hasRead()
            // The user has changed something meanwhile, so this is out of date.
            guard self.options == options else { continue }
            switch found {
            case .success((let memory, let items)):
                loaded = Loaded(generation: options.generation, memory: memory)
                self.items = items
                state = .open
            case .failure(let problem):
                loaded = nil
                items = []
                state = problem.state
            }
            return
        }
    }

    private struct Unreadable: Error { let state: State }

    @concurrent private nonisolated static func read(
        _ generation: Stamp, from host: MemoryHost, with vocabulary: Vocabulary
    ) async -> Result<(Memory, [MemoryItem]), Unreadable> {
        do {
            // Without a folder, nothing was learned. The next visit makes one.
            let files = try host.read(generation) ?? MemoryFiles()
            let memory = try Memory(typed: files.typed, spoken: files.spoken, yours: files.yours)
            return .success((memory, memory.items(with: vocabulary)))
        } catch MemoryError.newerVersion {
            return .failure(Unreadable(state: .newerVersion))
        } catch MemoryError.damaged, MemoryFileError.tooLarge {
            return .failure(Unreadable(state: .damaged))
        } catch {
            return .failure(Unreadable(state: .closed))
        }
    }

    // MARK: What the user changes

    /// - Parameter isPinned: "Always offer it first."
    public func add(_ text: String, isPinned: Bool = false) throws(Problem) {
        let same = items.first {
            $0.isShown && $0.kind != .emoji && Self.isSame($0.text, text)
        }
        if let same {
            guard isPinned, !same.isPinned else { throw .isThereAlready(same.text) }
            return try save(same, as: same.text, isPinned: true)
        }
        try change(.saved) { memory throws(YourWords.Problem) in
            try memory.yours.add(text, isPinned: isPinned)
        }
    }

    /// "It is right."
    public func confirm(_ item: MemoryItem) throws(Problem) {
        try change(.saved) { memory throws(YourWords.Problem) in try memory.yours.confirm(item) }
    }

    /// - Parameter inDictations: also corrects it in the text of each dictation from now on, through the glossary.
    public func save(
        _ item: MemoryItem, as text: String, isPinned: Bool, inDictations: Bool = false
    ) throws(Problem) {
        let glossary = inDictations ? connection?.glossary() : nil
        try change(.saved, glossary: glossary) { memory throws(YourWords.Problem) in
            try memory.save(item, as: text, isPinned: isPinned)
        }
        guard inDictations else { return }
        // The keyboard knows the word by now, so a glossary that fails takes nothing back.
        let corrected = glossary?.correcting(item.text, to: Self.clean(text))
        guard let corrected, let connection, (try? connection.saveGlossary(corrected)) != nil else {
            lastChange?.kind = .savedWithoutGlossary
            lastChange?.glossary = nil
            return
        }
    }

    /// Also takes the word out of the glossary, where it is all that an entry writes. Otherwise the next dictation would
    /// write it again. An entry that writes more than this word stays.
    public func forget(_ item: MemoryItem) throws(Problem) {
        // An emoji only stops to stand for its word.
        let glossary = item.emoji == nil ? connection?.glossary() ?? [] : []
        let left = glossary.filter { !Self.isSame($0.replacement, item.text) }
        let isInGlossary = left != glossary
        try change(.forgotten, glossary: isInGlossary ? glossary : nil, forgotten: item) {
            memory throws(YourWords.Problem) in memory.yours.forget(item)
        }
        // A row that was swiped away has to be gone at once.
        items.removeAll { $0.id == item.id }
        guard isInGlossary, let connection else { return }
        if (try? connection.saveGlossary(left)) != nil {
            lastChange?.kind = .forgottenInGlossary
        } else {
            lastChange?.kind = .forgottenWithoutGlossary
            lastChange?.glossary = nil
        }
    }

    /// Takes back the last change, also in the glossary.
    ///
    /// - Returns: false if the glossary could not be changed back. The rest is as it was.
    @discardableResult
    public func undo() throws(Problem) -> Bool {
        guard let last = lastChange else { return true }
        try write(isUndo: true) { memory throws(YourWords.Problem) in memory.yours = last.yours }
        lastChange = nil
        if let item = last.forgotten { reload { [weak self] in self?.keep(item) } }
        guard let glossary = last.glossary else { return true }
        return (try? connection?.saveGlossary(glossary)) != nil
    }

    /// A keyboard that was on the screen has taken a forgotten word out of its file by now, and Undo cannot bring its
    /// counts back. Without this, the word would not be on the page either.
    private func keep(_ item: MemoryItem) {
        guard item.isShown, !items.contains(where: { $0.id == item.id && $0.isShown }) else { return }
        _ = try? write { memory throws(YourWords.Problem) in try memory.yours.confirm(item) }
    }

    /// The change stays. Call it when the user can no longer see the button.
    public func endUndo() {
        let isForgotten = lastChange?.isForgotten == true
        lastChange = nil
        if isForgotten { removeForgotten() }
    }

    /// Takes what the user wants forgotten out of the app's file. The keyboard does the same with its own.
    ///
    /// Call it at launch too, because the app can end while Undo is still offered. If it fails, the next visit does it.
    public func removeForgotten() {
        // Until then, Undo brings back what dictations have counted.
        guard lastChange?.isForgotten != true else { return }
        let before = options
        cleanFile()
        if options != before, state == .open { reload() }
    }

    private func cleanFile() {
        // Read here, because what the user has switched off must stay off.
        guard !leavesSpoken, let host, let connection, let options else { return }
        _ = try? host.removeForgotten(
            after: options, save: connection.save, publish: connection.publish,
            clean: Memory.spokenWithoutForgotten)
    }

    private func change(
        _ kind: Change.Kind, glossary: [Glossary.Entry]? = nil, forgotten: MemoryItem? = nil,
        _ edit: (inout Memory) throws(YourWords.Problem) -> Void
    ) throws(Problem) {
        let before = try write(edit)
        lastChange = Change(kind: kind, yours: before, glossary: glossary, forgotten: forgotten)
    }

    /// Writes first, and shows it only then.
    ///
    /// - Returns: what the user had before.
    @discardableResult
    private func write(
        isUndo: Bool = false, _ edit: (inout Memory) throws(YourWords.Problem) -> Void
    ) throws(Problem) -> YourWords {
        // Words of a generation that was erased must not get into the next one.
        guard state == .open, var loaded, let host, let connection, options?.generation == loaded.generation
        else { throw .notSaved }
        let before = loaded.memory.yours
        do throws(YourWords.Problem) {
            try edit(&loaded.memory)
        } catch {
            throw switch error {
            case .empty: .empty
            case .tooLong: .tooLong
            case .full: .full
            }
        }
        // This change ends the last Undo. Once it is written, the file also names what is forgotten only now, and that can
        // still come back.
        if !isUndo, lastChange?.isForgotten == true { cleanFile() }
        guard let options else { throw .notSaved }
        do {
            // If only the signal is lost, the keyboard reads the file when it next appears.
            _ = try host.write(
                yours: loaded.memory.yours.data, after: options, save: connection.save,
                publish: connection.publish)
        } catch {
            throw .notSaved
        }
        self.loaded = loaded
        reload()
        return before
    }

    /// Making the list takes a while, so it comes a moment after the change.
    private func reload(then step: @escaping @MainActor () -> Void = {}) {
        listing?.cancel()
        listing = Task {
            await refresh()
            if !Task.isCancelled { step() }
        }
    }

    private static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isSame(_ first: String, _ second: String) -> Bool {
        func plain(_ text: String) -> String {
            clean(text).lowercased().replacing("’", with: "'").precomposedStringWithCanonicalMapping
        }
        return plain(first) == plain(second)
    }

    // MARK: Learning from dictations

    /// Takes the text of a dictation that a keyboard has inserted, once its file is deleted. Returns at once. If anything
    /// goes wrong from here on, the words are not learned, and nobody hears of it.
    public func learn(_ text: String) {
        guard !leavesSpoken else { return }
        waiting.append(text)
        guard lesson == nil else { return }
        lesson = Task {
            while !waiting.isEmpty { await count(waiting.removeFirst()) }
            lesson = nil
        }
    }

    private func count(_ text: String) async {
        guard let host, let first = options else { return }
        while let options, options.generation == first.generation, options.learnsFromDictation {
            guard
                let lesson = await Self.count(
                    text, as: learner, in: options.generation, of: host, with: vocabulary)
            else { return }
            hasCounted()
            // The user may have erased, switched off or changed something meanwhile. Written now, this would undo it.
            guard self.options == options, let connection else { continue }
            if let spoken = lesson.spoken {
                let isWritten: Bool? = try? host.write(
                    spoken: spoken, after: options, save: connection.save, publish: connection.publish)
                guard isWritten != nil else { return }
            }
            learner = lesson.learner
            if state == .open { await refresh() }
            return
        }
    }

    private struct Lesson: Sendable {
        let learner: DictationLearner
        /// Nil if the text has no words.
        let spoken: Data?
    }

    /// Nil if the files cannot be read or used.
    @concurrent private nonisolated static func count(
        _ text: String, as learner: DictationLearner, in generation: Stamp, of host: MemoryHost,
        with vocabulary: Vocabulary
    ) async -> Lesson? {
        guard let files = (try? host.read(generation)) ?? nil,
            let memory = try? Memory(typed: files.typed, spoken: files.spoken, yours: files.yours)
        else { return nil }
        var learner = learner
        let spoken = learner.learn(text, in: memory, with: vocabulary)
        return Lesson(learner: learner, spoken: spoken)
    }

    /// For the tests: everything that was started is done.
    func finish() async {
        while let lesson { await lesson.value }
        // A step after reading can start the next one.
        var last: Task<Void, Never>?
        while let listing, listing != last {
            last = listing
            await listing.value
        }
    }
}
