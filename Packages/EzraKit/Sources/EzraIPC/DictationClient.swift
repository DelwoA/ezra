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
            case .preparing, .recording, .transcribing: true
            case .needsSetup, .sessionOff, .ready, .resultWaiting, .soundWaiting, .hostSilent, .failed: false
            }
        }

        /// The page of the app that helps with this state. Nil if opening the app solves nothing.
        public var page: AppPage? {
            switch self {
            case .needsSetup(.needsModel), .failed(.modelMissing), .failed(.outOfMemory): .models
            case .needsSetup: .setup
            case .sessionOff, .ready, .preparing, .recording, .transcribing, .resultWaiting, .soundWaiting,
                .hostSilent, .failed:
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
    /// What the user has said so far, only for the listening sheet and never to insert. Empty before the first word,
    /// and nil if this dictation has none to show. After the tick they stay until the text arrives.
    ///
    /// Not a part of `state`, because the keyboard speaks and plays haptics when that changes.
    public private(set) var words: String?
    public private(set) var hapticsEnabled = true
    public private(set) var hapticStrength = KeyboardOptions.HapticStrength.standard
    /// Whether the user switched the hidden test on in the app.
    public private(set) var showsKeyboardTest = false
    /// Whether the keys stand in two halves while the phone is on its side. Nil while there is no status to read, which
    /// is no choice: the keyboard then stays as it is.
    public private(set) var splitsKeys: Bool?
    /// What the app last said about the clipboard history, for `ClipboardClient`. Nil if it has not said anything.
    public private(set) var clipboard: ClipboardOptions?
    /// Changes with each copy that the app itself has made, for `ClipboardSurroundings`. 0 if it has made none, and nil
    /// if there is no status. It can only be compared with itself.
    public private(set) var ownCopy: Int?

    private let store: KeyboardStore
    private let memory: RequestMemory
    private let urlScheme: String
    private let isHandoffEnabled: Bool
    private let post: (DarwinNotification.Kind) -> Void

    private var intent: IntentRecord?
    private var status: StatusRecord?
    private var watchingSince = Date.distantPast
    private var lastProbeAt = Date.distantFuture
    /// When a request to a host that seemed to be running was sent. Nil once it is answered or given up.
    private var unansweredSince: Date?
    /// Guards against a disk that is too full to store the receipt after an insertion.
    private var insertedRequestId: UUID?
    /// The step that asked for the text of a saved recording, and that the app did not hear.
    private var unheardSeq: Int?
    /// The text that waits is kept for a day, because the user had reason to believe that it is lost.
    private var isWaitingTextKept = false
    /// The user has tapped the microphone and was told that the text of this request still waits.
    private var warnedRequestId: UUID?

    /// - Parameter privateDirectory: a folder that only the keyboard can read.
    public init(
        store: KeyboardStore, privateDirectory: URL, urlScheme: String,
        isHandoffEnabled: Bool = EzraFeatureFlags.coldHandoffEnabled,
        post: @escaping (DarwinNotification.Kind) -> Void
    ) {
        self.store = store
        memory = RequestMemory(file: privateDirectory.appending(path: "request.json"))
        self.urlScheme = urlScheme
        self.isHandoffEnabled = isHandoffEnabled
        self.post = post
    }

    // MARK: Following the host

    /// Call when the keyboard comes on screen, and then `refresh`.
    public func appear(now: Date) {
        try? store.writeSeen(at: now)
        try? store.deleteOrphanedReceipts()
        watchingSince = now
        words = nil
        probe(now: now)
    }

    /// Call when the keyboard leaves the screen. The same process can come back much later, in another app.
    public func disappear() {
        words = nil
        // By then the user has forgotten it.
        warnedRequestId = nil
    }

    /// Reads the files, inserts a finished dictation if that is safe, and updates `state`. Call it after
    /// every signal, and regularly while a request is in progress.
    ///
    /// `field` is nil while iOS does not say which field is active. A result then waits, or is offered.
    ///
    /// Returns a link if the host did not answer and the app has to be opened.
    @discardableResult
    public func refresh(field: UUID?, now: Date, insert: (String) throws -> Void) rethrows -> HandoffLink? {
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
        clipboard = status?.clipboard
        ownCopy = status.map { $0.ownCopy ?? 0 }

        try insertIfSafe(field: field, now: now, insert: insert)
        let link = openAppIfUnanswered(now: now)
        updateState(now: now)
        if state.isInProgress, now.timeIntervalSince(lastProbeAt) >= Self.probeInterval { probe(now: now) }
        return link
    }

    /// The newest loudness, or nil if no audio arrived since `date`.
    public func level(after date: Date) -> MeterReading? {
        guard let reading = (try? store.readMeter()) ?? nil, reading.writtenAt > date else { return nil }
        return reading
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

    /// True while a new dictation would replace what the user has said and may not have as text. A tap on the microphone
    /// then starts none. It gets the text of a recording, and says once that a text waits.
    public var holdsDictation: Bool {
        switch state {
        case .soundWaiting: true
        case .resultWaiting: isWaitingTextKept && warnedRequestId != intent?.requestId
        default: false
        }
    }

    /// Nil while nothing may open the app.
    public func link(to page: AppPage) -> HandoffLink? {
        HandoffLink(page: page, scheme: urlScheme, isEnabled: isHandoffEnabled)
    }

    // MARK: What the user does

    public func tapMic(field: UUID?, now: Date) -> MicAction {
        switch state {
        case .preparing: return cancel(now: now) ? .cancelled : .explain
        case .recording: return finish(now: now) ? .stopped : .explain
        case .transcribing: return .explain
        case .soundWaiting: return getText(now: now)
        case .resultWaiting where holdsDictation:
            // A tap on the microphone is no yes to typing: the text may belong in another chat, or be there already. The
            // second tap starts, or the user could not dictate for a day.
            warnedRequestId = intent?.requestId
            return .explain
        case .needsSetup, .sessionOff: return requestByHandoff(field: field, now: now)
        case .ready, .resultWaiting, .hostSilent, .failed:
            guard isHostAnswering else { return requestByHandoff(field: field, now: now) }
            guard start(field: field, lifetime: Self.warmLifetime, now: now) else { return .explain }
            unansweredSince = now
            return .started
        }
    }

    /// Stops the recording and asks for its text. Unlike a tap, this also works before the first audio has
    /// arrived, for a finger that lifts early.
    @discardableResult
    public func finish(now: Date) -> Bool {
        switch state {
        case .preparing, .recording: return send(.finish, now: now)
        default: return false
        }
    }

    /// Discards the running dictation.
    @discardableResult
    public func cancel(now: Date) -> Bool {
        guard state.isInProgress else { return false }
        return send(.cancel, now: now)
    }

    /// The user tapped "Get the text". It stays the same request, so that its text can come only once. Never throws
    /// anything away.
    public func getText(now: Date) -> MicAction {
        guard state == .soundWaiting, let intent else { return .explain }
        // After any other failure the app would most likely fail again. Its page says why, and what helps.
        let canAskSilently = isHostAnswering && status?.error == .hostRestarted
        guard send(.finish, now: now) else { return .explain }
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
        if intent?.desired == .finish { giveUpOnText(now: now) } else { cancel(now: now) }
    }

    private func giveUpOnText(now: Date) {
        unheardSeq = intent?.seq
        updateState(now: now)
    }

    /// The user tapped "Insert last dictation". Returns false if the result is gone or was inserted.
    @discardableResult
    public func insertWaitingResult(now: Date, insert: (String) throws -> Void) rethrows -> Bool {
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
        return try insertClaimed(requestId, now: now, insert: insert)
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

    private func insertIfSafe(field: UUID?, now: Date, insert: (String) throws -> Void) rethrows {
        guard let intent else { return }
        let requestId = intent.requestId
        let isSameField = field != nil && memory.field(of: requestId) == field
        guard
            decision(for: intent, isSameField: isSameField, now: now) == .insertAutomatically,
            // False means another keyboard process got there first. An error means nobody may insert.
            (try? store.claim(requestId, at: now)) == true
        else { return }
        _ = try insertClaimed(requestId, now: now, insert: insert)
    }

    /// Reads the result again after the claim. If another keyboard delivered it in the meantime, the host has
    /// deleted it, and only then can the old receipt be gone.
    private func insertClaimed(
        _ requestId: UUID, now: Date, insert: (String) throws -> Void
    ) rethrows -> Bool {
        guard let result = (try? store.readResult(requestId)) ?? nil, !result.isExpired(at: now) else {
            return false
        }
        try insert(result.text)
        insertedRequestId = requestId
        try? store.markDelivered(requestId, at: now)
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
        state = derivedState(now: now)
        words = currentWords(now: now)
    }

    private func currentWords(now: Date) -> String? {
        switch state {
        case .preparing, .recording:
            // By the host's own time and not by `watchingSince`. A keyboard that has just opened gives a silent host a few
            // seconds, but it must not show the words of a dictation that died hours ago.
            guard let status, status.requestId == intent?.requestId,
                abs(now.timeIntervalSince(status.updatedAt)) < Self.hostSilenceLimit
            else { return nil }
            return status.words
        case .transcribing:
            // The host has removed them.
            return words
        case .needsSetup, .sessionOff, .ready, .resultWaiting, .soundWaiting, .hostSilent, .failed: return nil
        }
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
            let lastSign = max(status.updatedAt, watchingSince)
            guard now.timeIntervalSince(lastSign) < Self.hostSilenceLimit, !isUnheard(intent, status) else {
                if hasSound(status, now: now) { return .soundWaiting }
                return memory.isFailureDismissed(of: intent.requestId) ? nil : .hostSilent
            }
        }
        switch status.phase {
        case .preparing: return intent.desired == .finish ? .transcribing : .preparing
        case .recording:
            return intent.desired == .finish
                ? .transcribing : .recording(since: status.recordingStartedAt ?? status.updatedAt)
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
    }

    private let file: URL
    private var record: Record?

    init(file: URL) {
        self.file = file
        record = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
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
        guard var record, record.requestId == requestId else { return }
        record.isFailureDismissed = true
        save(record)
    }

    private func save(_ record: Record) {
        self.record = record
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(record).write(to: file, options: .atomic)
    }
}
