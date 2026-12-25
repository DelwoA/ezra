import EzraAudio
import EzraDictation
import EzraIPC
import EzraInference
import Foundation

/// Says what went wrong and what to do next.
enum UserMessage {
    /// The same errors, as the keyboard hears about them.
    static func failure(for error: any Error) -> StatusRecord.Failure {
        switch error {
        case AudioError.interrupted, AudioError.microphoneUnavailable, AudioError.unsupportedFormat:
            .interrupted
        case DictationError.noSpeech: .noSpeech
        case SpeechEngineError.notPrepared: .modelMissing
        case ModelLoadError.notEnoughMemory: .outOfMemory
        default: .engineFailed
        }
    }

    /// The recording is saved, and its text cannot be.
    static var noRoomForText: String {
        String(localized: "The iPhone is full. Free up some space, then get the text.")
    }

    static func text(for error: any Error) -> String {
        switch error {
        case AudioError.interrupted:
            String(localized: "The recording was interrupted by a call or another app. Try again.")
        case AudioError.microphoneUnavailable, AudioError.unsupportedFormat:
            String(localized: "The microphone is not available. Close other apps that use it and try again.")
        case DictationError.noSpeech:
            String(localized: "No speech was heard. Try again closer to the microphone.")
        case SpeechEngineError.notPrepared:
            String(localized: "The model is not ready. Choose one in Models, or wait until it is prepared.")
        case ModelLoadError.notEnoughMemory:
            String(
                localized:
                    "There is not enough free memory for this model. Close other apps or use a smaller model."
            )
        case ModelLoadError.endedTheAppBefore:
            String(localized: "This model closed the app the last time it was prepared.")
        case is ModelFileError:
            String(localized: "A file is damaged or incomplete. Download it again to repair the model.")
        case ModelStorage.StorageError.notEnoughSpace(let needed, let available):
            String(
                localized:
                    "Not enough storage. Free up \((needed - available).formatted(.byteCount(style: .file))) and try again."
            )
        case DownloadError.http(let status):
            String(localized: "The download server answered with error \(status). Try again later.")
        // Before the network errors, which can wrap it.
        case let error as URLError where ModelStorage.isOutOfSpace(error):
            String(localized: "The iPhone is full. Free up some space and tap Resume to continue.")
        case let error as URLError where error.code == .notConnectedToInternet:
            String(localized: "There is no internet connection. Models need it once, for the download.")
        case is URLError:
            String(localized: "The download was interrupted. Tap Resume to continue.")
        case _ where ModelStorage.isOutOfSpace(error):
            String(localized: "The iPhone is full. Free up some space and tap Resume to continue.")
        default:
            error.localizedDescription
        }
    }
}
