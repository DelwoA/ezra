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

    func read() -> PasteboardReading {
        let pasteboard = UIPasteboard.general
        let start = ContinuousClock.now
        // Asks for one of the two only. After a no, a second try could make iOS ask again.
        let text =
            pasteboard.hasStrings ? pasteboard.strings?.first : pasteboard.urls?.first?.absoluteString
        let time = start.duration(to: .now)
        return PasteboardReading(change: pasteboard.changeCount, text: text, seconds: time / .seconds(1))
    }
}
