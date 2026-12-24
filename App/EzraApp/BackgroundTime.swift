import UIKit

/// Asks iOS for a few more seconds when the app leaves the screen.
final class BackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    /// - Parameter name: shown only in the debugger.
    init(_ name: String) {
        // iOS ends the app if this is still open when the time is up. Giving it back only pauses the app, and
        // the work goes on when the user returns.
        task = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
