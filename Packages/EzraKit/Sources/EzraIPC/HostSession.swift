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
        /// Write the text of the saved recording. An earlier run of the same request has to end first.
        case recover(requestId: UUID)
    }

    /// Only the end of a long dictation is on screen, and text that nobody sees has no reason to be in a file.
    static let longestWords = 2_000

    public private(set) var status: StatusRecord
    /// The recording that still needs its text. Nil while the app writes it. There is never more than one, because a
    /// recording belongs to the request that the intent names.
    public private(set) var savedSound: SavedSound?
    private let store: HostStore
    private let sounds: any SavedSounds
    private let learn: (String) -> Void
    private let post: (DarwinNotification.Kind) -> Void
    /// False until the status of the last process was read, or was found to be missing.
    private var knowsOldStatus = false
    /// When the last word was said of the dictation whose text is written now.
    private var lastWordAt: Date?
    /// That text is kept for the day in any case: the recording was cut off, or it is the saved one.
    private var isTextKept = false
    /// No sound had come for a while when the user asked for the text. The keyboard has said that the recording stopped.
    private var hadStoppedBefore = false

    /// Marks work that an earlier process left unfinished as failed, and deletes old recordings and results.
    ///
    /// - Parameter learn: gets the text of a dictation once a keyboard has inserted it into a field that is not private, and
    ///   its file is gone. Never one that was thrown away, failed or expired, and none twice. It has to return at once,
    ///   before the words are counted, and must not call this session. It can be called before `init` returns.
    public init(
        store: HostStore, sounds: any SavedSounds, launchId: UUID = UUID(), now: Date,
        learn: @escaping (String) -> Void = { _ in }, post: @escaping (DarwinNotification.Kind) -> Void
    ) {
        self.store = store
        self.sounds = sounds
        self.learn = learn
        self.post = post
        try? store.excludeFromBackup()
        status = StatusRecord(hostLaunchId: launchId, updatedAt: now, setup: .needsModel, canRecord: false)
        readOldStatus(at: now)
        save(at: now)
        cleanUp(now: now)
        try? store.deleteUnfinishedResults()
    }

    /// After a restart, iOS keeps the files closed until the first unlock. Writing a new status over one that cannot be
    /// read yet would lose which request has a saved recording, and the keyboard would then replace it.
    private func readOldStatus(at now: Date) {
        guard !knowsOldStatus else { return }
        let found = Found { try store.readStatus() }
        guard found != .unreadable else { return }
        knowsOldStatus = true
        guard case .record(let old) = found else { return }
        status = afterRelaunch(old, as: status.hostLaunchId, at: now)
    }

    private func afterRelaunch(_ old: StatusRecord, as launchId: UUID, at now: Date) -> StatusRecord {
        let hasSound =
            (try? sounds.all())?.contains { $0.requestId == old.requestId } ?? (old.savesSound != nil)
        var next = old.afterRelaunch(hostLaunchId: launchId, hasSound: hasSound, at: now)
        // The app ended after the text was written and its recording was gone, and could not say so any more.
        if next.phase == .failed, next.error == .hostRestarted, !hasSound, let id = next.requestId,
            ((try? store.readResult(id)) ?? nil) != nil
        {
            next.phase = .ready
            next.error = nil
        }
        return next
    }

    // MARK: Answering the keyboard

    /// Answer a probe only while the app could start recording. Silence sends the keyboard to the handoff.
    public func answerProbe(now: Date) {
        readOldStatus(at: now)
        save(at: now)
    }

    /// Returns false if the keyboard cannot know it yet, because the file could not be written.
    @discardableResult
    public func publish(setup: StatusRecord.Setup, options: KeyboardOptions, now: Date) -> Bool {
        readOldStatus(at: now)
        status.setup = setup
        status.hapticsEnabled = options.hapticsEnabled
        status.hapticStrength = options.hapticStrength
        status.showsKeyboardTest = options.showsKeyboardTest
        status.splitsKeys = options.splitsKeys
        status.hasGraphiteKeys = options.hasGraphiteKeys
        status.hasSmartPunctuation = options.hasSmartPunctuation
        // Nil is no choice. iOS answers like that when the app starts before the first unlock.
        if let clipboard = options.clipboard { status.clipboard = clipboard }
        if let memory = options.memory { status.memory = memory }
        // Nil here is news: the model is gone.
        status.dictation = options.dictation
        return save(at: now)
    }

    /// For the host in the keyboard: passes on what the app has said, so that the keyboard reads all of it in one place.
    ///
    /// - Parameters:
    ///   - app: the status of the app. Nil if it has never run, or cannot be read.
    ///   - setup: what is missing before the keyboard can dictate, as the keyboard itself sees it.
    public func follow(_ app: StatusRecord?, setup: StatusRecord.Setup, now: Date) {
        readOldStatus(at: now)
        var next = status
        next.setup = setup
        next.canRecord = true
        if let app {
            next.hapticsEnabled = app.hapticsEnabled
            next.hapticStrength = app.hapticStrength
            next.showsKeyboardTest = app.showsKeyboardTest
            next.splitsKeys = app.splitsKeys
            next.hasGraphiteKeys = app.hasGraphiteKeys
            next.hasSmartPunctuation = app.hasSmartPunctuation
            next.clipboard = app.clipboard
            next.ownCopy = app.ownCopy
            next.memory = app.memory
            next.dictation = app.dictation
        }
        guard next != status else { return }
        status = next
        save(at: now)
    }

    /// False once another process has started to be the host. iOS can keep one keyboard for each app, and only the latest
    /// may write. This one then has to stop without a word: its recording is on the disk, where the other one finds it.
    public var isInCharge: Bool {
        // A file that cannot be read says nothing about anybody else.
        guard let latest = (try? store.readStatus()) ?? nil else { return true }
        return latest.hostLaunchId == status.hostLaunchId
    }

    /// The app came to the screen or left it, or its session started, was used or ended. The keyboard learns
    /// at once that it has to open the app again, whatever the reason.
    public func publish(canRecord: Bool, sessionExpiresAt: Date?, now: Date) {
        readOldStatus(at: now)
        status.canRecord = canRecord
        status.sessionExpiresAt = sessionExpiresAt
        save(at: now)
    }

    /// The user has copied something in the app itself. `ownCopy` is then another number than ever before. iOS's own
    /// count would not do: it starts again with the iPhone.
    public func publishOwnCopy(now: Date) {
        readOldStatus(at: now)
        let milliseconds = Int(now.timeIntervalSince1970 * 1000)
        // Two copies can come in one moment, and the clock can be set back.
        status.ownCopy = max(milliseconds, (status.ownCopy ?? 0) + 1)
        save(at: now)
    }

    /// iOS is about to end this process. A crash leaves this out, and then the next launch or the keyboard's
    /// probe finds the same thing out later.
    public func terminate(now: Date) {
        status = afterRelaunch(status, as: UUID(), at: now)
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
        // A recording that the user threw away goes before anything new starts.
        cleanUp(now: now)
        guard knowsOldStatus, let intent = try? store.readIntent() else { return nil }
        guard intent.requestId == status.requestId else {
            return handleNewRequest(intent, canRecord: canRecord, offersWords: offersWords, now: now)
        }
        guard intent.seq > status.ackedSeq ?? 0 else { return nil }
        if intent.desired == .finish, let sound = savedSound {
            // "Get the text". Off the screen and without a session, iOS pauses the app before it is done. Without an
            // answer, the keyboard opens the app.
            guard canRecord else { return nil }
            status.ackedSeq = intent.seq
            return recover(sound, now: now)
        }

        status.ackedSeq = intent.seq
        defer { save(at: now) }
        switch intent.desired {
        case .record:
            // A request records at most once. The keyboard asks again when it missed the first answer.
            return nil
        case .finish:
            guard isRecording else { return nil }
            hadStoppedBefore = soundHadStopped(now: now)
            return .finish(requestId: intent.requestId)
        case .cancel:
            let wasRunning = status.phase.isInProgress
            if status.phase == .ready { try? store.deleteResult(intent.requestId) }
            // From here on, late reports about this request are ignored and it can have no result.
            if status.phase != .failed { status.phase = .cancelled }
            // The run is still writing its recording, which goes with the first `cleanUp` after it has ended.
            return wasRunning ? .cancel(requestId: intent.requestId) : nil
        }
    }

    // MARK: Saved recordings

    /// Decides about every saved recording, and deletes the results that nobody needs any more. In this order: a result
    /// may never go before its recording.
    ///
    /// Call it when the app comes to the screen, when its files can be read again, when a result expires, and when a run
    /// was cancelled and writes no more sound. Calling it again changes nothing.
    public func cleanUp(now: Date) {
        readOldStatus(at: now)
        guard let sounds = try? sounds.all() else { return }
        savedSound = nil
        let kept = sounds.filter { !isSettled($0, now: now) }
        try? store.deleteFinishedResults(now: now, except: Set(kept.map(\.requestId)), learn: learn)
    }

    /// Writes the text of the saved recording, if there is one. Call it when the app is on the screen and has a model.
    ///
    /// - Parameter isAsked: whether the user asked for it in the app. Otherwise a recording that may have ended the app
    ///   before stays where it is.
    public func recoverSavedSound(isAsked: Bool, now: Date) -> Command? {
        cleanUp(now: now)
        guard let sound = savedSound, isAsked || !sound.wasTried else { return nil }
        return recover(sound, now: now)
    }

    /// The user throws the dictation away in the app itself: its recording, and its text if there is one. Returns what
    /// the app must stop.
    public func throwAway(_ requestId: UUID, now: Date) -> Command? {
        guard status.requestId == requestId else { return nil }
        let wasRunning = status.phase.isInProgress
        // First, so that the recording does not come back if the app dies before it is deleted.
        status.phase = .cancelled
        save(at: now)
        cleanUp(now: now)
        // While a recording is there, its text goes only after it.
        if (try? sounds.all())?.contains(where: { $0.requestId == requestId }) == false {
            try? store.deleteResult(requestId)
        }
        return wasRunning ? .cancel(requestId: requestId) : nil
    }

    /// Whether the text of a dictation that did not end as usual waits in the keyboard, and no keyboard has touched it.
    public func isTextWaiting(now: Date) -> Bool { waitingText(now: now) != nil }

    /// That text.
    public func waitingText(now: Date) -> String? {
        guard status.phase == .ready, let id = status.requestId,
            let result = (try? store.readResult(id)) ?? nil, result.keepUntil != nil,
            !result.isExpired(at: now), ((try? store.readReceipt(id)) ?? nil) == nil
        else { return nil }
        return result.text
    }

    private func recover(_ sound: SavedSound, now: Date) -> Command {
        lastWordAt = min(sound.changedAt, now)
        isTextKept = true
        savedSound = nil
        status.phase = .transcribing
        status.error = nil
        if status.savesSound == false { status.wasCutOff = true }
        save(at: now)
        return .recover(requestId: sound.requestId)
    }

    /// Returns whether the recording is gone.
    private func isSettled(_ sound: SavedSound, now: Date) -> Bool {
        let id = sound.requestId
        let isLatest = status.requestId == id
        // Nobody knows how old it is. Its day starts now.
        if sound.changedAt > now { try? sounds.setDate(now, of: id) }
        let decision = SoundDecision.decide(
            sound, isRunning: isRunning(id), isThrownAway: isLatest && status.phase == .cancelled,
            intent: Found { try store.readIntent() }, result: Found { try store.readResult(id) },
            receipt: Found {
                do { return try store.readReceipt(id) } catch is DecodingError {
                    // Damaged, but a keyboard was there.
                    return ReceiptRecord(requestId: id, claimedAt: now)
                }
            }, now: now)
        switch decision {
        case .leave: return false
        case .recover:
            follow(sound, now: now)
            return false
        case .keepText(let result):
            // On a full iPhone, the recording stays until this works.
            guard (try? store.writeResult(result)) != nil, (try? sounds.delete(id)) != nil else {
                return false
            }
            if isLatest { settle(.ready, now: now) }
        case .delete(let reason, let withResult):
            guard (try? sounds.delete(id)) != nil else { return false }
            if withResult {
                // For a result that nobody inserted, this returns no text.
                if let text = (try? store.deleteDelivered(id)) ?? nil, reason == .delivered { learn(text) }
            }
            guard isLatest else { break }
            switch reason {
            case .unwanted: settle(.cancelled, now: now)
            case .delivered: settle(.ready, now: now)
            case .old: settle(status.phase, now: now)
            case .empty:
                status.error = .noSpeech
                settle(.failed, now: now)
            }
        }
        return true
    }

    /// The recording of the latest request is gone.
    private func settle(_ phase: StatusRecord.Phase, now: Date) {
        status.phase = phase
        status.savesSound = nil
        save(at: now)
    }

    /// The keyboard offers "Get the text" for the request that the status names. That is not always the one of the
    /// recording: a damaged status is written anew.
    private func follow(_ sound: SavedSound, now: Date) {
        savedSound = sound
        guard status.requestId != sound.requestId || status.phase != .failed || status.savesSound == nil
        else { return }
        if status.requestId != sound.requestId {
            status.requestId = sound.requestId
            status.ackedSeq = nil
            status.recordingStartedAt = nil
            status.wasCutOff = true
        }
        status.phase = .failed
        status.error = .hostRestarted
        status.savesSound = true
        save(at: now)
    }

    // MARK: Links

    /// True if the keyboard is waiting for this request, so a link from another app starts nothing.
    public func isExpected(handoff requestId: UUID, now: Date) -> Bool {
        dateOfExpected(handoff: requestId, now: now) != nil
    }

    /// When the keyboard asked for this request, or nil if it is not waiting for it.
    public func dateOfExpected(handoff requestId: UUID, now: Date) -> Date? {
        guard let intent = try? store.readIntent(), intent.requestId == requestId else { return nil }
        let isStart = intent.desired == .record && intent.isActionable(at: now)
        // "Get the text". The work may have started before the link arrives.
        let isUnfinished =
            intent.desired != .cancel && status.requestId == requestId
            && (status.savesSound != nil || status.phase.isInProgress)
        return isStart || isUnfinished ? intent.createdAt : nil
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
        status.savesSound = nil
        hadStoppedBefore = false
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

    /// - Parameter savesSound: as in `StatusRecord`.
    public func startedRecording(_ requestId: UUID, savesSound: Bool?, now: Date) {
        update(requestId, now: now) {
            $0.phase = .recording
            $0.recordingStartedAt = now
            $0.savesSound = savesSound
        }
    }

    /// The iPhone is full, so the file has only the beginning.
    public func publish(savesSound: Bool?, for requestId: UUID, now: Date) {
        guard status.savesSound != savesSound else { return }
        update(requestId, now: now) {
            $0.savesSound = savesSound
            if savesSound == false { $0.savedUntil = now }
        }
    }

    /// - Parameter wasCutOff: whether the recording ended before the user stopped it.
    public func startedTranscribing(_ requestId: UUID, wasCutOff: Bool = false, now: Date) {
        guard isRunning(requestId) else { return }
        // Not simply now: iOS can have paused the app in the middle of the recording, for hours.
        let sound = (try? sounds.all())?.first { $0.requestId == requestId }
        lastWordAt = min(sound?.changedAt ?? now, now)
        // Again, because not every recording ends with a tap in the keyboard.
        let wasCutOff = wasCutOff || hadStoppedBefore || soundHadStopped(now: now)
        isTextKept = wasCutOff
        update(requestId, now: now) {
            $0.phase = .transcribing
            $0.wasCutOff = wasCutOff ? true : nil
        }
    }

    /// Whether no sound came any more when the recording ended. The keyboard has said then that it stopped and is saved.
    private func soundHadStopped(now: Date) -> Bool {
        // The time of the tap counts, as for the keyboard. This process may read it much later. Without a tap, the app
        // ends the recording: at the limit, or because the session is over.
        let tap = ((try? store.readIntent()) ?? nil).flatMap {
            $0.requestId == status.requestId && $0.desired == .finish ? $0.createdAt : nil
        }
        let end = tap ?? now
        let lastSound = LastSound(
            startedAt: status.recordingStartedAt, loudness: (try? store.readMeter()) ?? nil, now: end)
        return lastSound?.hasStopped(at: end) ?? false
    }

    /// The recording stays, so that the text can still be written. Only one without speech goes.
    public func fail(_ requestId: UUID, error: StatusRecord.Failure, now: Date) {
        guard isRunning(requestId) else { return }
        let hasSpeech = error != .noSpeech && error != .interrupted
        let isGone = !hasSpeech && (try? sounds.delete(requestId)) != nil
        update(requestId, now: now) {
            $0.phase = .failed
            $0.error = error
            if isGone { $0.savesSound = nil }
        }
        cleanUp(now: now)
    }

    /// Writes the result before the status, so that a keyboard that sees `ready` also finds the text. In between, the
    /// recording goes: after the result, so that a crash loses nothing.
    ///
    /// Returns when the text expires, or nil if there is none.
    @discardableResult
    public func complete(_ requestId: UUID, text: String, now: Date) -> Date? {
        guard isRunning(requestId) else { return nil }
        let result = ResultRecord(
            requestId: requestId, text: text, completedAt: now, keepUntil: keepUntil(now: now))
        do {
            try store.writeResult(result)
        } catch {
            fail(requestId, error: .engineFailed, now: now)
            return nil
        }
        try? sounds.delete(requestId)
        update(requestId, now: now) { $0.phase = .ready }
        return result.expiresAt
    }

    /// Nil for a dictation that ended as usual, whose text is there within seconds. If it took longer than the keyboard
    /// waits for a silent app, the keyboard may have said that the dictation is saved, and that has to stay true.
    private func keepUntil(now: Date) -> Date? {
        guard let lastWordAt else { return nil }
        let isLate = abs(now.timeIntervalSince(lastWordAt)) >= DictationClient.hostSilenceLimit
        return isTextKept || isLate ? lastWordAt.addingTimeInterval(SavedSound.lifetime) : nil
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
        switch status.phase {
        case .idle, .preparing, .recording, .cancelled: status.wasCutOff = nil
        // It is needed again with the text.
        case .failed: if status.savesSound == nil { status.wasCutOff = nil }
        case .transcribing, .ready: break
        }
        switch status.phase {
        case .idle, .cancelled, .ready: status.savesSound = nil
        case .preparing, .recording, .transcribing, .failed: break
        }
        if status.savesSound != false { status.savedUntil = nil }
        status.updatedAt = now
        guard knowsOldStatus else { return false }
        defer { post(.statusChanged) }
        return (try? store.writeStatus(status)) != nil
    }
}
