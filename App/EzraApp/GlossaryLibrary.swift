import EzraFormatting
import Foundation
import Observation

/// The user's glossary, loaded once and saved on every change.
@Observable
final class GlossaryLibrary {
    private(set) var entries: [Glossary.Entry] = []
    private(set) var glossary = Glossary.empty
    /// Set when the saved list cannot be read. Editing is off then, so that nothing is overwritten.
    private(set) var isUnreadable = false

    @ObservationIgnored private let store: GlossaryStore

    init(store: GlossaryStore) {
        self.store = store
        load()
    }

    /// iOS can start the app after a restart, before the first unlock, when the file is still closed. Call this
    /// when the app comes to the screen.
    func retryIfUnreadable() {
        if isUnreadable { load() }
    }

    private func load() {
        do {
            let saved = try store.load()
            glossary = try Glossary(entries: saved)
            entries = saved
            isUnreadable = false
        } catch {
            isUnreadable = true
        }
    }

    /// Adds an entry, or changes the one at `index`. Throws and changes nothing if the list would not work.
    func save(_ entry: Glossary.Entry, at index: Int? = nil) throws {
        var next = entries
        if let index { next[index] = entry } else { next.append(entry) }
        try save(next)
    }

    func delete(at offsets: IndexSet) throws {
        try save(entries.enumerated().filter { !offsets.contains($0.offset) }.map(\.element))
    }

    /// In place of the whole list. Throws and changes nothing if it would not work.
    func save(_ next: [Glossary.Entry]) throws {
        glossary = try store.save(next)
        entries = next
    }
}
