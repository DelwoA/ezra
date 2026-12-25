import EzraFormatting
import EzraIPC
import Foundation

/// Brings what was learned to the words above the keys, and what the keys have typed into its file. What is learned is
/// decided in `TypedText` and `TypedMemory`; this says when, and holds nothing of it. No file is touched on the main
/// thread.
final class MemoryKeeper {
    /// What the bar may use from now on.
    var onMemory: ((Memory?) -> Void)?
    /// The files were read, so the words on screen may be old.
    var onOpen: (() -> Void)?

    private let store: KeyboardMemoryStore
    private let memory: TypedMemory
    /// Without Full Access the keyboard can only read.
    private var mayWrite = false
    /// What the app has said since the keyboard appeared.
    private var options: MemoryOptions?
    /// Each step waits for the one before it.
    private var last: Task<Void, Never>?

    init(store: KeyboardMemoryStore, vocabulary: Vocabulary) {
        self.store = store
        memory = TypedMemory(vocabulary: vocabulary)
    }

    /// Reads the files when the keyboard has appeared, and when the app has changed something.
    ///
    /// - Parameter newOptions: nil if the app has said nothing, or if it cannot be read now. Then nothing new is learned,
    ///   and what is in use stays.
    func follow(_ newOptions: MemoryOptions?, mayWrite: Bool) {
        self.mayWrite = mayWrite
        guard let newOptions, newOptions != options else { return }
        options = newOptions
        let folder = newOptions.generation
        let (store, read, write) = (store, reading(folder), writing(folder))
        let readClean = { @Sendable in
            if mayWrite { store.deleteUnfinished(in: folder, now: .now) }
            return try read()
        }
        inTurn({ await $0.open(folder.name, isUsed: newOptions.isOn, read: readClean) }, then: onOpen)
        // Whatever the switches say, a word that the user wants forgotten goes. The bar does not wait for it.
        guard mayWrite else { return }
        inTurn { await $0.saveIfDue(read: read, write: write) }
        guard store.ownsSpoken else { return }
        let writeSpoken = writingSpoken(folder)
        inTurn { await $0.forgetSpoken(read: read, write: writeSpoken) }
    }

    func learn(_ words: TypedWords) {
        guard !words.isEmpty, mayWrite, let options, options.learnsFromTyping else { return }
        let (read, write) = (reading(options.generation), writing(options.generation))
        inTurn {
            _ = await $0.learn(words)
            return await $0.saveIfDue(read: read, write: write)
        }
    }

    /// The text of a dictation that the keyboard has written and inserted, once its file is deleted.
    func learn(dictation text: String) {
        guard mayWrite, store.ownsSpoken, let options, options.learnsFromDictation else { return }
        let (read, write) = (reading(options.generation), writingSpoken(options.generation))
        inTurn { await $0.learn(spoken: text, read: read, write: write) }
    }

    /// The keyboard goes. iOS may end it at any time from here on. The bar keeps nothing, because the user can erase
    /// everything before it is seen again.
    func disappear() {
        defer { options = nil }
        guard mayWrite, let options else { return inTurn { _ in nil } }
        let (read, write) = (reading(options.generation), writing(options.generation))
        inTurn {
            _ = await $0.save(read: read, write: write)
            return nil
        }
    }

    private func reading(_ generation: Stamp) -> @Sendable () throws -> TypedMemory.Files? {
        let store = store
        return { try store.read(generation).map { ($0.typed, $0.spoken, $0.yours) } }
    }

    private func writing(_ generation: Stamp) -> @Sendable (Data, Data?) throws -> Bool {
        let store = store
        return { try store.write(typed: $0, replacing: $1, in: generation) }
    }

    private func writingSpoken(_ generation: Stamp) -> @Sendable (Data, Data?) throws -> Bool {
        let store = store
        return { try store.write(spoken: $0, replacing: $1, in: generation) }
    }

    private func inTurn(
        _ step: @escaping @Sendable (TypedMemory) async -> Memory?, then: (() -> Void)? = nil
    ) {
        let (memory, before) = (memory, last)
        last = Task { [weak self] in
            await before?.value
            let known = await step(memory)
            self?.onMemory?(known)
            then?()
        }
    }
}
