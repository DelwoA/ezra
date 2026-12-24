import EzraAudio

/// Runs the drafts of one dictation, one after another, in the time that the final text leaves free.
struct DraftRunner: Sendable {
    private let drafts: Drafts
    private let audio: SharedAudio
    /// Ends when the dictation before no longer uses the model.
    private let previous: Task<Void, Never>?
    private let texts: AsyncStream<String?>.Continuation

    init(drafts: Drafts, audio: SharedAudio, previous: Task<Void, Never>?) {
        self.drafts = drafts
        self.audio = audio
        self.previous = previous
        // If showing a text takes longer than a draft, only the newest one counts.
        let (stream, texts) = AsyncStream.makeStream(of: String?.self, bufferingPolicy: .bufferingNewest(1))
        self.texts = texts
        // A task of its own, so that the tick never waits until a text is shown. It ends with `end`.
        Task {
            for await text in stream {
                guard !audio.state.withLock({ $0.isOver }) else { return }
                await drafts.show(text)
            }
        }
    }

    /// Nil if there are no more drafts in this dictation.
    func start() -> Task<Void, Never>? {
        guard audio.state.withLock({ $0.hasDrafts }) else { return nil }
        // It throws only when it is cancelled.
        return Task { try? await run() }
    }

    /// Returns once the model is free.
    func stop(_ running: Task<Void, Never>?) async {
        guard let running else { return }
        // Not while it waits or rests, because then nobody has to wait for it.
        let isDrafting = audio.state.withLock { $0.isDrafting }
        let clock = ContinuousClock()
        let start = clock.now
        running.cancel()
        await running.value
        if isDrafting {
            let time = clock.now - start
            audio.state.withLock { $0.modelIsFree(after: time) }
            drafts.health.draftStopped(after: time)
        }
        if drafts.health.end != nil { end() }
    }

    /// No more drafts in this dictation, and no more words. While the user still speaks, `show` hears of it.
    func end() {
        audio.state.withLock { $0.endDrafts() }
        texts.yield(nil)
        texts.finish()
    }

    private func run() async throws {
        await previous?.value
        while !Task.isCancelled {
            // Here and not before, because the dictation before may just have found it out.
            guard drafts.health.end == nil else { return end() }
            while let wait = audio.state.withLock({ $0.wait(for: drafts.pace) }) {
                try await Task.sleep(for: wait)
            }
            switch await drafts.permission() {
            case .never: return end()
            case .later: try await Task.sleep(for: drafts.pace.nextQuestion)
            case .now(let isInFront):
                switch audio.state.withLock({ $0.startDraft() }) {
                case .closed: return
                case .quiet: showChange()
                case .speech(let speech, let isLast):
                    let time = await draft(speech, isInFront: isInFront)
                    showChange()
                    guard drafts.health.end == nil else { continue }
                    let rest = drafts.pace.rest(after: time, at: drafts.heat(), isLast: isLast)
                    try await Task.sleep(for: rest)
                }
            }
        }
    }

    private func showChange() {
        if let text = audio.state.withLock({ $0.takeLiveText() }) { texts.yield(text) }
    }

    /// Whatever goes wrong here stays here. Returns how long it took.
    private func draft(_ speech: PCM16kMono, isInFront: Bool) async -> Duration {
        let clock = ContinuousClock()
        let start = clock.now
        let result: Result<Transcript, any Error>
        do { result = .success(try await drafts.transcribe(speech)) } catch { result = .failure(error) }
        let time = clock.now - start
        // Not by the type of the error: nobody knows which one Core ML throws when a step is cancelled.
        if Task.isCancelled {
            audio.state.withLock { $0.draftWasCancelled() }
            drafts.health.draftRan(for: time, wasCancelled: true)
            return time
        }
        switch result {
        case .success(let transcript):
            let words = DictationProcessor.words(in: transcript)
            audio.state.withLock { $0.draftIsDone(words, took: time, isInFront: isInFront) }
            drafts.health.draftRan(for: time, wasCancelled: false)
        case .failure(let error):
            audio.state.withLock { $0.draftFailed(error) }
            drafts.health.draftFailed(error)
        }
        return time
    }
}
