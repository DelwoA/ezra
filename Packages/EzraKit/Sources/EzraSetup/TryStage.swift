/// What the page where the user first dictates has to say.
public enum TryStage: Equatable, Sendable {
    /// Which keyboard is under the test field.
    public enum Keyboard: Equatable, Sendable {
        case none
        case other
        case own
    }

    public enum Dictation: Equatable, Sendable {
        case idle
        case recording
        case transcribing
    }

    case tapField
    case chooseKeyboard
    case fullAccessOff
    case microphoneOff
    case modelNotReady
    case speak
    case listening
    case transcribing
    case worked

    public init(keyboard: Keyboard, dictation: Dictation, hasDictated: Bool, facts: SetupFacts) {
        if hasDictated {
            self = .worked
        } else if dictation == .recording {
            self = .listening
        } else if dictation == .transcribing {
            self = .transcribing
        } else if facts.keyboard.fullAccess == .off {
            // Said even without a keyboard on screen, so that it stays after the user hides it.
            self = .fullAccessOff
        } else {
            switch keyboard {
            case .none: self = .tapField
            case .other: self = .chooseKeyboard
            case .own:
                self =
                    facts.microphone != .allowed
                    ? .microphoneOff : facts.model != .ready ? .modelNotReady : .speak
            }
        }
    }
}
