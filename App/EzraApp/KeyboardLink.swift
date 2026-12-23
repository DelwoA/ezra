import EzraIPC
import Foundation
import Observation

/// Connects the keyboard to the dictation: carries out its requests and tells it what happens.
@Observable
final class KeyboardLink {
    enum Presence: Equatable {
        /// This build cannot open the App Group, as in an unsigned build.
        case noSharedFolder
        /// The keyboard has not run with Full Access yet.
        case notSeen
        case lastSeen(Date)
        case unreadable
    }

    private(set) var presence: Presence = .notSeen

    @ObservationIgnored private let dictation: DictationController
    @ObservationIgnored private let microphone: SessionController
    @ObservationIgnored private let urlScheme: String
    @ObservationIgnored private let store: HostStore?
    @ObservationIgnored private let session: HostSession?
    @ObservationIgnored private var isActive = false
    /// A link that opened the app before it was active.
    @ObservationIgnored private var pendingHandoff: UUID?
    @ObservationIgnored private var cleanUp: Task<Void, Never>?

    init(identity: AppIdentity, dictation: DictationController, microphone: SessionController) {
        self.dictation = dictation
        self.microphone = microphone
        urlScheme = identity.urlScheme
        store = IPCLocation.directory(appGroupID: identity.appGroupID).map(HostStore.init)
        let groupID = identity.appGroupID
        session = store.map {
            HostSession(store: $0, now: .now) { DarwinNotification($0, appGroupID: groupID).post() }
        }
        dictation.onReport = { [weak self] in self?.handle($1, for: $0) }
        refreshPresence()
        listen(for: .intentChanged, groupID: groupID) { $0.readIntent() }
        listen(for: .probe, groupID: groupID) { $0.answerProbe() }
    }

    // MARK: What the app tells the keyboard

    /// iOS lets the app start the microphone only while it is on screen. After that, a session keeps it on.
    /// Without either, the app does not answer, so that the keyboard knows it has to open the app.
    private var canRecord: Bool { isActive || microphone.isActive }

    func setActive(_ active: Bool) {
        isActive = active
        publishSession()
        guard active else { return }
        refreshPresence()
        session?.deleteFinishedResults(now: .now)
        answerProbe()
        startPendingHandoff()
    }

    func publish(setup: StatusRecord.Setup, hapticsEnabled: Bool) {
        session?.publish(setup: setup, hapticsEnabled: hapticsEnabled, now: .now)
    }

    /// Call when the session starts, is used or ends.
    func publishSession() {
        session?.publish(
            canRecord: canRecord, sessionExpiresAt: microphone.isActive ? microphone.expiresAt : nil,
            now: .now)
    }

    /// iOS is about to end the app.
    func terminate() {
        session?.terminate(now: .now)
    }

    private func answerProbe() {
        // A running dictation is worth reporting even while the user is on the way back.
        guard canRecord || session?.status.phase.isInProgress == true else { return }
        session?.answerProbe(now: .now)
    }

    private func handle(_ report: DictationController.Report, for id: UUID) {
        guard let session else { return }
        switch report {
        case .recording: session.startedRecording(id, now: .now)
        case .level(let level): session.writeLevel(level, for: id)
        case .transcribing: session.startedTranscribing(id, now: .now)
        case .finished(let text):
            session.complete(id, text: text, now: .now)
            deleteResultsLater()
        case .failed(let failure): session.fail(id, error: failure, now: .now)
        case .cancelled: session.cancelled(id, now: .now)
        }
    }

    /// The keyboard may never fetch a result. While the app is suspended this waits, and the next launch or
    /// return deletes what is left.
    private func deleteResultsLater() {
        cleanUp?.cancel()
        cleanUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ResultRecord.lifetime))
            guard !Task.isCancelled else { return }
            self?.session?.deleteFinishedResults(now: .now)
        }
    }

    // MARK: What the keyboard asks for

    /// The keyboard opened the app. Returns false for a link that does not belong to a current request.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let id = HandoffLink.requestId(in: url, scheme: urlScheme),
            session?.isExpected(handoff: id, now: .now) == true
        else { return false }
        pendingHandoff = id
        if isActive { startPendingHandoff() }
        return true
    }

    private func startPendingHandoff() {
        guard let id = pendingHandoff else { return }
        pendingHandoff = nil
        // Time may have passed since the link arrived.
        if session?.isExpected(handoff: id, now: .now) == true { readIntent() }
    }

    private func readIntent() {
        switch session?.handleIntent(canRecord: canRecord, now: .now) {
        case .start(let id, let mode): dictation.start(.init(id: id, mode: mode))
        case .finish(let id): if dictation.request?.id == id { dictation.stop() }
        case .cancel(let id): if dictation.request?.id == id { dictation.cancel() }
        case nil: break
        }
    }

    private func listen(
        for kind: DarwinNotification.Kind, groupID: String, _ react: @escaping (KeyboardLink) -> Void
    ) {
        guard session != nil, let signals = try? DarwinNotification(kind, appGroupID: groupID).signals()
        else {
            return
        }
        Task { [weak self] in
            for await _ in signals {
                guard let self else { return }
                react(self)
            }
        }
    }

    private func refreshPresence() {
        guard let store else {
            presence = .noSharedFolder
            return
        }
        do {
            presence = try store.readKeyboardSeen().map { .lastSeen($0.lastSeenAt) } ?? .notSeen
        } catch {
            presence = .unreadable
        }
    }
}
