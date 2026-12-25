import Foundation

public struct TranscriptionOptions: Equatable, Sendable {
    /// A Whisper language code such as "en".
    public var language: String
    /// For a look at words that are still being spoken: one short attempt, which the final text replaces. What that
    /// means is up to the engine.
    public var isDraft: Bool

    public init(language: String = "en", isDraft: Bool = false) {
        self.language = language
        self.isDraft = isDraft
    }
}

public struct Transcript: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        /// Seconds from the start of the audio.
        public let start: TimeInterval
        public let end: TimeInterval
        public let text: String

        public init(start: TimeInterval, end: TimeInterval, text: String) {
            self.start = start
            self.end = end
            self.text = text
        }
    }

    public let text: String
    public let segments: [Segment]

    public init(text: String, segments: [Segment] = []) {
        self.text = text
        self.segments = segments
    }
}
