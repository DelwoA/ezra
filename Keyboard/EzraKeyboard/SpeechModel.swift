import EzraAudio
import EzraDictation
import EzraWhisper
import Foundation
import Synchronization

/// The only owner of the speech model in the keyboard. One for the whole process, because two models do not fit. It works on a thread of its own, one thing after the other.
///
/// A keyboard has 77 MB, so the model goes as soon as nobody has needed it for a while. It is back in half a second. The
/// first time after an installation or an update of iOS, Core ML has to prepare it for the chip, which takes about a minute.
actor SpeechModel: KeyboardEngine {
    private static let rest = Duration.seconds(20)

    private let queue = DispatchSerialQueue(label: "speech-model", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// The app's folder with the models.
    private let folder: URL
    private var whisper: Whisper?
    private var loaded: String?
    private var uses = 0
    private let ready = Mutex(false)
    private let record = ModelRecord()

    init(folder: URL) { self.folder = folder }

    nonisolated var isReady: Bool { ready.withLock { $0 } }

    nonisolated func has(_ model: String) -> Bool {
        // The app copies a model under another name first.
        FileManager.default.fileExists(atPath: folder.appending(path: model).path)
    }

    func load(_ model: String) throws {
        letGoLater()
        guard loaded != model else { return }
        letGo()
        guard has(model) else { throw KeyboardEngineError.noModel }
        do {
            whisper = try record.attempt(Self.mark(of: model)) {
                try prepare(model)
                return try autoreleasepool { try Whisper(folder: folder.appending(path: model)) }
            }
        } catch WhisperError.unknownModel {
            throw KeyboardEngineError.noModel
        } catch WhisperError.noMemory {
            throw KeyboardEngineError.noMemory
        }
        loaded = model
        ready.withLock { $0 = true }
    }

    func transcribe(_ audio: PCM16kMono, isDraft: Bool) throws -> Transcript {
        letGoLater()
        guard let whisper else { throw KeyboardEngineError.noModel }
        let text = try autoreleasepool {
            try whisper.text(of: audio.samples, care: isDraft ? .draft : .full) { Task.isCancelled }
        }
        return Transcript(
            text: text.text,
            segments: text.segments.map { .init(start: $0.start, end: $0.end, text: $0.text) })
    }

    /// Not while a dictation needs it. If it goes all the same, the next piece brings it back, or the next draft.
    func letGo() {
        whisper = nil
        loaded = nil
        ready.withLock { $0 = false }
    }

    private func letGoLater() {
        uses += 1
        let use = uses
        Task {
            try? await Task.sleep(for: Self.rest)
            if use == uses { letGo() }
        }
    }

    // MARK: The first time

    /// Call when the keyboard comes, so that the minute is over before the first dictation if possible.
    func prepareByItself(_ model: String) {
        guard has(model), !isPrepared(model), mayLoadByItself(model) else { return }
        // What goes wrong is said when somebody dictates.
        try? record.attempt(Self.mark(of: model)) { try prepare(model) }
    }

    nonisolated func mayLoadByItself(_ model: String) -> Bool { record.mayTryByItself(Self.mark(of: model)) }

    /// Call when the keyboard goes.
    nonisolated func leave() { record.leave() }

    nonisolated func isPrepared(_ model: String) -> Bool {
        record.isPrepared(Self.mark(of: model))
    }

    /// Only one half of the model at a time, which needs less memory than to load it.
    private func prepare(_ model: String) throws {
        guard !isPrepared(model) else { return }
        // Several hundred megabytes from before an update, which nothing reads any more.
        PreparedModels(
            caches: .cachesDirectory, bundleID: Bundle.main.bundleIdentifier ?? "",
            record: .applicationSupportDirectory.appending(path: "prepared-models.txt")
        ).removeThoseOfOldInstallations()
        try Whisper.prepare(folder.appending(path: model))
        record.setPrepared(Self.mark(of: model))
    }

    /// Core ML keeps what it has prepared for each installation and each iOS.
    private nonisolated static func mark(of model: String) -> String {
        [model, ProcessInfo.processInfo.operatingSystemVersionString, Bundle.main.bundlePath]
            .joined(separator: "|")
    }
}
