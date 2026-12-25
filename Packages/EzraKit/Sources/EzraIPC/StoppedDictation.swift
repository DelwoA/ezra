import Foundation

/// What the files say about a dictation that has stopped by itself, or whose recording or text waits. `StoppedSheet`
/// decides what the user sees of it.
public struct StoppedDictation: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// The app writes the text.
        case writing
        /// There is sound, and nobody writes its text yet.
        case recording(WayToText)
        /// Nothing is left but the last words.
        case lost
        /// `mayBeInserted` is true if a keyboard stopped in the middle of inserting it.
        case text(mayBeInserted: Bool)
    }

    public enum WayToText: Equatable, Sendable {
        /// The app answers, and only its microphone gives nothing.
        case ask
        case openApp
        /// iOS or the settings of this build do not let the keyboard open the app.
        case onlyByHand
        /// The keyboard writes the text by itself as soon as the app has a speech model.
        case needsModel
    }

    public enum Saved: Equatable, Sendable {
        case everything
        /// Nil if nobody knows how much.
        case beginning(Beginning?)
        /// The app may have the sound only in its memory. So nothing here may promise that it is saved.
        case unknown
    }

    /// In seconds.
    public struct Beginning: Equatable, Sendable {
        public var saved: TimeInterval
        public var missing: TimeInterval

        public init(saved: TimeInterval, missing: TimeInterval) {
            self.saved = saved
            self.missing = missing
        }
    }

    /// What stands for it in the bar above the keys.
    public enum BarLine: Equatable, Sendable {
        case writing
        case recordingSaved
        /// It is not known to be saved.
        case getText
        case insert
    }

    public var requestId: UUID
    public var stage: Stage
    public var saved: Saved
    /// Of everything that was recorded, in seconds. Nil if the files do not say it.
    public var length: TimeInterval?
    /// The user has said "Later".
    public var isPutAside: Bool
    /// No tap has asked for the text: the recording ended while the user was still speaking.
    public var isUnasked: Bool

    public init(
        requestId: UUID, stage: Stage, saved: Saved = .everything, length: TimeInterval? = nil,
        isPutAside: Bool = false, isUnasked: Bool = true
    ) {
        self.requestId = requestId
        self.stage = stage
        self.saved = saved
        self.length = length
        self.isPutAside = isPutAside
        self.isUnasked = isUnasked
    }

    public var barLine: BarLine? {
        switch stage {
        case .writing: .writing
        case .recording: saved == .unknown ? .getText : .recordingSaved
        case .text: .insert
        case .lost: nil
        }
    }
}
