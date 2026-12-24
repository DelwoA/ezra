import EzraAudio

/// Runs the drafts of one dictation, one after another, in the time that the final text leaves free.
struct DraftRunner: Sendable {
    let drafts: Drafts
    let audio: SharedAudio
    /// Ends when the dictation before no longer uses the model.
    let previous: Task<Void, Never>?

    func start() -> Task<Void, Never> {
        // It throws only when it is cancelled.
        Task { try? await run() }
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
        if isDrafting { audio.state.withLock { $0.modelIsFree(after: clock.now - start) } }
    }

    private func run() async throws {
        await previous?.value
        while !Task.isCancelled {
            while let wait = drafts.pace.wait(forNewAudio: audio.state.withLock({ $0.newAudio })) {
                try await Task.sleep(for: wait)
            }
            switch await drafts.permission() {
            case .never: return audio.state.withLock { $0.endDrafts() }
            case .later: try await Task.sleep(for: drafts.pace.nextQuestion)
            case .now(let isInFront):
                switch audio.state.withLock({ $0.startDraft() }) {
                case .closed: return
                case .quiet: continue
                case .speech(let speech):
                    let time = await draft(speech, isInFront: isInFront)
                    try await Task.sleep(for: drafts.pace.rest(after: time))
                }
            }
        }
    }

    /// Whatever goes wrong here stays here. Returns how long it took.
    private func draft(_ speech: PCM16kMono, isInFront: Bool) async -> Duration {
        let clock = ContinuousClock()
        let start = clock.now
        var failure: (any Error)?
        do { try await drafts.transcribe(speech) } catch { failure = error }
        let time = clock.now - start
        // Not by the type of the error: nobody knows which one Core ML throws when a step is cancelled.
        let wasCancelled = Task.isCancelled
        audio.state.withLock { [failure] audio in
            if wasCancelled {
                audio.draftWasCancelled()
            } else if let failure {
                audio.draftFailed(failure)
            } else {
                audio.draftIsDone(audio: speech.duration, took: time, isInFront: isInFront)
            }
        }
        return time
    }
}
