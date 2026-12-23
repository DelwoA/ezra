/// What fills the keyboard: the keys, or the listening sheet in front of them.
public struct KeyboardPanel: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case keys
        /// A dictation is starting, running or being transcribed.
        case listening
        /// Says why there is no dictation, and what to do about it.
        case notice
    }

    /// A keyboard always opens with its keys.
    public private(set) var content = Content.keys

    public init() {}

    /// Call after every change of the dictation's state. Nil means that the keyboard cannot dictate at all.
    public mutating func follow(_ state: DictationClient.State?) {
        switch state {
        case .preparing, .recording, .transcribing:
            content = .listening
        case .failed, .hostSilent:
            // The user was watching, so the reason belongs here. Later, one line above the keys is enough.
            if content == .listening { content = .notice }
        case .ready, .resultWaiting:
            content = .keys
        case .needsSetup, .sessionOff, nil:
            if content == .listening { content = .keys }
        }
    }

    /// The microphone key cannot start a dictation now.
    public mutating func explain() {
        content = .notice
    }

    public mutating func close() {
        content = .keys
    }
}
