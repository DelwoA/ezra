import ActivityKit
import Foundation

/// What the Live Activity shows. The app and the widget extension both compile this file.
///
/// iOS stores and displays these values, so they must never hold anything the user said.
nonisolated struct SessionAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        /// True while a dictation is recorded or transcribed.
        var isListening: Bool
        var since: Date
        /// When the microphone turns off without another use.
        var endsAt: Date
    }
}
