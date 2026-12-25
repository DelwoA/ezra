import EzraIPC
import UIKit

/// iOS's clipboard. This is the only file in the keyboard that may touch it, and only `ClipboardKeeper` uses it.
///
/// It has a thread of its own: a read can make iOS ask the user, and then the thread waits for the answer. On the main
/// thread the keys would wait too, and on one that Swift shares, everything else.
actor Pasteboard: PasteboardSource {
    private let queue = DispatchSerialQueue(label: "pasteboard", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func facts(unlike known: PasteboardFacts?) -> PasteboardFacts? {
        let pasteboard = UIPasteboard.general
        let (change, itemCount) = (pasteboard.changeCount, pasteboard.numberOfItems)
        guard change != known?.change || itemCount != known?.itemCount else { return nil }
        return PasteboardFacts(
            change: change, itemCount: itemCount,
            types: (pasteboard.types(forItemSet: nil) ?? []).flatMap(\.self), hasText: pasteboard.hasStrings,
            hasLink: pasteboard.hasURLs)
    }

    func read() async -> PasteboardReading {
        let pasteboard = UIPasteboard.general
        let start = ContinuousClock.now
        func reading(_ content: PasteboardReading.Content?, at end: ContinuousClock.Instant)
            -> PasteboardReading
        {
            PasteboardReading(
                change: pasteboard.changeCount, content: content,
                seconds: start.duration(to: end) / .seconds(1))
        }
        let types = (pasteboard.types(forItemSet: nil) ?? []).flatMap(\.self)
        let hasPicture = !ClipboardPicture.Format.known(in: types).isEmpty
        /// When iOS had given the first thing. A question can only come before that.
        var end: ContinuousClock.Instant?
        var text: String?
        if pasteboard.hasStrings || !hasPicture {
            // Asks for one of the two only. After a no, a second try could make iOS ask again.
            text = pasteboard.hasStrings ? pasteboard.strings?.first : pasteboard.urls?.first?.absoluteString
            let now = ContinuousClock.now
            guard let text, hasPicture, !ClipboardPicture.isOutweighed(by: text) else {
                return reading(text.map { .text($0) }, at: now)
            }
            end = now
        }
        let picture = await firstPicture()
        /// Not after a no, because iOS could ask again.
        var address: String? { picture.content == nil ? nil : pasteboard.urls?.first?.absoluteString }
        return reading(.choose(picture.content, or: text ?? address), at: end ?? picture.end)
    }

    /// Of several pictures in one copy, only the first.
    private func firstPicture() async -> (content: PasteboardReading.Content?, end: ContinuousClock.Instant) {
        var end: ContinuousClock.Instant?
        var content: PasteboardReading.Content?
        for provider in UIPasteboard.general.itemProviders {
            // An app can offer the same picture in several formats, and only one of them may be small enough.
            for format in ClipboardPicture.Format.known(in: provider.registeredTypeIdentifiers) {
                let found = await load(provider, as: format)
                end = end ?? found.end
                guard let next = found.content else { return (content, end ?? .now) }
                content = next
                if case .picture = next { return (next, end ?? .now) }
            }
            if content != nil { break }
        }
        return (content, end ?? .now)
    }

    /// iOS writes the picture into a file, so that it is never in the keyboard's memory as a whole.
    private func load(_ provider: NSItemProvider, as format: ClipboardPicture.Format) async -> (
        content: PasteboardReading.Content?, end: ContinuousClock.Instant
    ) {
        await withCheckedContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: format.rawValue) { @Sendable file, _ in
                let end = ContinuousClock.now
                let content = file.flatMap { ClipboardThumbnail.read($0, as: format) }
                continuation.resume(returning: (content, end))
            }
        }
    }

    func put(_ picture: ClipboardPicture) -> Int {
        let pasteboard = UIPasteboard.general
        // The other devices of the user do not need it. The mark needs a value, and nobody reads it.
        pasteboard.setItems(
            [[picture.format.rawValue: picture.original, PasteboardFacts.ownMark: Data([1])]],
            options: [.localOnly: true])
        return pasteboard.changeCount
    }
}
