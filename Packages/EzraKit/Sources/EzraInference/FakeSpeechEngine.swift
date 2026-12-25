import EzraAudio
import EzraDictation

/// Gives scripted answers, for tests and for the Simulator, where no model runs.
public actor FakeSpeechEngine: SpeechEngine {
    public enum Response: Sendable {
        case text(String)
        case failure(any Error)
    }

    private var isPrepared: Bool
    public private(set) var receivedAudio: [PCM16kMono] = []
    public private(set) var receivedDrafts: [PCM16kMono] = []

    private var responses: [Response]
    private let draft: @Sendable (PCM16kMono, Int) throws -> String
    private let delay: Duration

    /// Each transcription uses the next response. After the last one, transcripts are empty.
    /// - Parameters:
    ///   - draft: the answer to a draft, from its audio and the number of drafts before it. Drafts use up no response.
    ///   - isPrepared: true for an engine that needs no model.
    public init(
        responses: [Response], draft: @escaping @Sendable (PCM16kMono, Int) throws -> String = { _, _ in "" },
        delay: Duration = .zero, isPrepared: Bool = false
    ) {
        self.responses = responses
        self.draft = draft
        self.delay = delay
        self.isPrepared = isPrepared
    }

    public func prepare(_ model: InstalledModel) {
        isPrepared = true
    }

    public func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript {
        guard isPrepared else { throw SpeechEngineError.notPrepared }
        guard !options.isDraft else {
            let earlier = receivedDrafts.count
            receivedDrafts.append(audio)
            try await Task.sleep(for: delay)
            return Transcript(text: try draft(audio, earlier))
        }
        receivedAudio.append(audio)
        let response = responses.isEmpty ? .text("") : responses.removeFirst()
        try await Task.sleep(for: delay)
        switch response {
        case .text(let text): return Transcript(text: text)
        case .failure(let error): throw error
        }
    }

    public func unload() {
        isPrepared = false
    }
}
