import EzraIPC
import Foundation
import Observation
import UIKit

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
    /// The request that opened the app, until the user goes back or closes it. The app then shows only this.
    private(set) var handoff: UUID?

    @ObservationIgnored private let dictation: DictationController
    @ObservationIgnored private let microphone: SessionController
    @ObservationIgnored private let urlScheme: String
    @ObservationIgnored private let store: HostStore?
    @ObservationIgnored private let session: HostSession?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var activeSince = Date.distantFuture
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
        reportOwnCopies()
    }

    // MARK: What the app tells the keyboard

    /// iOS lets the app start the microphone only while it is on screen. After that, a session keeps it on.
    /// Without either, the app does not answer, so that the keyboard knows it has to open the app.
    private var canRecord: Bool { isActive || microphone.isActive }

    func setActive(_ active: Bool) {
        let isComingBack = active && !isActive
        isActive = active
        if isComingBack { activeSince = .now }
        publishSession()
        guard active else {
            // The next time, the user opens the app for something else.
            if !dictation.isRunning { handoff = nil }
            return
        }
        refreshPresence()
        session?.deleteFinishedResults(now: .now)
        answerProbe()
        // The user opened the app during a dictation, for example because iOS refused to transcribe in the
        // background. It must be clear that it goes on.
        if isComingBack, handoff == nil, dictation.isRunning { handoff = dictation.requestId }
        startPendingHandoff()
    }

    /// Returns false if the keyboard cannot know it yet, because the file could not be written.
    @discardableResult
    func publish(setup: StatusRecord.Setup, options: KeyboardOptions) -> Bool {
        session?.publish(setup: setup, options: options, now: .now) ?? false
    }

    /// What the keyboard was told last about the clipboard history.
    var publishedClipboard: ClipboardOptions? { session?.status.clipboard }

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

    /// iOS lets the keyboard read what the user has copied in this app without asking. The keyboard must know that, or
    /// it would take it for a sign that iOS never asks.
    ///
    /// iOS posts this only for changes that this process makes. The app looks at the count and never at the copy.
    private func reportOwnCopies() {
        guard session != nil else { return }
        Task { [weak self] in
            let changes = NotificationCenter.default.notifications(named: UIPasteboard.changedNotification)
            for await _ in changes {
                guard let self else { return }
                session?.publish(ownCopy: UIPasteboard.general.changeCount, now: .now)
            }
        }
    }

    private func answerProbe() {
        // The keyboard writes its marker just before it asks, for example in the app's own test field.
        if isActive { refreshPresence() }
        // A running dictation is worth reporting even while the user is on the way back.
        guard canRecord || session?.status.phase.isInProgress == true else { return }
        session?.answerProbe(now: .now)
    }

    private func handle(_ report: DictationController.Report, for id: UUID) {
        guard let session else { return }
        switch report {
        case .recording: session.startedRecording(id, now: .now)
        case .level(let level): session.writeLevel(level, for: id)
        case .words(let words): session.publish(words: words, for: id, now: .now)
        case .transcribing(let wasCutOff):
            session.startedTranscribing(id, wasCutOff: wasCutOff, now: .now)
        case .finished(let text):
            if let end = session.complete(id, text: text, now: .now) { deleteResults(at: end) }
        case .failed(let failure): session.fail(id, error: failure, now: .now)
        case .cancelled: session.cancelled(id, now: .now)
        }
        switch report {
        // The user went back while it was running, and the keyboard shows how it ended.
        case .finished, .failed, .cancelled: if !isActive, handoff == id { handoff = nil }
        case .recording, .level, .words, .transcribing: break
        }
    }

    /// The keyboard may never fetch a result. While the app is suspended this waits, and the next launch or
    /// return deletes what is left.
    private func deleteResults(at end: Date) {
        cleanUp?.cancel()
        cleanUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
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
        guard let date = session?.dateOfExpected(handoff: id, now: .now) else { return }
        // A busy iPhone can answer too late even while the app is on screen, and the keyboard then opens it.
        // The user is here already, so there is no way back to show.
        if date < activeSince { handoff = id }
        readIntent()
    }

    /// The user closed the page that says to go back. A dictation that is still running is discarded.
    func closeHandoff() {
        if dictation.isRunning, dictation.requestId == handoff { dictation.cancel() }
        handoff = nil
    }

    private func readIntent() {
        // Asked once, so that the keyboard and the dictation hear the same.
        let offersWords = dictation.offersWords
        switch session?.handleIntent(canRecord: canRecord, offersWords: offersWords, now: .now) {
        case .start(let id):
            // A newer request from the keyboard in the app itself, whose own sheet shows it.
            if handoff != id { handoff = nil }
            dictation.start(id, withWords: offersWords)
        case .finish(let id): if dictation.requestId == id { dictation.stop() }
        case .cancel(let id): if dictation.requestId == id { dictation.cancel() }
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

    func refreshPresence() {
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
