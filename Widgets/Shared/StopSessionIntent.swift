import ActivityKit
import AppIntents

/// The Stop button of the Live Activity. iOS runs a `LiveActivityIntent` in the app's process, so it reaches the
/// microphone directly.
nonisolated struct StopSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop the microphone"
    static let description = IntentDescription("Turns the microphone off and ends the session.")
    /// It makes no sense outside the Live Activity.
    static let isDiscoverable = false

    /// The app sets this at launch. In the widget extension it stays nil.
    @MainActor static var stop: (() -> Void)?

    func perform() async throws -> some IntentResult {
        await MainActor.run { Self.stop?() }
        // If iOS had to launch the app for this, there is no session, only an activity that was left behind.
        for activity in Activity<SessionAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
