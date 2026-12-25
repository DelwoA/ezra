import EzraAudio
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
    /// The recording that still needs its text. Nil while the app writes it.
    private(set) var savedSound: SavedSound?
    /// A text that the keyboard keeps for the user, because the dictation did not end as usual.
    private(set) var isTextWaiting = false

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

    /// - Parameter learn: gets the text of each dictation that has arrived in a field that is not private, once its file is
    ///   deleted. It has to return at once.
    init(
        identity: AppIdentity, dictation: DictationController, microphone: SessionController,
        sounds: SoundFolder, learn: @escaping (String) -> Void
    ) {
        self.dictation = dictation
        self.microphone = microphone
        urlScheme = identity.urlScheme
        store = IPCLocation.directory(appGroupID: identity.appGroupID).map(HostStore.init)
        let groupID = identity.appGroupID
        session = store.map {
            HostSession(store: $0, sounds: SoundFiles(folder: sounds), now: .now, learn: learn) {
                DarwinNotification($0, appGroupID: groupID).post()
            }
        }
        dictation.onReport = { [weak self] in self?.handle($1, for: $0) }
        dictation.writeLevel = { [store] in try? store?.writeMeter($0) }
        refreshPresence()
        listen(for: .intentChanged, groupID: groupID) { $0.readIntent() }
        listen(for: .probe, groupID: groupID) { $0.answerProbe() }
        reportOwnCopies()
        cleanUpAfterUnlock()
        followSession()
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
        session?.cleanUp(now: .now)
        answerProbe()
        // The user opened the app during a dictation, for example because iOS refused to transcribe in the
        // background. It must be clear that it goes on.
        if isComingBack, handoff == nil, dictation.isRunning, session?.status.phase.isInProgress == true {
            handoff = dictation.requestId
        }
        startPendingHandoff()
        recoverSavedSound()
    }

    /// Returns false if the keyboard cannot know it yet, because the file could not be written.
    @discardableResult
    func publish(setup: StatusRecord.Setup, options: KeyboardOptions) -> Bool {
        session?.publish(setup: setup, options: options, now: .now) ?? false
    }

    /// What the keyboard was told last about the clipboard history.
    var publishedClipboard: ClipboardOptions? { session?.status.clipboard }

    /// What the keyboard was told last about learning.
    var publishedMemory: MemoryOptions? { session?.status.memory }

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
                session?.publishOwnCopy(now: .now)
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
        case .recording(let saved): session.startedRecording(id, savesSound: saved.savesSound, now: .now)
        case .saved(let saved): session.publish(savesSound: saved.savesSound, for: id, now: .now)
        case .words(let words): session.publish(words: words, for: id, now: .now)
        case .transcribing(let wasCutOff):
            session.startedTranscribing(id, wasCutOff: wasCutOff, now: .now)
        case .finished(let text):
            if let end = session.complete(id, text: text, now: .now) { deleteResults(at: end) }
        case .failed(let failure): session.fail(id, error: failure, now: .now)
        // Whoever cancelled it has said so. Only now nothing writes its recording any more.
        case .cancelled: session.cleanUp(now: .now)
        }
        switch report {
        case .finished, .failed, .cancelled:
            // The user went back while it was running, and the keyboard shows how it ended.
            if !isActive, handoff == id { handoff = nil }
            followSession()
        case .recording, .saved, .words, .transcribing: break
        }
    }

    /// Call after everything that can change what is saved. Not with every new word, because it reads files.
    private func followSession() {
        guard let session else { return }
        if savedSound != session.savedSound { savedSound = session.savedSound }
        let isTextWaiting = session.isTextWaiting(now: .now)
        if self.isTextWaiting != isTextWaiting { self.isTextWaiting = isTextWaiting }
    }

    /// iOS can start the app while its files are still closed, as after a restart of the iPhone. Whether a recording may
    /// go can only be decided once they open.
    private func cleanUpAfterUnlock() {
        guard session != nil else { return }
        Task { [weak self] in
            let unlocks = NotificationCenter.default.notifications(
                named: UIApplication.protectedDataDidBecomeAvailableNotification)
            for await _ in unlocks {
                guard let self else { return }
                session?.cleanUp(now: .now)
                followSession()
            }
        }
    }

    /// The keyboard may never fetch a result. While the app is suspended this waits, and the next launch or
    /// return deletes what is left.
    private func deleteResults(at end: Date) {
        cleanUp?.cancel()
        cleanUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            self?.session?.cleanUp(now: .now)
            self?.followSession()
        }
    }

    // MARK: Saved recordings

    /// Writes the text of a saved recording that nobody has asked for, for a user who opens the app by its icon. Call it
    /// again when a model has become ready.
    func recoverSavedSound() { recover(isAsked: false) }

    /// The user asks for it in the app.
    func getText() { recover(isAsked: true) }

    private func recover(isAsked: Bool) {
        defer { followSession() }
        guard isActive, dictation.canRecover,
            case .recover(let id) = session?.recoverSavedSound(isAsked: isAsked, now: .now)
        else { return }
        dictation.recover(id)
    }

    /// The user throws a dictation away in the app: one that is running, or a saved recording.
    func throwAway(_ id: UUID) {
        if case .cancel = session?.throwAway(id, now: .now), dictation.requestId == id { dictation.cancel() }
        if handoff == id { handoff = nil }
        followSession()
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
        if dictation.requestId == id { dictation.startSessionForRecovery() }
    }

    /// The user closed the page that says to go back. This only hides it: a dictation that is still running goes on.
    func closeHandoff() {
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
        case .recover(let id):
            // As with a start: in the app itself, the keyboard shows it.
            if handoff != id { handoff = nil }
            dictation.recover(id)
        case nil: break
        }
        followSession()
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

/// The recordings, as the package for the keyboard's files knows them. It knows nothing about sound.
nonisolated private struct SoundFiles: SavedSounds {
    let folder: SoundFolder

    func all() throws -> [SavedSound] {
        try folder.sounds().map {
            SavedSound(
                requestId: $0.requestId, changedAt: $0.changedAt, duration: $0.duration / .seconds(1),
                wasTried: $0.wasTried)
        }
    }

    func delete(_ requestId: UUID) throws { try folder.delete(requestId) }
    func setDate(_ date: Date, of requestId: UUID) throws { try folder.setDate(date, of: requestId) }
}

extension SoundWriter.Extent {
    /// As the keyboard hears of it.
    fileprivate var savesSound: Bool? {
        switch self {
        case .everything: true
        case .beginning: false
        case .nothing: nil
        }
    }
}
