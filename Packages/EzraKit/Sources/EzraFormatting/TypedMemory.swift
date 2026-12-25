import Foundation

/// What was learned, for the keyboard: it adds what was typed at once, and saves it now and then. One for each process.
///
/// It never sees a file. The keyboard reads and writes them, and all of it runs away from the main thread.
public actor TypedMemory {
    public typealias Files = (typed: Data?, spoken: Data?, yours: Data?)

    /// So many words are lost at most if iOS ends the keyboard.
    private static let wordsToSave = 50
    /// If nothing can be saved, the oldest go.
    static let mostWaiting = 200

    private let vocabulary: Vocabulary
    private var learner = MemoryLearner()
    /// Nil if nothing may be used, or nothing can be read.
    private var memory: Memory?
    private var folder: String?
    /// What the words since the last save have changed, each for itself.
    private var waiting: [[MemoryCounts.Change]] = []

    public init(vocabulary: Vocabulary) { self.vocabulary = vocabulary }

    public var isSaveDue: Bool { waiting.count >= Self.wordsToSave }

    /// Reads the files. Call it when the keyboard appears and when the app has changed something.
    ///
    /// - Parameters:
    ///   - newFolder: the folder of the files. Another one means that the user has erased everything, so nothing goes from
    ///     the old into the new one. Nil if nothing may be used.
    ///   - read: nil if there is no such folder. Throws if it cannot be read now, for example while the iPhone is locked.
    /// - Returns: what the bar may use from now on.
    public func open(_ newFolder: String?, read: @Sendable () throws -> Files?) -> Memory? {
        if newFolder != folder {
            forget()
            folder = newFolder
        }
        guard folder != nil else { return nil }
        do {
            guard let files = try read() else { return forget() }
            var new = try Memory(files)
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
        waiting = waiting.suffix(Self.mostWaiting)
        memory = new
        return new
    }

    /// Adds what waits to the file as it is now, because another keyboard may have written it since.
    ///
    /// - Parameter write: replaces the file in one step.
    /// - Returns: what the bar may use from now on.
    public func save(read: @Sendable () throws -> Files?, write: @Sendable (Data) throws -> Void) -> Memory? {
        guard memory != nil, !waiting.isEmpty else { return memory }
        do {
            guard let files = try read() else { return forget() }
            let old = try Memory(files)
            var new = old
            for change in waiting.joined() { new.typed.apply(change) }
            try write(new.typed.saved(after: old.typed, yours: old.yours, vocabulary: vocabulary))
            waiting = []
            memory = new
        } catch is MemoryError {
            return forget()
        } catch {
            // It waits for the next time.
        }
        return memory
    }

    @discardableResult
    private func forget() -> Memory? {
        learner = MemoryLearner()
        waiting = []
        memory = nil
        return nil
    }
}

extension Memory {
    fileprivate init(_ files: TypedMemory.Files) throws(MemoryError) {
        try self.init(typed: files.typed, spoken: files.spoken, yours: files.yours)
    }
}
