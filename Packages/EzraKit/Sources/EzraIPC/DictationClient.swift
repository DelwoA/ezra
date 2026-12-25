import Foundation

/// The keyboard's side of the contract: asks the host to record, follows what it does, and inserts the
/// result once.
///
/// The files hold all the facts, so a new keyboard process continues where the last one stopped.
public final class DictationClient {
    public enum State: Equatable, Sendable {
        /// Nil means the app has never run.
        case needsSetup(StatusRecord.Setup?)
        /// The app is not running, or cannot record now.
        case sessionOff
        case ready
        case preparing
        case recording(since: Date)
        /// No sound comes any more, and the app has not said why: iOS has ended or paused it, or its microphone gives
        /// nothing. If sound comes again, this is `recording` again.
        case stopped
        case transcribing
        /// "Insert last dictation". `mayBeInserted` is true if a keyboard stopped in the middle of inserting it.
        case resultWaiting(mayBeInserted: Bool)
        /// "Get the text". The app has the recording, but it died, was paused or failed before there was a text. It stays
        /// until the user has the text or throws it away, for up to a day.
        case soundWaiting
        /// The host stopped answering in the middle, and there is no recording to come back to. iOS may have closed it or
        /// only paused it, and the keyboard cannot tell which.
        case hostSilent
        case failed(StatusRecord.Failure)

        public var isInProgress: Bool {
            switch self {
            case .preparing, .recording, .stopped, .transcribing: true
            case .needsSetup, .sessionOff, .ready, .resultWaiting, .soundWaiting, .hostSilent, .failed: false
            }
        }

        /// The page of the app that helps with this state. Nil if opening the app solves nothing.
        public var page: AppPage? {
            switch self {
            case .needsSetup(.needsModel), .failed(.modelMissing), .failed(.outOfMemory): .models
            case .needsSetup: .setup
            case .sessionOff, .ready, .preparing, .recording, .stopped, .transcribing, .resultWaiting,
                .soundWaiting, .hostSilent, .failed:
                nil
            }
        }
    }

    public enum MicAction: Equatable, Sendable {
        case started
        case stopped
        case cancelled
        /// The app writes the text of the saved recording.
        case fetching
        /// The app has to come to the foreground first.
        case open(HandoffLink)
        /// Nothing new starts, because a recording or a text still waits. Its sheet says so.
        case showWaiting
        /// Nothing happened. The state says what the user must do.
        case explain
    }

    /// How long the host has to acknowledge a request before the keyboard treats it as gone.
    public static let acknowledgementTimeout: TimeInterval = 0.4
    static let warmLifetime: TimeInterval = 2
    static let handoffLifetime: TimeInterval = 60
    static let probeInterval: TimeInterval = 1
    /// Longer than a few probes, so that one lost notification does not look like a dead host.
    static let hostSilenceLimit: TimeInterval = 3.5

    public private(set) var state = State.sessionOff
    /// What the user has said so far, only to be seen and never to insert. Empty before the first word, and nil if this
    /// dictation has none to show. After the tick they stay until the text arrives, and once a dictation has stopped they
    /// stay as long as it waits.
    ///
    /// Not a part of `state`, because the keyboard speaks and plays haptics when that changes.
    public private(set) var words: String?
    /// While a recording runs, whether no sound has come for a moment. Most such gaps end by themselves.
    public private(set) var isQuiet = false
    /// Nil unless the latest dictation has stopped by itself, or its recording or text waits for the user.
    public private(set) var stopped: StoppedDictation?
    /// The beginning of the text that waits, only to be seen.
    public private(set) var waitingText: String?
    public private(set) var hapticsEnabled = true
    public private(set) var hapticStrength = KeyboardOptions.HapticStrength.standard
    /// Whether the user switched the hidden test on in the app.
    public private(set) var showsKeyboardTest = false
    /// Whether the keys stand in two halves while the phone is on its side. Nil while there is no status to read, which
    /// is no choice: the keyboard then stays as it is.
    public private(set) var splitsKeys: Bool?
    /// Whether the keys are lit from above. Nil in the same case.
    public private(set) var hasGraphiteKeys: Bool?
    /// Whether the keys type curly quotes, and a dash for two hyphens. Nil in the same case.
    public private(set) var hasSmartPunctuation: Bool?
    /// What the app last said about the clipboard history, for `ClipboardClient`. Nil if it has not said anything.
    public private(set) var clipboard: ClipboardOptions?
    /// Changes with each copy that the app itself has made, for `ClipboardSurroundings`. 0 if it has made none, and nil
    /// if there is no status. It can only be compared with itself.
    public private(set) var ownCopy: Int?
    /// What the app last said about learning, for `KeyboardMemoryStore`. Nil if it has not said anything.
    public private(set) var memoryOptions: MemoryOptions?

    private let store: KeyboardStore
    private let memory: RequestMemory
    private let urlScheme: String
    private let isHandoffEnabled: Bool
    private let isHostHere: Bool
    private let post: (DarwinNotification.Kind) -> Void

    private var intent: IntentRecord?
    private var status: StatusRecord?
    private var watchingSince = Date.distantPast
    private var lookedAt = Date.distantPast
    private var lastProbeAt = Date.distantFuture
    /// When a request to a host that seemed to be running was sent. Nil once it is answered or given up.
    private var unansweredSince: Date?
    /// Guards against a disk that is too full to store the receipt after an insertion.
    private var insertedRequestId: UUID?
    /// The step that asked for the text of a saved recording, and that the app did not hear.
    private var unheardSeq: Int?
    /// iOS refused to open the app for this request.
    private var refusedRequestId: UUID?
    /// The text that waits is kept for a day, because the user had reason to believe that it is lost.
    private var isWaitingTextKept = false
    /// Nil while nothing is recorded, and where the files prove nothing.
    private var lastSound: LastSound?
    /// More than the sheet can show.
    private static let longestWaitingText = 400

    /// - Parameters:
    ///   - privateDirectory: a folder that only the keyboard can read.
    ///   - isHostHere: the host is in this process, so it can always be asked for a text.
    public init(
        store: KeyboardStore, privateDirectory: URL, urlScheme: String,
        isHandoffEnabled: Bool = EzraFeatureFlags.coldHandoffEnabled, isHostHere: Bool = false,
        post: @escaping (DarwinNotification.Kind) -> Void
    ) {
        self.store = store
        memory = RequestMemory(file: privateDirectory.appending(path: "request.json"))
        self.urlScheme = urlScheme
        self.isHandoffEnabled = isHandoffEnabled
        self.isHostHere = isHostHere
        self.post = post
    }

    // MARK: Following the host

    /// Call when the keyboard comes on screen, and then `refresh`.
    public func appear(now: Date) {
        try? store.writeSeen(at: now)
        try? store.deleteOrphanedReceipts()
        watchingSince = now
        words = nil
        // iOS may allow it this time.
        refusedRequestId = nil
        probe(now: now)
        // Before the first `refresh`, which may type a text that the keyboard then learns from.
        if let status = (try? store.readStatus()) ?? nil { memoryOptions = status.memory }
    }

    /// Call when the keyboard leaves the screen. The same process can come back much later, in another app.
    public func disappear() {
        words = nil
        waitingText = nil
    }

    /// Reads the files, inserts a finished dictation if that is safe, and updates `state`. Call it after
    /// every signal, and regularly while a request is in progress.
    ///
    /// `field` is nil while iOS does not say which field is active. A result then waits, or is offered.
    ///
    /// `mayLearn` is asked only when a text goes in: whether the app may count its words. No for a private field.
    ///
    /// Returns a link if the host did not answer and the app has to be opened.
    @discardableResult
    public func refresh(
        field: UUID?, now: Date, mayLearn: @autoclosure () -> Bool = false, insert: (String) throws -> Void
    ) rethrows -> HandoffLink? {
        let followed = intent?.requestId
        // A file that cannot be read is treated like one that is not there.
        intent = (try? store.readIntent()) ?? nil
        // Another keyboard process can have started a new dictation.
        if intent?.requestId != followed { words = nil }
        status = (try? store.readStatus()) ?? nil
        hapticsEnabled = status?.hapticsEnabled ?? true
        hapticStrength = status?.hapticStrength ?? .standard
        showsKeyboardTest = status?.showsKeyboardTest ?? false
        splitsKeys = status.map { $0.splitsKeys ?? true }
        hasGraphiteKeys = status.map { $0.hasGraphiteKeys ?? false }
        hasSmartPunctuation = status.map { $0.hasSmartPunctuation ?? true }
        clipboard = status?.clipboard
        ownCopy = status.map { $0.ownCopy ?? 0 }
        memoryOptions = status?.memory
        // The clock was set back.
        if max(watchingSince, lookedAt) > now.addingTimeInterval(LastSound.tolerance) { watchingSince = now }
        lookedAt = now

        try insertIfSafe(field: field, now: now, mayLearn: mayLearn, insert: insert)
        let link = openAppIfUnanswered(now: now)
        let wasQuiet = isQuiet
        lastSound = readLastSound(now: now)
        updateState(now: now)
        let isNewlyQuiet = isQuiet && !wasQuiet
        // A probe from the future was sent before the clock was set back.
        let isProbeDue = abs(now.timeIntervalSince(lastProbeAt)) >= Self.probeInterval
        if state.isInProgress, isProbeDue || isNewlyQuiet { probe(now: now) }
        return link
    }

    /// The newest loudness, or nil if no audio arrived since `date`.
    public func level(after date: Date) -> MeterReading? {
        guard let reading = (try? store.readMeter()) ?? nil, reading.writtenAt > date else { return nil }
        return reading
    }

    /// The time of the running recording. It stands still while no sound comes.
    public func elapsed(at now: Date) -> TimeInterval? {
        guard case .recording(let start) = state else { return nil }
        let end = lastSound.map { min(now, $0.date.addingTimeInterval(LastSound.quiet)) } ?? now
        return end.timeIntervalSince(start)
    }

    /// Hides a reported failure. Call when the user moves on, for example by typing.
    public func dismissFailure(now: Date) {
        guard let intent else { return }
        switch state {
        case .failed, .hostSilent: break
        default: return
        }
        memory.dismissFailure(of: intent.requestId)
        updateState(now: now)
    }

    /// True while the microphone is on, so that a dictation starts at once and without opening the app.
    public func isSessionLive(now: Date) -> Bool {
        guard let expiresAt = status?.sessionExpiresAt else { return false }
        return now < expiresAt && isHostAnswering
    }

    /// Whether the recording of the latest request ended before the user stopped it. Known from the moment on when the app
    /// writes its text.
    public var wasCutOff: Bool {
        guard let intent, let status, status.requestId == intent.requestId else { return false }
        return status.wasCutOff == true
    }

    /// Whether the user has seen that the latest dictation stopped by itself, or that its recording waits.
    public var saidThatItStopped: Bool { intent.map { memory.hasStopped($0.requestId) } ?? false }

    /// The latest recording was cut off while the user was still speaking: no tap has ended it.
    public var stoppedByItself: Bool { wasCutOff && intent?.desired == .record }

    /// True while a new dictation would replace what the user has said and may not have as text. A tap on the microphone
    /// then starts none, and X does nothing.
    public var holdsDictation: Bool {
        switch stopped?.stage {
        case .writing, .recording, .text: true
        case .lost, nil: false
        }
    }

    /// Nil while nothing may open the app.
    public func link(to page: AppPage) -> HandoffLink? {
        HandoffLink(page: page, scheme: urlScheme, isEnabled: isHandoffEnabled)
    }

    // MARK: What the user does

    public func tapMic(field: UUID?, now: Date) -> MicAction {
        // It is no yes to typing either: the text may belong in another chat, or be there already.
        if holdsDictation { return .showWaiting }
        switch state {
        case .preparing: return cancel(now: now) ? .cancelled : .explain
        case .recording: return finish(now: now) ? .stopped : .explain
        case .transcribing, .stopped, .soundWaiting: return .explain
        case .needsSetup, .sessionOff: return requestByHandoff(field: field, now: now)
        case .ready, .resultWaiting, .hostSilent, .failed:
            guard isHostAnswering else { return requestByHandoff(field: field, now: now) }
            guard start(field: field, lifetime: Self.warmLifetime, now: now) else { return .explain }
            unansweredSince = now
            return .started
        }
    }

    /// Stops the recording and asks for its text. Unlike a tap, this also works before the first audio has
    /// arrived, for a finger that lifts early, and after the last one, for a finger that lifts late. It never opens the
    /// app.
    @discardableResult
    public func finish(now: Date) -> Bool {
        switch state {
        case .preparing, .recording: return send(.finish, now: now)
        case .stopped:
            let canAnswer = hasAnsweredSinceLastSound
            guard send(.finish, now: now) else { return false }
            // Nobody is writing anything. The app finds this step whenever the user opens it.
            if !canAnswer { giveUpOnText(now: now) }
            return true
        default: return false
        }
    }

    /// Discards the running dictation. Not one that has stopped by itself: a finger that lands on X in that moment has
    /// not seen it yet.
    @discardableResult
    public func cancel(now: Date) -> Bool {
        guard state.isInProgress, !holdsDictation else { return false }
        return send(.cancel, now: now)
    }

    /// Discards a dictation that has stopped, with its recording and its text. The sheet has asked before.
    @discardableResult
    public func throwAway(now: Date) -> Bool {
        guard holdsDictation else { return false }
        return send(.cancel, now: now)
    }

    /// The user wants the keys back and decides another time. From now on, the text waits to be asked for.
    public func putAside(now: Date) {
        guard let intent, stopped != nil else { return }
        memory.setPutAside(true, intent.requestId)
        // The microphone may still be on, and nobody is going to say anything more.
        if state != .stopped || !finish(now: now) { updateState(now: now) }
    }

    /// The user tapped "Get the text". It stays the same request, so that its text can come only once. Never throws
    /// anything away.
    public func getText(now: Date) -> MicAction {
        guard case .recording = stopped?.stage, let intent else { return .explain }
        let canAskSilently = canAskSilently
        guard send(.finish, now: now) else { return .explain }
        memory.setPutAside(false, intent.requestId)
        updateState(now: now)
        if canAskSilently {
            unansweredSince = now
            return .fetching
        }
        guard let link = handoffLink(for: intent.requestId) else {
            // The app finds this step whenever the user opens it.
            giveUpOnText(now: now)
            return .explain
        }
        return .open(link)
    }

    /// iOS refused to open the app. The user has to open it.
    public func handoffFailed(now: Date) {
        guard intent?.desired == .finish else {
            cancel(now: now)
            return
        }
        refusedRequestId = intent?.requestId
        giveUpOnText(now: now)
    }

    private func giveUpOnText(now: Date) {
        unheardSeq = intent?.seq
        updateState(now: now)
    }

    /// The user tapped "Insert last dictation". Returns false if the result is gone or was inserted.
    @discardableResult
    public func insertWaitingResult(
        now: Date, mayLearn: @autoclosure () -> Bool = false, insert: (String) throws -> Void
    ) rethrows -> Bool {
        guard case .resultWaiting = state, let intent else { return false }
        let requestId = intent.requestId
        defer { updateState(now: now) }
        guard case .offer = decision(for: intent, isSameField: false, now: now) else { return false }
        do {
            // An existing receipt is fine here: the user can see whether the text is already there.
            _ = try store.claim(requestId, at: now)
        } catch {
            // Without a receipt, another keyboard process could insert the text again.
            return false
        }
        return try insertClaimed(requestId, now: now, mayLearn: mayLearn, insert: insert)
    }

    // MARK: Requests

    private func requestByHandoff(field: UUID?, now: Date) -> MicAction {
        let requestId = UUID()
        guard let link = handoffLink(for: requestId),
            start(requestId, field: field, lifetime: Self.handoffLifetime, now: now)
        else { return .explain }
        return .open(link)
    }

    private func start(
        _ requestId: UUID = UUID(), field: UUID?, lifetime: TimeInterval, now: Date
    ) -> Bool {
        unansweredSince = nil
        // Remember the field first. If this fails, the result is offered and not inserted.
        memory.remember(requestId: requestId, field: field)
        return write(requestId, .record, lifetime: lifetime, now: now)
    }

    private func send(_ desired: IntentRecord.Desired, now: Date) -> Bool {
        guard let intent else { return false }
        unansweredSince = nil
        return write(intent.requestId, desired, lifetime: Self.warmLifetime, now: now)
    }

    private func write(
        _ requestId: UUID, _ desired: IntentRecord.Desired, lifetime: TimeInterval, now: Date
    ) -> Bool {
        let next = IntentRecord(
            requestId: requestId, seq: (intent?.seq ?? 0) + 1, desired: desired, createdAt: now,
            expiresAt: now.addingTimeInterval(lifetime))
        do {
            try store.writeIntent(next)
        } catch {
            return false
        }
        intent = next
        // The host gets a full silence limit to react to a new step.
        watchingSince = now
        updateState(now: now)
        post(.intentChanged)
        return true
    }

    /// The host looked alive but did not acknowledge. It may have been closed a moment ago.
    private func openAppIfUnanswered(now: Date) -> HandoffLink? {
        guard let since = unansweredSince, let intent else { return nil }
        if status?.acknowledges(intent) == true {
            unansweredSince = nil
            return nil
        }
        guard now.timeIntervalSince(since) >= Self.acknowledgementTimeout else { return nil }
        unansweredSince = nil
        // Everything the host wrote before now came from a process that no longer answers.
        lastProbeAt = now
        // The same request, so that a host that was only slow does not start twice.
        guard let link = handoffLink(for: intent.requestId),
            write(intent.requestId, intent.desired, lifetime: Self.handoffLifetime, now: now)
        else { return nil }
        return link
    }

    private func handoffLink(for requestId: UUID) -> HandoffLink? {
        HandoffLink(requestId: requestId, scheme: urlScheme, isEnabled: isHandoffEnabled)
    }

    private func probe(now: Date) {
        lastProbeAt = now
        post(.probe)
    }

    // MARK: Delivery

    private func insertIfSafe(
        field: UUID?, now: Date, mayLearn: () -> Bool, insert: (String) throws -> Void
    ) rethrows {
        guard let intent else { return }
        let requestId = intent.requestId
        // After "Later", the user has typed something else.
        let isSameField =
            field != nil && memory.field(of: requestId) == field && !memory.isPutAside(requestId)
        guard
            decision(for: intent, isSameField: isSameField, now: now) == .insertAutomatically,
            // False means another keyboard process got there first. An error means nobody may insert.
            (try? store.claim(requestId, at: now)) == true
        else { return }
        _ = try insertClaimed(requestId, now: now, mayLearn: mayLearn, insert: insert)
    }

    /// Reads the result again after the claim. If another keyboard delivered it in the meantime, the host has
    /// deleted it, and only then can the old receipt be gone.
    private func insertClaimed(
        _ requestId: UUID, now: Date, mayLearn: () -> Bool, insert: (String) throws -> Void
    ) rethrows -> Bool {
        guard let result = (try? store.readResult(requestId)) ?? nil, !result.isExpired(at: now) else {
            return false
        }
        // Before the text goes in, because an app can send it at once and show another field.
        let mayLearn = mayLearn()
        try insert(result.text)
        insertedRequestId = requestId
        try? store.markDelivered(requestId, at: now, mayLearn: mayLearn)
        // The host deletes the result.
        post(.intentChanged)
        return true
    }

    private func decision(for intent: IntentRecord, isSameField: Bool, now: Date) -> DeliveryDecision {
        let requestId = intent.requestId
        guard intent.desired != .cancel, insertedRequestId != requestId else { return .nothing }
        let result = (try? store.readResult(requestId)) ?? nil
        return .decide(
            result: result, receipt: receipt(of: requestId, now: now), isSameField: isSameField,
            askedAt: intent.createdAt, now: now)
    }

    private func receipt(of requestId: UUID, now: Date) -> ReceiptRecord? {
        do { return try store.readReceipt(requestId) } catch {
            // A receipt exists but cannot be read, so the text may have been inserted.
            return ReceiptRecord(requestId: requestId, claimedAt: now)
        }
    }

    // MARK: State

    private var isHostAnswering: Bool {
        guard let status else { return false }
        return status.updatedAt >= lastProbeAt && status.canRecord != false
    }

    /// The only way to a new state, so that the words always belong to it.
    private func updateState(now: Date) {
        waitingText = nil
        state = derivedState(now: now)
        isQuiet = if case .recording = state { lastSound?.isQuiet(at: now) ?? false } else { false }
        rememberWhetherItStopped()
        stopped = describeStopped(now: now)
        words = currentWords(now: now)
    }

    private func currentWords(now: Date) -> String? {
        let status = status?.requestId == intent?.requestId ? status : nil
        switch state {
        case .preparing, .recording:
            // Without a sign of life, by the host's own time and not by `watchingSince`. A keyboard that has just opened
            // gives a silent host a few seconds, but it must not show the words of a dictation that died hours ago.
            guard let status,
                lastSound != nil || abs(now.timeIntervalSince(status.updatedAt)) < Self.hostSilenceLimit
            else { return nil }
            return status.words
        case .transcribing where stopped == nil:
            // The host has removed them.
            return words
        case .stopped, .transcribing, .soundWaiting, .hostSilent, .failed:
            guard stopped != nil else { return nil }
            // A dead host has left them in the file. A new one has removed them.
            return status?.words ?? words
        case .needsSetup, .sessionOff, .ready, .resultWaiting: return nil
        }
    }

    /// What the user has seen of it once stays true, also for the next keyboard process.
    private func rememberWhetherItStopped() {
        guard let intent else { return }
        switch state {
        case .recording: memory.setStopped(false, intent.requestId)
        case .stopped, .soundWaiting: memory.setStopped(true, intent.requestId)
        case .transcribing where stoppedByItself: memory.setStopped(true, intent.requestId)
        default: break
        }
    }

    // MARK: A dictation that has stopped

    private func describeStopped(now: Date) -> StoppedDictation? {
        guard let intent else { return nil }
        let id = intent.requestId
        let status = status?.requestId == id ? status : nil
        let stage: StoppedDictation.Stage
        switch state {
        case .stopped, .soundWaiting: stage = .recording(waysToText)
        case .transcribing where memory.hasStopped(id): stage = .writing
        case .hostSilent, .failed(.hostRestarted):
            // Before the first sound, no recording has stopped. After a day, nobody asks any more. After "Later", the
            // message above the keys is enough.
            guard let startedAt = status?.recordingStartedAt, !memory.isPutAside(id),
                abs(now.timeIntervalSince(startedAt)) < SavedSound.lifetime
            else { return nil }
            stage = .lost
        case .resultWaiting(let mayBeInserted) where isWaitingTextKept || memory.hasStopped(id):
            stage = .text(mayBeInserted: mayBeInserted)
        case .needsSetup, .sessionOff, .ready, .preparing, .recording, .transcribing, .resultWaiting, .failed:
            return nil
        }
        return StoppedDictation(
            requestId: id, stage: stage, saved: howMuchIsSaved(status, now: now),
            length: recordedLength(now: now), isPutAside: memory.isPutAside(id),
            isUnasked: intent.desired == .record)
    }

    /// How long the latest recording is, once it has ended. Nil if the files do not say it.
    public func recordedLength(now: Date) -> TimeInterval? {
        guard let status, status.requestId == intent?.requestId else { return nil }
        // The last loudness stays in its file until the next recording.
        let last = LastSound(
            startedAt: status.recordingStartedAt, loudness: (try? store.readMeter()) ?? nil, now: now)
        guard let last, 1...(DictationLimit.duration + 1) ~= last.elapsed else { return nil }
        return last.elapsed
    }

    private var waysToText: StoppedDictation.WayToText {
        if isHostHere, status?.setup == .needsModel { return .needsModel }
        if canAskSilently { return .ask }
        return isHandoffEnabled && refusedRequestId != intent?.requestId ? .openApp : .onlyByHand
    }

    /// Whether the app will write the text without coming to the screen.
    private var canAskSilently: Bool {
        if isHostHere { return true }
        if state == .stopped { return hasAnsweredSinceLastSound }
        // After any other failure the app would most likely fail again. Its page says why, and what helps.
        return isHostAnswering && status?.error == .hostRestarted
    }

    /// The app lives, and only its microphone gives nothing. It was asked when the sound ended.
    private var hasAnsweredSinceLastSound: Bool {
        guard let lastSound, let status else { return false }
        return status.updatedAt >= lastSound.date.addingTimeInterval(LastSound.quiet)
    }

    private func howMuchIsSaved(_ status: StatusRecord?, now: Date) -> StoppedDictation.Saved {
        switch status?.savesSound {
        case true: return .everything
        // A living app has the rest in its memory.
        case false where status?.phase == .transcribing || (state == .stopped && hasAnsweredSinceLastSound):
            return .unknown
        case false:
            guard let start = status?.recordingStartedAt, let end = status?.savedUntil,
                let length = recordedLength(now: now)
            else { return .beginning(nil) }
            let saved = end.timeIntervalSince(start)
            let part = StoppedDictation.Beginning(saved: saved, missing: length - saved)
            return .beginning(part.saved >= 1 && part.missing >= 1 ? part : nil)
        case nil: return .unknown
        }
    }

    private func readLastSound(now: Date) -> LastSound? {
        // After the tick the sound has to stop.
        guard let intent, intent.desired == .record, let status, status.requestId == intent.requestId,
            status.phase == .recording
        else { return nil }
        return LastSound(
            startedAt: status.recordingStartedAt, loudness: (try? store.readMeter()) ?? nil, now: now)
    }

    private func derivedState(now: Date) -> State {
        if let intent, let state = state(of: intent, now: now) { return state }
        guard let status else { return .needsSetup(nil) }
        guard status.setup == .ready else { return .needsSetup(status.setup) }
        return isHostAnswering ? .ready : .sessionOff
    }

    /// Nil when the request needs no attention any more.
    private func state(of intent: IntentRecord, now: Date) -> State? {
        guard intent.desired != .cancel else { return nil }
        if case .offer(let mayBeInserted) = decision(for: intent, isSameField: false, now: now) {
            let result = (try? store.readResult(intent.requestId)) ?? nil
            isWaitingTextKept = result?.keepUntil != nil
            waitingText = result.map { String($0.text.prefix(Self.longestWaitingText)) }
            return .resultWaiting(mayBeInserted: mayBeInserted)
        }
        // Once a keyboard has started to insert the text, there is nothing left to get, also if the app died before it
        // could say that it is done.
        guard insertedRequestId != intent.requestId, receipt(of: intent.requestId, now: now) == nil
        else { return nil }
        guard let status, status.requestId == intent.requestId else {
            let isWaiting = intent.desired == .record && now < intent.expiresAt
            // Without a handoff, a host that did not answer in time will not be asked again.
            let hasGivenUp =
                !isHandoffEnabled
                && now.timeIntervalSince(intent.createdAt) >= Self.acknowledgementTimeout
            return isWaiting && !hasGivenUp ? .preparing : nil
        }
        if status.phase.isInProgress {
            // A busy app can be too late with its answer, while its recording goes on.
            let signs = [status.updatedAt, lastSound?.date].compactMap(\.self)
            // One from the future proves nothing, but the app may have written a moment after `now` was read.
            let latest = now.addingTimeInterval(LastSound.tolerance)
            let lastSign = signs.filter { $0 <= latest }.reduce(watchingSince, max)
            // Days later nobody has to wait for an answer first.
            let isOld = lastSound.map { now.timeIntervalSince($0.date) >= SavedSound.lifetime } ?? false
            guard now.timeIntervalSince(lastSign) < Self.hostSilenceLimit, !isOld, !isUnheard(intent, status)
            else {
                if hasSound(status, now: now) { return .soundWaiting }
                return memory.isFailureDismissed(of: intent.requestId) ? nil : .hostSilent
            }
        }
        switch status.phase {
        case .preparing: return intent.desired == .finish ? .transcribing : .preparing
        case .recording:
            if intent.desired == .finish { return .transcribing }
            if lastSound?.hasStopped(at: now) == true { return .stopped }
            return .recording(since: status.recordingStartedAt ?? status.updatedAt)
        case .transcribing: return .transcribing
        case .failed:
            if hasSound(status, now: now) {
                return isFetching(intent, status, now: now) ? .transcribing : .soundWaiting
            }
            return memory.isFailureDismissed(of: intent.requestId)
                ? nil : .failed(status.error ?? .engineFailed)
        case .idle, .ready, .cancelled: return nil
        }
    }

    /// Whether the app can still write the text. A paused app may have the sound in memory only: of a recording that was
    /// cut off, that is all the keyboard knows.
    private func hasSound(_ status: StatusRecord, now: Date) -> Bool {
        // The app deletes it after a day, but nobody changes this status if the app never runs again.
        let isOld = abs(now.timeIntervalSince(status.updatedAt)) >= SavedSound.lifetime
        return !isOld && (status.savesSound != nil || status.wasCutOff == true)
    }

    /// The app was asked for the text a moment ago, and has not answered yet.
    private func isFetching(_ intent: IntentRecord, _ status: StatusRecord, now: Date) -> Bool {
        intent.desired == .finish && !status.acknowledges(intent) && !isUnheard(intent, status)
            && abs(now.timeIntervalSince(intent.createdAt)) < Self.hostSilenceLimit
    }

    private func isUnheard(_ intent: IntentRecord, _ status: StatusRecord) -> Bool {
        unheardSeq == intent.seq && !status.acknowledges(intent)
    }
}

/// What the keyboard has to remember about the latest request, and nobody else needs to know. It is kept on
/// disk because iOS may end the keyboard while the app is open.
private final class RequestMemory {
    private struct Record: Codable {
        var requestId: UUID
        var field: UUID?
        var isFailureDismissed = false
        // Nil means no, also in a file of an older keyboard.
        var hasStopped: Bool?
        var isPutAside: Bool?
    }

    private let file: URL
    private var record: Record?

    init(file: URL) {
        self.file = file
        record = read()
    }

    private func read() -> Record? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }

    func remember(requestId: UUID, field: UUID?) {
        save(Record(requestId: requestId, field: field))
    }

    func field(of requestId: UUID) -> UUID? {
        record?.requestId == requestId ? record?.field : nil
    }

    func isFailureDismissed(of requestId: UUID) -> Bool {
        record?.requestId == requestId && record?.isFailureDismissed == true
    }

    func dismissFailure(of requestId: UUID) {
        change(requestId) { $0.isFailureDismissed = true }
    }

    /// Whether the user has seen that the dictation stopped by itself.
    func hasStopped(_ requestId: UUID) -> Bool {
        record?.requestId == requestId && record?.hasStopped == true
    }

    func setStopped(_ hasStopped: Bool, _ requestId: UUID) {
        guard hasStopped != self.hasStopped(requestId) else { return }
        change(requestId) { $0.hasStopped = hasStopped }
    }

    /// Whether the user has said "Later".
    func isPutAside(_ requestId: UUID) -> Bool {
        record?.requestId == requestId && record?.isPutAside == true
    }

    func setPutAside(_ isPutAside: Bool, _ requestId: UUID) {
        guard isPutAside != self.isPutAside(requestId) else { return }
        change(requestId) { $0.isPutAside = isPutAside }
    }

    private func change(_ requestId: UUID, _ change: (inout Record) -> Void) {
        // Another process of the keyboard may have started this request, and written down its field.
        var next =
            [record, read()].compactMap(\.self).first { $0.requestId == requestId }
            ?? Record(requestId: requestId)
        change(&next)
        save(next)
    }

    private func save(_ record: Record) {
        self.record = record
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(record).write(to: file, options: .atomic)
    }
}
