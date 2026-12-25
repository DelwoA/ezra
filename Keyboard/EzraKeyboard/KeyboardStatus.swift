import EzraIPC
import Foundation

/// Why the keyboard can or cannot dictate, and what it says about that.
enum KeyboardStatus: Equatable {
    /// iOS keeps the shared folder closed until the user turns on Full Access.
    case noFullAccess
    /// This build has no shared folder, as in an unsigned build.
    case noSharedFolder
    case dictation(DictationClient.State)

    struct Message: Equatable {
        /// Fits between the button on the left and the microphone.
        let title: String
        /// What to do next. There is only room to say it, not to show it.
        var advice: String?
        var tone = TopBar.Tone.warning
        /// Where in the app the user can solve it.
        var page: AppPage?

        var spoken: String { [title, advice].compactMap(\.self).joined(separator: ". ") }
    }

    /// Nil without a connection to the app.
    var state: DictationClient.State? { if case .dictation(let state) = self { state } else { nil } }
    var isInProgress: Bool { state?.isInProgress ?? false }
    var isFailure: Bool {
        switch self {
        case .dictation(.failed), .dictation(.hostSilent): true
        default: false
        }
    }

    static var limitReached: Message {
        let limit = Duration.seconds(DictationLimit.duration)
            .formatted(.units(allowed: [.minutes], width: .abbreviated))
        return Message(
            title: String(localized: "\(limit) limit, text inserted"),
            advice: String(localized: "Tap the microphone to go on."))
    }

    /// Names no cause, because iOS does not always tell it.
    static var stoppedEarly: Message {
        Message(
            title: String(localized: "Recording stopped early"),
            advice: String(
                localized: "What you said before that is in your text. Tap the microphone to go on."))
    }

    /// - Parameters:
    ///   - canOpenApp: false when the handoff is switched off or iOS refused it.
    ///   - isGettingReady: iOS still prepares the model, which takes up to a minute.
    func message(appName: String, canOpenApp: Bool, isGettingReady: Bool = false) -> Message {
        if isGettingReady, self == .dictation(.transcribing) {
            return Message(title: String(localized: "Getting ready, your text follows"), tone: .neutral)
        }
        var message = text(appName: appName, canOpenApp: canOpenApp)
        message.page = state?.page
        return message
    }

    private func text(appName: String, canOpenApp: Bool) -> Message {
        switch self {
        case .noFullAccess:
            Message(
                title: String(localized: "Enable Full Access in Settings"),
                advice: String(
                    localized:
                        "Dictation needs it: Settings, General, Keyboard, Keyboards, \(appName). Typing works without it."
                ))
        case .noSharedFolder:
            Message(
                title: String(localized: "Dictation unavailable in this build"),
                advice: String(localized: "It is not signed, so it cannot reach the app."))
        case .dictation(.needsSetup(let setup)): Self.message(for: setup, appName: appName)
        case .dictation(.sessionOff):
            canOpenApp
                ? Message(
                    title: String(localized: "Tap to open \(appName)"),
                    advice: String(localized: "It starts recording. Swipe back and keep speaking."))
                : Message(
                    title: String(localized: "Open \(appName) to arm the mic"),
                    advice: String(localized: "Start a session there, then come back here."))
        case .dictation(.ready): Message(title: String(localized: "Ready"), tone: .neutral)
        case .dictation(.preparing): Message(title: String(localized: "One moment…"), tone: .neutral)
        case .dictation(.recording): Message(title: String(localized: "Listening…"), tone: .neutral)
        // Its sheet and the line above the keys say more. This is only for VoiceOver on the microphone.
        case .dictation(.stopped), .dictation(.soundWaiting):
            Message(title: String(localized: "Recording stopped"), tone: .neutral)
        case .dictation(.transcribing): Message(title: String(localized: "Transcribing…"), tone: .neutral)
        case .dictation(.resultWaiting(let mayBeInserted)):
            Message(
                title: String(localized: "Text is ready"),
                advice: mayBeInserted
                    ? String(localized: "It may already be in your text. Check before you insert it.") : nil,
                tone: .neutral)
        case .dictation(.hostSilent):
            Message(
                title: String(localized: "Session ended, tap the mic"),
                advice: String(localized: "Open \(appName) to finish the text, or tap to start again."))
        case .dictation(.failed(let failure)): Self.message(for: failure, appName: appName)
        }
    }

    private static func message(for setup: StatusRecord.Setup?, appName: String) -> Message {
        switch setup {
        case .needsMicrophone:
            Message(title: String(localized: "Allow the microphone in \(appName)"))
        case .needsModel:
            Message(
                title: String(localized: "Model not ready, open \(appName)"),
                advice: String(localized: "Download a speech model there, or wait until it is ready."))
        case .ready, nil:
            Message(title: String(localized: "Finish setup in \(appName)"))
        }
    }

    /// Why there is no microphone, in one sentence.
    static func reason(for failure: StatusRecord.Failure, appName: String) -> String {
        switch failure {
        case .microphoneDenied:
            String(localized: "\(appName) may not use the microphone. Allow it in Settings, \(appName).")
        case .microphoneInUse: String(localized: "The microphone is in use, for example by a call.")
        case .microphoneBlocked:
            String(localized: "Lockdown Mode does not let a keyboard use the microphone.")
        default: String(localized: "The microphone did not start.")
        }
    }

    private static func message(for failure: StatusRecord.Failure, appName: String) -> Message {
        switch failure {
        case .microphoneInUse, .microphoneBlocked, .microphoneSilent:
            Message(
                title: String(localized: "No microphone, tap to try again"),
                advice: reason(for: failure, appName: appName))
        case .microphoneDenied:
            Message(
                title: String(localized: "Allow the microphone in Settings"),
                advice: String(localized: "Open Settings and allow it for \(appName)."), tone: .error)
        case .modelMissing:
            Message(
                title: String(localized: "Model not ready, open \(appName)"),
                advice: String(localized: "Download a speech model there, or wait until it is ready."))
        case .interrupted:
            Message(
                title: String(localized: "Interrupted, tap to try again"),
                advice: String(localized: "A call or another app took the microphone."))
        case .noSpeech:
            Message(
                title: String(localized: "No speech heard"),
                advice: String(localized: "Tap to try again, closer to the microphone."), tone: .neutral)
        case .outOfMemory:
            Message(
                title: String(localized: "Not enough memory"),
                advice: String(localized: "Close other apps, or use a smaller model."), tone: .error)
        case .engineFailed:
            Message(
                title: String(localized: "Transcription failed"),
                advice: String(localized: "Tap to try again."), tone: .error)
        case .hostRestarted:
            Message(
                title: String(localized: "Session ended, tap the mic"),
                advice: String(localized: "\(appName) was closed before the text was ready."))
        }
    }
}
