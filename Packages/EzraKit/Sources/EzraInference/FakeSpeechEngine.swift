import EzraAudio

/// Gives scripted answers, for tests and for the Simulator, where no model runs.
public actor FakeSpeechEngine: SpeechEngine {
    public enum Response: Sendable {
        case text(String)
        case failure(any Error)
    }

    public private(set) var preparedModel: InstalledModel?
    public private(set) var receivedAudio: [PCM16kMono] = []

    private var responses: [Response]
    private let delay: Duration

    /// Each transcription uses the next response. After the last one, transcripts are empty.
    public init(responses: [Response], delay: Duration = .zero) {
        self.responses = responses
        self.delay = delay
    }

    public func prepare(_ model: InstalledModel) {
        preparedModel = model
    }

    public func transcribe(_ audio: PCM16kMono, options: TranscriptionOptions) async throws -> Transcript {
        guard preparedModel != nil else { throw SpeechEngineError.notPrepared }
        receivedAudio.append(audio)
        let response = responses.isEmpty ? .text("") : responses.removeFirst()
        try await Task.sleep(for: delay)
        switch response {
        case .text(let text): return Transcript(text: text)
        case .failure(let error): throw error
        }
    }

    public func unload() {
        preparedModel = nil
    }
}
