import Foundation
import Synchronization

/// Waits for iOS to say that the microphone was taken away. One event can bring several notices, and only the first of
/// them counts.
final class InterruptionNotices: NSObject, Sendable {
    struct Notice {
        let name: Notification.Name
        /// Nil for a notice from anywhere.
        var object: AnyObject?
        /// A notice of the same name can say that the interruption is over.
        var isInterruption: @Sendable (Notification) -> Bool = { _ in true }
    }

    private let center: NotificationCenter
    private let isInterruption: [Notification.Name: @Sendable (Notification) -> Bool]
    private let onInterruption: @Sendable () -> Void
    private let isOver = Mutex(false)

    init(
        _ notices: [Notice], in center: NotificationCenter = .default,
        onInterruption: @escaping @Sendable () -> Void
    ) {
        self.center = center
        isInterruption = Dictionary(uniqueKeysWithValues: notices.map { ($0.name, $0.isInterruption) })
        self.onInterruption = onInterruption
        super.init()
        for notice in notices {
            center.addObserver(self, selector: #selector(receive), name: notice.name, object: notice.object)
        }
    }

    @objc private func receive(_ notification: Notification) {
        guard isInterruption[notification.name]?(notification) == true, stop() else { return }
        // On another queue, because this can be a thread that has to be free to stop the microphone.
        DispatchQueue.global().async(execute: onInterruption)
    }

    /// Returns false if it was over already, by this or by a notice.
    @discardableResult func stop() -> Bool {
        let isFirst = isOver.withLock { isOver in
            defer { isOver = true }
            return !isOver
        }
        if isFirst { center.removeObserver(self) }
        return isFirst
    }
}
