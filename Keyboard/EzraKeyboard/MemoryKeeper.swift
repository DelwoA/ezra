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
    ///   and what was read before stays in use.
    func follow(_ newOptions: MemoryOptions?, mayWrite: Bool) {
        self.mayWrite = mayWrite
        guard let newOptions, newOptions != options else { return }
        options = newOptions
        let folder = newOptions.isOn ? newOptions.generation : nil
        let read = reading(folder)
        inTurn({ await $0.open(folder?.name, read: read) }, then: { [weak self] in self?.onOpen?() })
    }

    func learn(_ words: TypedWords) {
        guard !words.isEmpty, mayWrite, let options, options.learnsFromTyping else { return }
        let (read, write) = (reading(options.generation), writing(options.generation))
        inTurn {
            let learned = await $0.learn(words)
            return await $0.isSaveDue ? await $0.save(read: read, write: write) : learned
        }
    }

    /// The keyboard goes. iOS may end it at any time from here on.
    func disappear() {
        defer { options = nil }
        guard mayWrite, let options, options.isOn else { return }
        let (read, write) = (reading(options.generation), writing(options.generation))
        inTurn { await $0.save(read: read, write: write) }
    }

    private func reading(_ generation: Stamp?) -> @Sendable () throws -> TypedMemory.Files? {
        let store = store
        return {
            guard let generation else { return nil }
            return try store.read(generation).map { ($0.typed, $0.spoken, $0.yours) }
        }
    }

    private func writing(_ generation: Stamp) -> @Sendable (Data) throws -> Void {
        let store = store
        return { try store.write(typed: $0, in: generation) }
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
