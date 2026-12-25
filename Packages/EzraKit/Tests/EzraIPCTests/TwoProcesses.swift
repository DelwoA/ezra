import Foundation
import Testing

@testable import EzraIPC

/// A host and a keyboard that share a folder, with a clock the test moves by hand. Either process can crash
/// and start again, and signals between them can be lost.
final class TwoProcesses {
    struct Crash: Error {}
    enum CrashPoint { case beforeInserting, afterInserting }

    let directory = FileManager.default.temporaryDirectory.appending(path: "ipc-\(UUID().uuidString)")
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    /// Nil while iOS does not say which field is active.
    var field: UUID? = UUID()
    /// Everything the keyboard typed, in order.
    private(set) var document: [String] = []
    private(set) var opened: [HandoffLink] = []
    /// Called while the keyboard types a text by itself. iOS may report the change before `insertText` returns.
    var whileTyping: () -> Void = {}

    private(set) var client: DictationClient
    private(set) var host: HostSession?
    /// False while iOS would refuse the microphone.
    var canRecord = true
    /// Whether the app gives the keyboard the words while the user speaks.
    var offersWords = true
    var losesSignals = false
    /// The recordings that the app keeps. They outlive it.
    let sounds = TestSounds()
    /// Whether the app keeps one of each dictation. Not in the tests from before it did.
    var savesSound = false
    /// What the user chose in the app.
    var options = KeyboardOptions()
    /// Whether the active field is for a password, a code or a card.
    var isPrivateField = false
    /// What the app was given to learn from, in order.
    private(set) var learned: [String] = []
    /// What the app does with such a text.
    var learn: (String) -> Void = { _ in }
    private(set) var commands: [HostSession.Command] = []

    var hostStore: HostStore { HostStore(directory: directory.appending(path: "ipc")) }
    var keyboardStore: KeyboardStore { KeyboardStore(directory: directory.appending(path: "ipc")) }
    var clipboardDirectory: URL { directory.appending(path: "clipboard") }

    private let isHandoffEnabled: Bool
    private let signals = Signals()

    /// Signals wait here until `deliverSignals`, as they do between real processes.
    private final class Signals {
        var toHost: [DarwinNotification.Kind] = []
        var probeCount = 0
    }
    /// All probes that the keyboard has sent.
    var probeCount: Int { signals.probeCount }

    init(isHandoffEnabled: Bool = true) {
        self.isHandoffEnabled = isHandoffEnabled
        client = Self.makeClient(directory, isHandoffEnabled, signals)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func makeClient(
        _ directory: URL, _ isHandoffEnabled: Bool, _ signals: Signals
    ) -> DictationClient {
        DictationClient(
            store: KeyboardStore(directory: directory.appending(path: "ipc")),
            privateDirectory: directory.appending(path: "private"), urlScheme: "test",
            isHandoffEnabled: isHandoffEnabled,
            post: {
                signals.toHost.append($0)
                if $0 == .probe { signals.probeCount += 1 }
            })
    }

    // MARK: Processes

    func launchHost(setup: StatusRecord.Setup = .ready) {
        startHost()
        host?.publish(setup: setup, options: options, now: now)
        host?.publish(canRecord: canRecord, sessionExpiresAt: nil, now: now)
    }

    /// A new process of the app, which has not come to the screen yet.
    func startHost() {
        host = HostSession(
            store: hostStore, sounds: sounds, now: now,
            learn: { [unowned self] text in
                learned.append(text)
                #expect(!isOnDisk(text), "learning has to wait until the text is deleted")
                learn(text)
            }, post: { _ in })
    }

    /// Whether the app still keeps a result with this text.
    func isOnDisk(_ text: String) -> Bool {
        let results = directory.appending(path: "ipc/results")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: results.path)) ?? []
        return names.compactMap { UUID(uuidString: String($0.prefix(36))) }
            .contains { (try? hostStore.readResult($0))??.text == text }
    }

    /// The user brings the app to the front, launched or not, and it does what is left to do. Returns what that is.
    @discardableResult
    func openApp() -> HostSession.Command? {
        if host == nil { startHost() }
        canRecord = true
        host?.publish(canRecord: true, sessionExpiresAt: nil, now: now)
        host?.cleanUp(now: now)
        let count = commands.count
        readIntent()
        if commands.count == count, let command = host?.recoverSavedSound(isAsked: false, now: now) {
            commands.append(command)
        }
        return commands.count > count ? commands.last : nil
    }

    /// The session starts or ends while the app is in the background.
    func setSession(expiresAt: Date?) {
        canRecord = expiresAt != nil
        host?.publish(canRecord: canRecord, sessionExpiresAt: expiresAt, now: now)
    }

    /// The first half of what the app does when the user switches the clipboard history on or off, or clears it.
    /// Returns whether the keyboard can know. `ClipboardWorld.change` does all of it.
    @discardableResult
    func changeClipboard(isOn: Bool) -> Bool {
        options.clipboard = ClipboardOptions(isOn: isOn, after: options.clipboard, now: now)
        return publishOptions()
    }

    func publishOptions() -> Bool {
        host?.publish(setup: .ready, options: options, now: now) ?? false
    }

    func killHost() {
        // Time passes, so that what the host wrote is older than what the keyboard does next.
        now += 0.01
        host = nil
    }

    /// A new keyboard process, as after a crash or when iOS shows the keyboard again.
    func restartKeyboard() {
        client = Self.makeClient(directory, isHandoffEnabled, signals)
        showKeyboard()
    }

    func showKeyboard() {
        client.appear(now: now)
        runHost()
        refresh()
    }

    /// The process lives on, as iOS often does it.
    func hideKeyboard() {
        client.disappear()
    }

    // MARK: Time and signals

    func wait(_ seconds: TimeInterval) {
        now += seconds
    }

    /// The host reacts to what arrived.
    func runHost() {
        let kinds = signals.toHost
        signals.toHost = []
        guard !losesSignals, let host else { return }
        for kind in kinds {
            if kind == .probe, canRecord || host.status.phase.isInProgress { host.answerProbe(now: now) }
            if kind == .intentChanged { readIntent() }
        }
    }

    func readIntent() {
        if let command = host?.handleIntent(canRecord: canRecord, offersWords: offersWords, now: now) {
            commands.append(command)
        }
    }

    @discardableResult
    func refresh() -> DictationClient.State {
        let link = client.refresh(field: field, now: now, mayLearn: !isPrivateField) {
            whileTyping()
            document.append($0)
        }
        if let link {
            opened.append(link)
        }
        // After the tick they may stay, because the host has removed them by then. And once a dictation has stopped, the
        // keyboard says so and shows them on purpose.
        if client.words != nil, client.state != .transcribing, client.stopped == nil {
            let updatedAt = (try? keyboardStore.readStatus())??.updatedAt ?? .distantPast
            let heardAt = (try? keyboardStore.readMeter())??.writtenAt ?? .distantPast
            #expect(
                [updatedAt, heardAt].contains { abs(now.timeIntervalSince($0)) < 3.5 },
                "these are the words of a dead host")
        }
        return client.state
    }

    func refresh(crashingAt point: CrashPoint) {
        do {
            _ = try client.refresh(field: field, now: now, mayLearn: !isPrivateField) { text in
                if point == .afterInserting { document.append(text) }
                throw Crash()
            }
        } catch {
            restartKeyboard()
        }
    }

    // MARK: Steps

    @discardableResult
    func tapMic() -> DictationClient.MicAction {
        let action = client.tapMic(field: field, now: now)
        if case .open(let link) = action { opened.append(link) }
        return action
    }

    @discardableResult
    func tapChip() -> Bool {
        client.insertWaitingResult(now: now, mayLearn: !isPrivateField) { document.append($0) }
    }

    var requestId: UUID? { (try? keyboardStore.readIntent())??.requestId }

    /// The user taps the mic, and the host starts to record.
    func startRecording() {
        tapMic()
        runHost()
        if savesSound { sounds.append(requestId!, seconds: 3, at: now) }
        host?.startedRecording(requestId!, savesSound: savesSound ? true : nil, now: now)
        refresh()
    }

    /// A piece of sound is saved, and its loudness is in the file.
    func hear(_ level: Float = 0.5) {
        try? hostStore.writeMeter(level)
        try? FileManager.default.setAttributes(
            [.modificationDate: now], ofItemAtPath: directory.appending(path: "ipc/meter.bin").path)
    }

    /// Sound for so long, and the keyboard looks all the time.
    func speak(_ seconds: TimeInterval) {
        for _ in 0..<Int(seconds * 5) {
            wait(0.2)
            if savesSound { sounds.append(requestId!, seconds: 0.2, at: now) }
            hear()
            runHost()
            refresh()
        }
    }

    /// The host heard something. The keyboard has not looked yet.
    func say(_ words: String?) {
        host?.publish(words: words, for: requestId!, now: now)
    }

    /// The host has the text. The keyboard has not looked yet.
    func finishRecording(text: String = "Hello") {
        host?.startedTranscribing(requestId!, now: now)
        host?.complete(requestId!, text: text, now: now)
    }

    /// A call takes the microphone and ends the session. The host has the text of what was said until then, and the
    /// keyboard has not looked yet.
    func cutOffRecording(text: String = "Hello") {
        host?.startedTranscribing(requestId!, wasCutOff: true, now: now)
        setSession(expiresAt: nil)
        host?.complete(requestId!, text: text, now: now)
    }
}

/// The files with the recordings, on a disk that goes wrong when the test wants it.
final class TestSounds: SavedSounds {
    struct Refused: Error {}

    private(set) var files: [UUID: SavedSound] = [:]
    var cannotBeListed = false
    var refusesToDelete = false
    /// Called before a recording goes.
    var willDelete: (UUID) -> Void = { _ in }

    /// The app hears more.
    func append(_ id: UUID, seconds: TimeInterval, at date: Date) {
        put(id, seconds: (files[id]?.duration ?? 0) + seconds, at: date)
    }

    func put(_ id: UUID, seconds: TimeInterval, at date: Date, wasTried: Bool = false) {
        files[id] = SavedSound(requestId: id, changedAt: date, duration: seconds, wasTried: wasTried)
    }

    /// The app starts to write the text, or has an outcome.
    func mark(_ id: UUID, wasTried: Bool) {
        guard let file = files[id] else { return }
        put(id, seconds: file.duration, at: file.changedAt, wasTried: wasTried)
    }

    func all() throws -> [SavedSound] {
        if cannotBeListed { throw Refused() }
        return files.values.sorted { $0.changedAt < $1.changedAt }
    }

    func delete(_ requestId: UUID) throws {
        if refusesToDelete { throw Refused() }
        if files[requestId] != nil { willDelete(requestId) }
        files[requestId] = nil
    }

    func setDate(_ date: Date, of requestId: UUID) throws {
        guard let file = files[requestId] else { return }
        put(requestId, seconds: file.duration, at: date, wasTried: file.wasTried)
    }
}

/// The same seed gives the same sequence, so a failure can be repeated.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
