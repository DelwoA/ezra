import EzraAudio
import EzraIPC
import EzraInference
import EzraWhisperKit
import Foundation

/// Everything that lives as long as the app.
final class AppServices {
    let identity: AppIdentity
    let settings: AppSettings
    let library: ModelLibrary
    let dictation: DictationController
    let keyboard: KeyboardLink

    init() throws {
        identity = try AppIdentity()
        settings = AppSettings()
        keyboard = KeyboardLink(appGroupID: identity.appGroupID)

        let support = URL.applicationSupportDirectory
        let storage = try ModelStorage(root: support.appending(path: "Models"))
        let loadGuard = try ModelLoadGuard(
            directory: support.appending(path: "LoadGuard"),
            appBuild: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
        try loadGuard.recoverAtLaunch()
        let engine = WhisperKitSpeechEngine()
        library = ModelLibrary(
            catalog: try ModelCatalog.bundled(), device: .current, storage: storage,
            downloader: ModelDownloader.background(
                root: storage.root, identifier: "\(identity.bundleIDBase).models"),
            loadGuard: loadGuard, engine: engine, settings: settings)

        #if DEBUG
            if let demo = try Demo(arguments: ProcessInfo.processInfo.arguments) {
                dictation = DictationController(
                    source: demo.source, engine: demo.engine ?? engine, settings: settings,
                    needsMicrophone: false)
                return
            }
        #endif
        dictation = DictationController(source: MicrophoneSource(), engine: engine, settings: settings)
    }

    /// Tells the keyboard whether the app is set up, and which settings concern it.
    func publishStatus() {
        let setup: StatusRecord.Setup =
            if !MicrophoneSource.isPermissionGranted {
                .needsMicrophone
            } else if library.readyModelID == nil {
                .needsModel
            } else {
                .ready
            }
        keyboard.publish(setup: setup, hapticsEnabled: settings.hapticsEnabled)
    }
}

#if DEBUG
    /// Replaces the microphone, for the Simulator and for screenshots.
    ///
    /// `--demo` uses made-up audio and a made-up transcript, and needs no model.
    /// `--audio <file>` plays a recording to the real engine.
    private struct Demo {
        let source: FixtureAudioSource
        /// Nil means the real engine.
        let engine: FakeSpeechEngine?

        init?(arguments: [String]) throws {
            if arguments.contains("--demo") {
                // Loudness that rises and falls like speech.
                let samples = (0..<PCM16kMono.sampleRate * 60).map { index in
                    let time = Double(index) / Double(PCM16kMono.sampleRate)
                    return Float(0.3 * sin(time * 1_400) * abs(sin(time * 2.3) * sin(time * 7.1)))
                }
                source = FixtureAudioSource(PCM16kMono(samples: samples), isRealTime: true)
                engine = FakeSpeechEngine(
                    responses: Array(
                        repeating: .text(
                            " Um, write a function that parses the date, uh, and add a test for it."),
                        count: 100), delay: .milliseconds(600), isPrepared: true)
            } else if let index = arguments.firstIndex(of: "--audio"), index + 1 < arguments.count {
                let audio = try FixtureAudioSource.samples(contentsOf: URL(filePath: arguments[index + 1]))
                source = FixtureAudioSource(audio, isRealTime: true)
                engine = nil
            } else {
                return nil
            }
        }
    }
#endif
