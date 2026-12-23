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
        /// One short line for the top bar.
        let title: String
        /// What to do next, shown under the microphone.
        var detail: String?

        var spoken: String { [title, detail].compactMap(\.self).joined(separator: ". ") }
    }

    var isInProgress: Bool { if case .dictation(let state) = self { state.isInProgress } else { false } }
    var isFailure: Bool {
        switch self {
        case .dictation(.failed), .dictation(.hostSilent): true
        default: false
        }
    }

    /// - Parameter canOpenApp: false when the handoff is switched off or iOS refused it.
    func message(appName: String, canOpenApp: Bool) -> Message {
        switch self {
        case .noFullAccess:
            Message(
                title: "Full Access is off",
                detail:
                    "Turn on Full Access to dictate: Settings, General, Keyboard, Keyboards, \(appName). Typing with ABC works without it."
            )
        case .noSharedFolder:
            Message(
                title: "Dictation unavailable",
                detail: "This build is not signed, so it cannot reach the app.")
        case .dictation(.needsSetup(let setup)):
            Message(title: "Finish setup in \(appName)", detail: Self.setupStep(setup))
        case .dictation(.sessionOff):
            canOpenApp
                ? Message(
                    title: "Tap to open \(appName)",
                    detail: "It starts recording. Speak, tap Stop, then swipe back.")
                : Message(
                    title: "Open \(appName)",
                    detail: "Open \(appName) to start a session, then come back here.")
        case .dictation(.ready): Message(title: "Ready")
        case .dictation(.preparing): Message(title: "Starting")
        case .dictation(.recording): Message(title: "Recording")
        case .dictation(.transcribing): Message(title: "Transcribing")
        case .dictation(.resultWaiting(let mayBeInserted)):
            Message(
                title: "Text is ready",
                detail: mayBeInserted ? "It may already be in your text. Check before you insert it." : nil)
        case .dictation(.hostSilent):
            Message(
                title: "\(appName) stopped",
                detail: "Open \(appName) to finish the text, or tap to start again.")
        case .dictation(.failed(let failure)): Self.message(for: failure, appName: appName)
        }
    }

    private static func setupStep(_ setup: StatusRecord.Setup?) -> String {
        switch setup {
        case .needsMicrophone: "Allow the microphone there."
        case .needsModel: "Download a speech model there."
        case .ready, nil: "Open it once to set up dictation."
        }
    }

    private static func message(for failure: StatusRecord.Failure, appName: String) -> Message {
        switch failure {
        case .microphoneDenied:
            Message(title: "Microphone is off", detail: "Allow the microphone for \(appName) in Settings.")
        case .modelMissing:
            Message(title: "No speech model", detail: "Download one in \(appName).")
        case .interrupted:
            Message(
                title: "Interrupted", detail: "A call or another app took the microphone. Tap to try again.")
        case .noSpeech:
            Message(title: "No speech heard", detail: "Tap to try again, closer to the microphone.")
        case .outOfMemory:
            Message(title: "Not enough memory", detail: "Close other apps, or use a smaller model.")
        case .engineFailed:
            Message(title: "Transcription failed", detail: "Tap to try again.")
        case .hostRestarted:
            Message(
                title: "\(appName) was closed",
                detail: "It stopped before the text was ready. Tap to try again.")
        }
    }
}
