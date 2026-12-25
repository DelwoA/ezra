import Foundation

/// What was learned, for the keyboard: it adds what was typed at once, and saves it now and then. What was dictated in the
/// keyboard is saved at once. One for each process.
///
/// It never sees a file. The keyboard reads and writes them, and all of it runs away from the main thread.
public actor TypedMemory {
    public typealias Files = (typed: Data?, spoken: Data?, yours: Data?)

    /// So many words are lost at most if iOS ends the keyboard.
    private static let wordsToSave = 50
    /// If nothing can be saved, the oldest go.
    static let mostWaiting = 200
    /// How often a save starts over because another keyboard was faster. Then the words wait for the next one.
    private static let mostTries = 3

    private let vocabulary: Vocabulary
    private var learner = MemoryLearner()
    private var dictations = DictationLearner()
    /// Nil if nothing may be used, or nothing can be read.
    private var memory: Memory?
    private var folder: String?
    /// What the words since the last save have changed, each for itself.
    private var waiting: [[MemoryCounts.Change]] = []
    /// How many words came since the last try to save. After a failure, the next word must not try again.
    private var wordsSinceSave = 0
    /// The file still says something that the user wants forgotten.
    private var hasToForget = false

    public init(vocabulary: Vocabulary) { self.vocabulary = vocabulary }

    var isSaveDue: Bool { hasToForget || wordsSinceSave >= Self.wordsToSave }

    /// Reads the files. Call it when the keyboard appears and when the app has changed something. Call `saveIfDue` then.
    ///
    /// - Parameters:
    ///   - newFolder: the folder of the files. Another one means that the user has erased everything, so nothing goes from
    ///     the old into the new one.
    ///   - isUsed: false if the user has turned all of it off. The files are read all the same, because a word that he
    ///     wants forgotten has to go in any case.
    ///   - read: nil if there is no such folder. Throws if it cannot be read now, for example while the iPhone is locked.
    /// - Returns: what the bar may use from now on.
    public func open(_ newFolder: String, isUsed: Bool, read: @Sendable () throws -> Files?) -> Memory? {
        if newFolder != folder || !isUsed {
            forget()
            folder = newFolder
        }
        do {
            guard let files = try read() else { return forget() }
            var new = try Memory(files)
            hasToForget = new.typed.has(where: new.yours.hides)
            guard isUsed else { return nil }
            for change in waiting.joined() { new.typed.apply(change) }
            memory = new
        } catch is MemoryError {
            // A later build has written it, or it is damaged. Then nothing is written over it.
            return forget()
        } catch {
            // What was read before is still right.
        }
        return memory
    }

    /// - Returns: what the bar may use from now on, with these words. Nil if nothing can be learned.
    public func learn(_ typed: TypedWords) -> Memory? {
        // Taken out while it changes, so that its tables are not copied twice.
        guard var new = memory else { return nil }
        memory = nil
        for word in typed.words {
            waiting.append(
                learner.learn(word, in: &new.typed, yours: new.yours, vocabulary: vocabulary))
        }
        if let emoji = typed.emoji {
            waiting.append(
                learner.learn(emoji: emoji.text, for: emoji.name, in: &new.typed, yours: new.yours))
        }
        wordsSinceSave += typed.words.count + (typed.emoji == nil ? 0 : 1)
        waiting = waiting.suffix(Self.mostWaiting)
        memory = new
        return new
    }

    /// Adds what waits to the file as it is now, because another keyboard may have written it since, and takes out what the
    /// user wants forgotten.
    ///
    /// - Parameter write: replaces the file in one step. Gets the old one too, and returns false if that is no longer the
    ///   one on the disk.
    /// - Returns: what the bar may use from now on.
    public func save(
        read: @Sendable () throws -> Files?, write: @Sendable (_ new: Data, _ old: Data?) throws -> Bool
    ) -> Memory? {
        guard hasToForget || memory != nil && !waiting.isEmpty else { return memory }
        (wordsSinceSave, hasToForget) = (0, false)
        do {
            for _ in 0..<Self.mostTries {
                guard let files = try read() else { return forget() }
                // What the app has said is as old as `memory`. If it changes, `open` comes again.
                var new = try Memory(typed: files.typed, yours: files.yours)
                let thousand = new.typed.thousand
                for change in waiting.joined() { new.typed.apply(change) }
                let data = new.typed.saved(after: thousand, yours: new.yours, vocabulary: vocabulary)
                guard try write(data, files.typed) else { continue }
                waiting = []
                // Nil while all of it is off.
                if let spoken = memory?.spoken {
                    new.spoken = spoken
                    memory = new
                }
                break
            }
        } catch is MemoryError {
            return forget()
        } catch {
            // It waits for the next time.
        }
        return memory
    }

    public func saveIfDue(
        read: @Sendable () throws -> Files?, write: @Sendable (_ new: Data, _ old: Data?) throws -> Bool
    ) -> Memory? {
        isSaveDue ? save(read: read, write: write) : memory
    }

    // MARK: Dictations

    /// Counts the words of a dictation that the keyboard has written itself.
    ///
    /// - Parameter write: as in `save`, for the file of what was spoken.
    /// - Returns: what the bar may use from now on.
    public func learn(
        spoken text: String, read: @Sendable () throws -> Files?,
        write: @Sendable (_ new: Data, _ old: Data?) throws -> Bool
    ) -> Memory? {
        changeSpoken(read: read, write: write) { files, learner in
            learner.learn(text, in: try Memory(files), with: vocabulary)
        }
    }

    /// Takes out of the file of what was spoken what the user wants forgotten. Writes nothing if none of it is there.
    public func forgetSpoken(
        read: @Sendable () throws -> Files?, write: @Sendable (_ new: Data, _ old: Data?) throws -> Bool
    ) -> Memory? {
        changeSpoken(read: read, write: write) { files, _ in
            try Memory.spokenWithoutForgotten(files.spoken, yours: files.yours)
        }
    }

    /// - Parameter change: gets the files as they are now. Nil if the file may stay as it is.
    private func changeSpoken(
        read: () throws -> Files?, write: (_ new: Data, _ old: Data?) throws -> Bool,
        _ change: (Files, inout DictationLearner) throws -> Data?
    ) -> Memory? {
        do {
            for _ in 0..<Self.mostTries {
                guard let files = try read() else { return forget() }
                // Only a text that is in the file was seen.
                var learner = dictations
                guard let data = try change(files, &learner) else { break }
                guard try write(data, files.spoken) else { continue }
                dictations = learner
                memory?.spoken = try MemoryCounts(data)
                break
            }
        } catch is MemoryError {
            return forget()
        } catch {
            // These words are not learned. The text itself is where the user wanted it.
        }
        return memory
    }

    @discardableResult
    private func forget() -> Memory? {
        learner = MemoryLearner()
        dictations = DictationLearner()
        (waiting, wordsSinceSave, hasToForget) = ([], 0, false)
        memory = nil
        return nil
    }
}

extension Memory {
    fileprivate init(_ files: TypedMemory.Files) throws(MemoryError) {
        try self.init(typed: files.typed, spoken: files.spoken, yours: files.yours)
    }
}
