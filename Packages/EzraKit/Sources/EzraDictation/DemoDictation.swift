import EzraAudio
import Foundation
import Synchronization

/// A made-up voice and what a model would hear in it, for the Simulator, for UI tests and for screenshots.
///
/// The app is started with `--demo`, and tells the keyboard by the name of the model. Only Debug builds use it.
public struct DemoDictation: Equatable, Sendable {
    /// What can happen in it. Each is also an argument of the app, as in `--cut-off`.
    public enum Event: String, CaseIterable, Sendable {
        /// Eight seconds of a quiet room come first, and no draft finds words in what follows.
        case lateVoice = "late-voice"
        /// Every draft after the fifth one fails, so that live words end during the dictation.
        case draftsEnd = "drafts-end"
        /// The microphone is taken away after ten seconds, as by a call.
        case cutOff = "cut-off"
        /// Only zeros come after eight seconds, as from a headset that is muted.
        case goesSilent = "goes-silent"
        /// There is no microphone at all, as during a call.
        case noMicrophone = "no-microphone"
    }

    private static let name = "demo"

    public let events: Set<Event>

    /// Nil without `--demo`.
    public init?(arguments: [String]) {
        guard arguments.contains("--\(Self.name)") else { return nil }
        events = Set(Event.allCases.filter { arguments.contains("--\($0.rawValue)") })
    }

    /// Nil for a real model.
    public init?(model: String) {
        let parts = model.split(separator: " ").map(String.init)
        guard parts.first == Self.name else { return nil }
        events = Set(parts.dropFirst().compactMap(Event.init))
    }

    /// In the place of a model's name.
    public var model: String {
        ([Self.name] + Event.allCases.filter(events.contains).map(\.rawValue)).joined(separator: " ")
    }

    // MARK: The voice

    public func makeSource() -> any AudioSource {
        let isCutOff = events.contains(.cutOff)
        let goesSilent = events.contains(.goesSilent)
        let isVoiceLate = events.contains(.lateVoice)
        let hasNone = events.contains(.noMicrophone)
        let seconds = hasNone ? 0 : isCutOff ? 10 : goesSilent ? 8 : 60
        // Loudness that rises and falls like speech.
        let samples = (0..<PCM16kMono.sampleRate * seconds).map { index in
            let time = Double(index) / Double(PCM16kMono.sampleRate)
            // Not zeros, or nobody would believe that the microphone hears anything.
            if isVoiceLate, time < 8 { return Float(0.000_1 * sin(time * 1_400)) }
            return Float(0.3 * sin(time * 1_400) * abs(sin(time * 2.3) * sin(time * 7.1)))
        }
        return FixtureAudioSource(
            PCM16kMono(samples: samples), isRealTime: true, repeats: !isCutOff && !goesSilent && !hasNone,
            failure: hasNone ? AudioError.microphoneInUse : isCutOff ? AudioError.interrupted : nil)
    }

    // MARK: What a model hears

    public static let delay = Duration.milliseconds(600)
    public static let text = " Um, write a function that parses the date, uh, and add a test for it."

    /// Three words a second. A later draft corrects "passes", and only the final text "data".
    ///
    /// - Parameter earlier: how many drafts came before this one.
    public func draft(of audio: PCM16kMono, after earlier: Int) throws -> String {
        if events.contains(.lateVoice) { return "" }
        if events.contains(.draftsEnd), earlier > 4 { throw CocoaError(.featureUnsupported) }
        let count = Int(audio.duration / .seconds(1) * 3)
        let verb = count > 7 ? "parses" : "passes"
        return "Write a function that \(verb) the data and add a test for it"
            .split(separator: " ").prefix(count).joined(separator: " ")
    }
}

/// The microphone and the model of the keyboard, or the made-up ones while the app says so. Only for Debug builds.
public final class DemoTools: AudioSource, KeyboardEngine {
    private struct State {
        var demo: DemoDictation?
        var drafts = 0
        var source: (any AudioSource)?
    }

    private let source: any AudioSource
    private let engine: any KeyboardEngine
    private let state = Mutex(State())

    public init(source: any AudioSource, engine: any KeyboardEngine) {
        self.source = source
        self.engine = engine
    }

    /// Call before each dictation, with the model that the app has named.
    public func use(_ model: String?) {
        let demo = model.flatMap(DemoDictation.init(model:))
        state.withLock { if $0.demo != demo { $0 = State(demo: demo) } }
    }

    public func start() throws -> AsyncThrowingStream<[Float], any Error> {
        let current = state.withLock { state in
            state.drafts = 0
            state.source = state.demo?.makeSource() ?? source
            return state.source
        }
        return try (current ?? source).start()
    }

    public func stop() { (state.withLock(\.source) ?? source).stop() }

    public func has(_ model: String) -> Bool { DemoDictation(model: model) != nil || engine.has(model) }

    public func mayLoadByItself(_ model: String) -> Bool {
        DemoDictation(model: model) != nil || engine.mayLoadByItself(model)
    }

    public var isReady: Bool { state.withLock { $0.demo != nil } || engine.isReady }

    public func load(_ model: String) async throws {
        guard DemoDictation(model: model) == nil else { return }
        try await engine.load(model)
    }

    public func transcribe(_ audio: PCM16kMono, isDraft: Bool) async throws -> Transcript {
        guard let demo = state.withLock(\.demo) else {
            return try await engine.transcribe(audio, isDraft: isDraft)
        }
        try await Task.sleep(for: DemoDictation.delay)
        guard isDraft else { return Transcript(text: DemoDictation.text) }
        let earlier = state.withLock {
            defer { $0.drafts += 1 }
            return $0.drafts
        }
        return Transcript(text: try demo.draft(of: audio, after: earlier))
    }
}
