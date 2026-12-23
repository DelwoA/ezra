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
        /// One short line.
        let title: String
        /// What to do next, shown on the listening sheet.
        var detail: String?

        var spoken: String { [title, detail].compactMap(\.self).joined(separator: ". ") }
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

    /// - Parameter canOpenApp: false when the handoff is switched off or iOS refused it.
    func message(appName: String, canOpenApp: Bool) -> Message {
        switch self {
        case .noFullAccess:
            Message(
                title: String(localized: "Full Access is off"),
                detail:
                    String(
                        localized:
                            "Turn on Full Access to dictate: Settings, General, Keyboard, Keyboards, \(appName). Typing works without it."
                    )
            )
        case .noSharedFolder:
            Message(
                title: String(localized: "Dictation unavailable"),
                detail: String(localized: "This build is not signed, so it cannot reach the app."))
        case .dictation(.needsSetup(let setup)):
            Message(title: String(localized: "Finish setup in \(appName)"), detail: Self.setupStep(setup))
        case .dictation(.sessionOff):
            canOpenApp
                ? Message(
                    title: String(localized: "Tap to open \(appName)"),
                    detail: String(localized: "It starts recording. Swipe back and keep speaking."))
                : Message(
                    title: String(localized: "Open \(appName)"),
                    detail: String(localized: "Open \(appName) to start a session, then come back here."))
        case .dictation(.ready): Message(title: String(localized: "Ready"))
        case .dictation(.preparing): Message(title: String(localized: "Starting…"))
        case .dictation(.recording): Message(title: String(localized: "Listening…"))
        case .dictation(.transcribing): Message(title: String(localized: "Transcribing…"))
        case .dictation(.resultWaiting(let mayBeInserted)):
            Message(
                title: String(localized: "Text is ready"),
                detail: mayBeInserted
                    ? String(localized: "It may already be in your text. Check before you insert it.") : nil)
        case .dictation(.hostSilent):
            Message(
                title: String(localized: "\(appName) stopped"),
                detail: String(localized: "Open \(appName) to finish the text, or tap to start again."))
        case .dictation(.failed(let failure)): Self.message(for: failure, appName: appName)
        }
    }

    private static func setupStep(_ setup: StatusRecord.Setup?) -> String {
        switch setup {
        case .needsMicrophone: String(localized: "Allow the microphone there.")
        case .needsModel: String(localized: "Download a speech model there, or wait until it is ready.")
        case .ready, nil: String(localized: "Open it once to set up dictation.")
        }
    }

    private static func message(for failure: StatusRecord.Failure, appName: String) -> Message {
        switch failure {
        case .microphoneDenied:
            Message(
                title: String(localized: "Microphone is off"),
                detail: String(localized: "Allow the microphone for \(appName) in Settings."))
        case .modelMissing:
            Message(
                title: String(localized: "No speech model"),
                detail: String(localized: "Open \(appName) to download one, or to finish preparing it."))
        case .interrupted:
            Message(
                title: String(localized: "Interrupted"),
                detail: String(localized: "A call or another app took the microphone. Tap to try again."))
        case .noSpeech:
            Message(
                title: String(localized: "No speech heard"),
                detail: String(localized: "Tap to try again, closer to the microphone."))
        case .outOfMemory:
            Message(
                title: String(localized: "Not enough memory"),
                detail: String(localized: "Close other apps, or use a smaller model."))
        case .engineFailed:
            Message(
                title: String(localized: "Transcription failed"),
                detail: String(localized: "Tap to try again."))
        case .hostRestarted:
            Message(
                title: String(localized: "\(appName) was closed"),
                detail: String(localized: "It stopped before the text was ready. Tap to try again."))
        }
    }
}
