import Foundation

/// Time that iOS gives a keyboard after it has left the screen, usually some seconds.
nonisolated enum ExtraTime {
    /// Returns what gives it back. Call that once, as soon as the work is done.
    static func take() -> () -> Void {
        let end = DispatchSemaphore(value: 0)
        // iOS runs this on a thread of its own, and the time lasts until it returns.
        ProcessInfo.processInfo.performExpiringActivity(withReason: "dictation") { isOver in
            // A second call says that the time is over, while the first one still waits. Then there is nothing to give back.
            if isOver { end.signal() } else { end.wait() }
        }
        return { end.signal() }
    }
}
