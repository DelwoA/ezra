import Foundation

/// The app's side of what was learned: switches it, erases it, and is the only writer of `yours.json`, and of `spoken.txt`
/// if the app writes the dictations. The keyboard's side is `KeyboardMemoryStore`.
///
/// As with the clipboard history, iOS can end the app between any two steps. So the choice is saved first, then the
/// keyboard is told, then the folders follow, and each visit of the app carries out the last choice again.
///
/// Every function that returns a Bool returns false if something is left to do. The app must not say "erased" then.
public struct MemoryHost: Sendable {
    private let folder: MemoryFolder

    public init(directory: URL) { self.init(directory: directory, disk: ProtectedDisk()) }

    init(directory: URL, disk: ProtectedDisk) { folder = MemoryFolder(directory: directory, disk: disk) }

    // MARK: The switches and the erase button

    /// The user moves a switch. Nothing is erased: with all of it off, the keyboard uses nothing and learns nothing, and
    /// finds everything as it was when it is on again.
    ///
    /// - Parameters:
    ///   - saved: the choice until now.
    ///   - save: keeps the new choice in the app's settings.
    ///   - publish: tells the keyboard what is in the settings. Returns false if it cannot know yet.
    public func change(
        _ saved: MemoryOptions, isOn: Bool? = nil, fromTyping: Bool? = nil, fromDictation: Bool? = nil,
        save: (MemoryOptions) throws -> Void, publish: () throws -> Bool
    ) rethrows -> Bool {
        let choice = saved.with(isOn: isOn, fromTyping: fromTyping, fromDictation: fromDictation)
        try save(choice)
        return try carryOut(choice, publish: publish)
    }

    /// The user erases everything that was learned, and also what he has added himself.
    ///
    /// - Parameter isOn: whether it goes on learning. False where the user has just switched it off and wants nothing kept.
    public func erase(
        after saved: MemoryOptions, isOn: Bool, now: Date, save: (MemoryOptions) throws -> Void,
        publish: () throws -> Bool
    ) rethrows -> Bool {
        let choice = MemoryOptions(after: saved, isOn: isOn, now: now)
        try save(choice)
        return try carryOut(choice, publish: publish)
    }

    /// The app comes to the screen. Call this before anything else publishes, and never before the first unlock: iOS then
    /// answers as if the user had not chosen anything.
    ///
    /// Where nobody has chosen, learning is on. It goes on with a folder that is there, so lost settings erase nothing.
    ///
    /// - Parameters:
    ///   - saved: the choice in the app's settings. Nil if there is none.
    ///   - published: what the keyboard was told last. If the iPhone went off before iOS had written the settings, this
    ///     is the newer one, so the newer one of the two counts. If neither is newer, the settings count.
    public func visit(
        saved: MemoryOptions?, published: MemoryOptions?, now: Date, save: (MemoryOptions) throws -> Void,
        publish: () throws -> Bool
    ) rethrows -> Bool {
        let newest = [saved, published].compactMap(\.self).max { $0.isOlder(than: $1) }
        let folder = newestFolder
        var choice = newest ?? MemoryOptions(generation: folder ?? Stamp(now))
        // Only the app makes a folder, so a later one proves that both choices are out of date. Without this, a visit
        // would delete all that was learned since.
        if let folder, folder > choice.generation { choice = choice.with(generation: folder) }
        if choice != saved { try save(choice) }
        return try carryOut(choice, publish: publish)
    }

    private var newestFolder: Stamp? {
        ((try? folder.disk.names(in: folder.directory)) ?? []).compactMap { Stamp(name: $0) }.max()
    }

    /// The keyboard is told first, so that it stops to use what is about to go. While there is no folder, it learns
    /// nothing.
    ///
    /// A step that fails does not stop the next one: without room for a new file, the old folder can still go, and a
    /// keyboard that has not heard of it then finds nothing.
    private func carryOut(_ choice: MemoryOptions, publish: () throws -> Bool) rethrows -> Bool {
        let isPublished = try publish()
        let isMade: Void? = try? make(choice.generation)
        let isDeleted: Void? = try? deleteRetired(but: choice.generation)
        return isPublished && isMade != nil && isDeleted != nil
    }

    /// Marks both folders as left out of backups, each time.
    private func make(_ generation: Stamp) throws {
        try folder.disk.makeFolder(folder.directory)
        try folder.disk.makeFolder(folder.folder(generation), withParents: false)
    }

    /// Only the app makes these folders, so whatever is not the current one is over.
    private func deleteRetired(but generation: Stamp) throws {
        try folder.disk.names(in: folder.directory).filter { $0 != generation.name }.attemptEach { name in
            let old = folder.directory.appending(path: name)
            if name.hasPrefix(".") {
                try folder.disk.delete(old)
            } else {
                // From the first step on, no keyboard can save into it.
                try folder.disk.hideAndDelete(old, in: folder.directory)
            }
        }
    }

    // MARK: The files

    /// Nil if there is no folder yet: the next visit makes it.
    public func read(_ generation: Stamp) throws -> MemoryFiles? { try folder.read(generation) }

    /// Writes what the user has changed on the page. The keyboard reads it at once, also while it is on the screen.
    ///
    /// Here and below, `saved` is saved again with a higher `revision`. So read it right before the call and never before
    /// an `await`: an old value would turn learning on again after the user has turned it off.
    ///
    /// Throws if the file could not be written, and then nothing has changed. Also throws what `save` and `publish` throw,
    /// and then the file is there. Returns false if only the keyboard could not
    /// be told: it then reads the file when it next appears.
    public func write(
        yours: Data, after saved: MemoryOptions, save: (MemoryOptions) throws -> Void,
        publish: () throws -> Bool
    ) throws -> Bool {
        try write(yours, to: .yours, after: saved, save: save, publish: publish)
    }

    /// The same for what a dictation has added.
    public func write(
        spoken: Data, after saved: MemoryOptions, save: (MemoryOptions) throws -> Void,
        publish: () throws -> Bool
    ) throws -> Bool {
        try write(spoken, to: .spoken, after: saved, save: save, publish: publish)
    }

    /// Takes out of `spoken.txt` what the user wants forgotten. The keyboard does the same with its own file.
    ///
    /// Call it once a Forget can no longer be taken back, and at each launch and each visit, because the app can end before
    /// that. Twice changes nothing, and where nothing has to go, nothing is written and the keyboard hears nothing.
    ///
    /// If it throws, call it again later. Either the files cannot be read or written now, and then nothing has changed. Or
    /// only `save` or `publish` has failed, and then the file is clean, and the keyboard reads it when it next appears.
    ///
    /// Also deletes what the app has left if iOS ended it in the middle of a save.
    ///
    /// - Parameter clean: gets both files as they are on the disk. Returns what `spoken.txt` has to hold instead, or nil if
    ///   nothing in it has to go. This is `Memory.spokenWithoutForgotten`, which this package cannot see.
    /// - Returns: false if only the keyboard could not be told.
    public func removeForgotten(
        after saved: MemoryOptions, now: Date = .now, save: (MemoryOptions) throws -> Void,
        publish: () throws -> Bool,
        clean: (_ spoken: Data?, _ yours: Data?) throws -> Data?
    ) throws -> Bool {
        folder.deleteUnfinished([.spoken, .yours], in: saved.generation, now: now)
        guard let files = try read(saved.generation), let spoken = try clean(files.spoken, files.yours) else {
            return true
        }
        return try write(spoken: spoken, after: saved, save: save, publish: publish)
    }

    private func write(
        _ data: Data, to file: MemoryFolder.File, after saved: MemoryOptions,
        save: (MemoryOptions) throws -> Void, publish: () throws -> Bool
    ) throws -> Bool {
        try folder.save(data, as: file, in: saved.generation)
        try save(saved.withNewFile)
        return try publish()
    }
}
