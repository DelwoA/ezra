import Foundation

/// The host's side of the contract: reads what the keyboard wants, says what to do, and publishes status and
/// results. The app does the recording and reports back.
///
/// Writes are best effort. A keyboard that sees no status treats the host as gone.
public final class HostSession {
    public enum Command: Equatable, Sendable {
        /// Start recording. If another dictation is running, it is replaced.
        case start(requestId: UUID)
        case finish(requestId: UUID)
        case cancel(requestId: UUID)
    }

    /// Only the end of a long dictation is on screen, and text that nobody sees has no reason to be in a file.
    static let longestWords = 2_000

    public private(set) var status: StatusRecord
    private let store: HostStore
    private let post: (DarwinNotification.Kind) -> Void
    /// When the recording that was transcribed last was cut off. Nil if it was not.
    private var cutOffAt: Date?

    /// Marks work that an earlier process left unfinished as failed, and deletes old results.
    public init(
        store: HostStore, launchId: UUID = UUID(), now: Date,
        post: @escaping (DarwinNotification.Kind) -> Void
    ) {
        self.store = store
        self.post = post
        try? store.excludeFromBackup()
        status =
            (try? store.readStatus())?.afterRelaunch(hostLaunchId: launchId, at: now)
            ?? StatusRecord(hostLaunchId: launchId, updatedAt: now, setup: .needsModel, canRecord: false)
        save(at: now)
        deleteFinishedResults(now: now)
        try? store.deleteUnfinishedResults()
    }

    // MARK: Answering the keyboard

    /// Answer a probe only while the app could start recording. Silence sends the keyboard to the handoff.
    public func answerProbe(now: Date) {
        save(at: now)
    }

    /// Returns false if the keyboard cannot know it yet, because the file could not be written.
    @discardableResult
    public func publish(setup: StatusRecord.Setup, options: KeyboardOptions, now: Date) -> Bool {
        status.setup = setup
        status.hapticsEnabled = options.hapticsEnabled
        status.hapticStrength = options.hapticStrength
        status.showsKeyboardTest = options.showsKeyboardTest
        status.splitsKeys = options.splitsKeys
        // Nil is no choice. iOS answers like that when the app starts before the first unlock.
        if let clipboard = options.clipboard { status.clipboard = clipboard }
        return save(at: now)
    }

    /// The app came to the screen or left it, or its session started, was used or ended. The keyboard learns
    /// at once that it has to open the app again, whatever the reason.
    public func publish(canRecord: Bool, sessionExpiresAt: Date?, now: Date) {
        status.canRecord = canRecord
        status.sessionExpiresAt = sessionExpiresAt
        save(at: now)
    }

    /// The user has copied something in the app itself. `ownCopy` is then another number than ever before. iOS's own
    /// count would not do: it starts again with the iPhone.
    public func publishOwnCopy(now: Date) {
        let milliseconds = Int(now.timeIntervalSince1970 * 1000)
        // Two copies can come in one moment, and the clock can be set back.
        status.ownCopy = max(milliseconds, (status.ownCopy ?? 0) + 1)
        save(at: now)
    }

    /// iOS is about to end this process. A crash leaves this out, and then the next launch or the keyboard's
    /// probe finds the same thing out later.
    public func terminate(now: Date) {
        status = status.afterRelaunch(hostLaunchId: UUID(), at: now)
        save(at: now)
    }

    /// Reads the intent and returns what the app must do. Calling it again for the same intent does nothing.
    ///
    /// `canRecord` is false while iOS would refuse the microphone. The host then leaves a new request
    /// unacknowledged, and the keyboard opens the app.
    ///
    /// `offersWords` says whether a dictation that starts now will `publish(words:)`. The keyboard hears of it before
    /// the first audio.
    public func handleIntent(canRecord: Bool, offersWords: Bool, now: Date) -> Command? {
        deleteFinishedResults(now: now)
        guard let intent = try? store.readIntent() else { return nil }
        guard intent.requestId == status.requestId else {
            return handleNewRequest(intent, canRecord: canRecord, offersWords: offersWords, now: now)
        }
        guard intent.seq > status.ackedSeq ?? 0 else { return nil }

        status.ackedSeq = intent.seq
        defer { save(at: now) }
        switch intent.desired {
        case .record:
            // A request records at most once. The keyboard asks again when it missed the first answer.
            return nil
        case .finish:
            return isRecording ? .finish(requestId: intent.requestId) : nil
        case .cancel:
            let wasRunning = status.phase.isInProgress
            if status.phase == .ready { try? store.deleteResult(intent.requestId) }
            // From here on, late reports about this request are ignored and it can have no result.
            if status.phase != .failed { status.phase = .cancelled }
            return wasRunning ? .cancel(requestId: intent.requestId) : nil
        }
    }

    /// True if the keyboard is waiting for this request, so a link from another app starts nothing.
    public func isExpected(handoff requestId: UUID, now: Date) -> Bool {
        dateOfExpected(handoff: requestId, now: now) != nil
    }

    /// When the keyboard asked for this request, or nil if it is not waiting for it.
    public func dateOfExpected(handoff requestId: UUID, now: Date) -> Date? {
        guard let intent = try? store.readIntent(), intent.requestId == requestId,
            intent.desired == .record, intent.isActionable(at: now)
        else { return nil }
        return intent.createdAt
    }

    private func handleNewRequest(
        _ intent: IntentRecord, canRecord: Bool, offersWords: Bool, now: Date
    ) -> Command? {
        guard intent.isActionable(at: now) else { return nil }
        if intent.desired == .record, !canRecord { return nil }

        let replaced = status.phase.isInProgress ? status.requestId : nil
        status.requestId = intent.requestId
        status.ackedSeq = intent.seq
        status.recordingStartedAt = nil
        status.error = nil
        defer { save(at: now) }
        switch intent.desired {
        case .record:
            status.phase = .preparing
            status.words = offersWords ? "" : nil
            return .start(requestId: intent.requestId)
        case .finish:
            // Stopped before this host heard about the start.
            status.phase = .failed
            status.error = .noSpeech
        case .cancel:
            status.phase = .cancelled
        }
        return replaced.map(Command.cancel)
    }

    // MARK: Reports from the app

    public func startedRecording(_ requestId: UUID, now: Date) {
        update(requestId, now: now) {
            $0.phase = .recording
            $0.recordingStartedAt = now
        }
    }

    /// - Parameter wasCutOff: whether the recording ended before the user stopped it.
    public func startedTranscribing(_ requestId: UUID, wasCutOff: Bool = false, now: Date) {
        guard isRunning(requestId) else { return }
        cutOffAt = wasCutOff ? now : nil
        update(requestId, now: now) {
            $0.phase = .transcribing
            $0.wasCutOff = wasCutOff ? true : nil
        }
    }

    public func fail(_ requestId: UUID, error: StatusRecord.Failure, now: Date) {
        update(requestId, now: now) {
            $0.phase = .failed
            $0.error = error
        }
    }

    public func cancelled(_ requestId: UUID, now: Date) {
        update(requestId, now: now) { $0.phase = .cancelled }
    }

    /// Writes the result before the status, so that a keyboard that sees `ready` also finds the text.
    ///
    /// Returns when the text expires, or nil if there is none.
    @discardableResult
    public func complete(_ requestId: UUID, text: String, now: Date) -> Date? {
        guard isRunning(requestId) else { return nil }
        let result = ResultRecord(
            requestId: requestId, text: text, completedAt: now,
            keepUntil: cutOffAt?.addingTimeInterval(ResultRecord.longestLifetime))
        do {
            try store.writeResult(result)
        } catch {
            fail(requestId, error: .engineFailed, now: now)
            return nil
        }
        update(requestId, now: now) { $0.phase = .ready }
        return result.expiresAt
    }

    /// For the listening sheet. Nil means that there are no more words in this dictation, and is final.
    ///
    /// Words can come late, because nothing waits for them. Those of a dictation that no longer records are ignored.
    public func publish(words: String?, for requestId: UUID, now: Date) {
        guard status.requestId == requestId, isRecording, status.words != nil else { return }
        let words = words.map(Self.end)
        guard words != status.words else { return }
        status.words = words
        save(at: now)
    }

    /// Starts at a word, if there is one to start at.
    private static func end(of words: String) -> String {
        guard words.count > longestWords else { return words }
        // One character more, to see whether a word starts right at the cut.
        let end = words.suffix(longestWords + 1)
        let fromWord = end.drop { !$0.isWhitespace }.drop(while: \.isWhitespace)
        return String(fromWord.isEmpty ? end.dropFirst() : fromWord)
    }

    /// For the waveform in the keyboard.
    public func writeLevel(_ level: Float, for requestId: UUID) {
        guard isRunning(requestId) else { return }
        try? store.writeMeter(level)
    }

    public func deleteFinishedResults(now: Date) {
        try? store.deleteFinishedResults(now: now)
    }

    private var isRecording: Bool { status.phase == .preparing || status.phase == .recording }

    private func isRunning(_ requestId: UUID) -> Bool {
        status.requestId == requestId && status.phase.isInProgress
    }

    /// Ignores reports about a request that was replaced, cancelled or already has an outcome.
    private func update(_ requestId: UUID, now: Date, _ change: (inout StatusRecord) -> Void) {
        guard isRunning(requestId) else { return }
        change(&status)
        save(at: now)
    }

    @discardableResult
    private func save(at now: Date) -> Bool {
        // Here and nowhere else, so that nobody who ends a recording can forget the words.
        if !isRecording { status.words = nil }
        if status.phase != .transcribing, status.phase != .ready { status.wasCutOff = nil }
        status.updatedAt = now
        defer { post(.statusChanged) }
        return (try? store.writeStatus(status)) != nil
    }
}
