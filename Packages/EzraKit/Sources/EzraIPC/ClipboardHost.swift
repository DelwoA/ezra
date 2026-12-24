import Foundation

/// The app's side of the clipboard history: switches it on and off, and erases it. The keyboard's side is
/// `ClipboardClient`.
///
/// Each step can fail, and iOS can end the app between any two of them. So the choice is saved first, and each time
/// the app comes to the screen, it carries out the last choice again.
///
/// Both functions return false if something is left to do. The app must not say "erased" then.
public struct ClipboardHost: Sendable {
    private let eraser: ClipboardEraser

    public init(directory: URL) {
        self.init(directory: directory, disk: ClipboardDisk())
    }

    init(directory: URL, disk: ClipboardDisk) {
        eraser = ClipboardEraser(directory: directory, disk: disk)
    }

    /// The user switches the history on or off, or clears it, which is the same as switching it on once more. What
    /// was kept until now is erased in each case.
    ///
    /// - Parameters:
    ///   - saved: the choice until now.
    ///   - isClearAll: whether it is that and not the switch. What is on iOS's clipboard then does not join by itself.
    ///     After the switch the last copy may, as the page says, unless an earlier Clear all covers it.
    ///   - save: keeps the new choice in the app's settings.
    ///   - publish: tells the keyboard what is in the settings. Returns false if it cannot know yet.
    public func change(
        isOn: Bool, after saved: ClipboardOptions?, isClearAll: Bool = false, now: Date,
        save: (ClipboardOptions) throws -> Void, publish: () throws -> Bool
    ) rethrows -> Bool {
        let choice = ClipboardOptions(isOn: isOn, after: saved, isClearAll: isClearAll, now: now)
        try save(choice)
        return try carryOut(choice, now: now, publish: publish)
    }

    /// The user chooses how the copies look or how long they stay. Nothing is erased but what is over its time now.
    ///
    /// - Parameter saved: the choice until now. The other parameters are those of the function above.
    public func change(
        _ saved: ClipboardOptions, layout: ClipboardOptions.Layout? = nil,
        lifetime: ClipboardOptions.Lifetime? = nil, now: Date, save: (ClipboardOptions) throws -> Void,
        publish: () throws -> Bool
    ) rethrows -> Bool {
        let choice = saved.with(layout: layout, lifetime: lifetime)
        try save(choice)
        return try carryOut(choice, now: now, publish: publish)
    }

    /// The app comes to the screen, or the user taps "Try again". Call this before anything else publishes.
    ///
    /// iOS writes the app's settings to the disk some time after the app has set them. If the iPhone goes off in
    /// between, `published` is the newer choice, so the newer one of the two counts.
    ///
    /// - Parameters:
    ///   - saved: the choice in the app's settings. Nil if the user has not chosen or the settings are lost.
    ///   - published: what the keyboard was told last.
    public func visit(
        saved: ClipboardOptions?, published: ClipboardOptions?, now: Date,
        save: (ClipboardOptions) throws -> Void, publish: () throws -> Bool
    ) rethrows -> Bool {
        let choice = [saved, published].compactMap { $0 }.max { $0.isOlder(than: $1) }
        if let choice, choice != saved { try save(choice) }
        return try carryOut(choice, now: now, publish: publish)
    }

    /// The keyboard is told first. It can then erase the rest if this process ends here. The other way round, it
    /// would lose the history that is on, and nobody would have told it why.
    private func carryOut(
        _ choice: ClipboardOptions?, now: Date, publish: () throws -> Bool
    ) rethrows -> Bool {
        let isPublished = try publish()
        let isSwept = eraser.sweep(lifetime: choice?.lifetime ?? .longest, now: now).isComplete
        guard let choice else { return isSwept }
        do { try eraser.erase(retiredBy: choice) } catch { return false }
        return isPublished && isSwept
    }
}
