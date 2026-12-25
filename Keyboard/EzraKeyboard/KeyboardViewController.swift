import EzraFormatting
import EzraIPC
import UIKit

/// Connects the views, the text field and the dictation client. The rules are in the packages.
final class KeyboardViewController: UIInputViewController {
    private enum DefaultsKey {
        /// Written by earlier builds, and read by nobody now.
        static let unused = ["dictationMode", "appDefaultMode", "appearance"]
        /// The emoji that are used most and the skin tones. They stay in the keyboard, so they need no Full Access.
        static let emoji = "emoji"
        /// True if the keys stay in one piece with the phone on its side.
        static let keepsKeysTogether = "keepsKeysTogether"
        static let hasGraphiteKeys = "hasGraphiteKeys"
        /// True if the keys type straight quotes and hyphens everywhere.
        static let keepsPunctuationPlain = "keepsPunctuationPlain"
        /// How the listening sheet opens the next time.
        static let hadNoWords = "lastDictationHadNoWords"
    }
    /// Fast enough for a smooth waveform.
    private static let tickInterval: TimeInterval = 0.1
    /// Reads the files every second tick.
    private static let ticksPerRefresh = 2

    private lazy var haptics = Haptics(view: view)
    private let surface = SurfaceView()
    private let identity = try? AppIdentity()
    private let topBar = TopBar()
    private lazy var words = WordLookup(
        emojiMemory: { [weak self] in self?.emojiMemory ?? EmojiMemory() },
        read: { [weak self] in self?.wordContext })
    /// Only the one in front exists, apart from the moment when one replaces the other.
    private var grid: KeyGridView?
    private var emojiPanel: EmojiPanelView?
    /// Where the user has left the emoji. Until the keyboard goes.
    private var emojiPlace: EmojiGrid.Place?
    private var clipboardView: ClipboardView?
    private var sheet: ListeningSheetView?
    private var stoppedView: StoppedSheetView?
    private var testView: KeyboardTestView?
    private let holdRow = HoldRowView()
    /// The latest keyboard test. It may still be letting go of the microphone after its view has closed.
    private var test: Task<Void, Never>?
    private var metrics = KeyboardMetrics.upright
    private var heightConstraint: NSLayoutConstraint?
    private var topBarHeight: NSLayoutConstraint?
    private var topBarAtTop: NSLayoutConstraint?
    /// In place of the one above while the emoji are open. See `updateHeight`.
    private var topBarAboveKeys: NSLayoutConstraint?
    private var heightChanges = 0

    /// What the grid shows. Never the emoji, which are a view of their own.
    private var layer = KeyLayer.letters
    /// What the app says about its field. It decides which keys there are.
    private var fieldKind = FieldKind.text
    private var shift = ShiftState()
    private var lastInsertion = LastInsertion()
    /// Finds out whether the last insertion can be undone.
    private var undoCheck: Task<Void, Never>?
    private var returnCheck: Task<Void, Never>?
    private var doubleSpace = DoubleSpace()
    /// Behind a suggested word, until the next character.
    private var automaticSpace = AutomaticSpace()
    /// A text replacement, or "I" for "i", until the next key.
    private var automaticChange = AutomaticChange()
    /// What was at the cursor when the finger landed on delete.
    private var beforeDelete: CursorContext?
    /// The search among the emoji. While there is one, the keys write into its field, and nothing of that reaches the
    /// app.
    private var search: OwnField?

    private var client: DictationClient?
    /// Records and writes the dictations. Nil if the app does it.
    private var dictation: OwnDictation?
    /// Whether the sheet of a stopped dictation is open, and what it says.
    private var stoppedSheet = StoppedSheet()
    /// The text that has just gone into the field by itself, while the sheet says so.
    private var insertedText: String?
    /// Felt until a finger lands.
    private var alarm: Task<Void, Never>?
    /// Nil without Full Access, like the client.
    private var clipboard: ClipboardKeeper?
    /// Nil if there is no shared folder or no list of words. Without Full Access it only reads.
    private var memory: MemoryKeeper?
    private var status = KeyboardStatus.noFullAccess
    private var isOpeningRefused = false
    /// While a finger on the microphone button keeps the recording going.
    private var hold: MicHold?
    private var notice = KeyboardNotice()
    private var noticeExpiry: Task<Void, Never>?
    /// Finds out whether the keyboard is still there after it has opened the app.
    private var tripCheck: Task<Void, Never>?
    private var hostSignals: Task<Void, Never>?
    private var ticker: Timer?
    private var tickCount = 0
    private var lastLevelAt = Date.distantPast
    private var isOnScreen = false
    private var fieldArrival = FieldArrival()
    /// False until the keyboard has caught up with what happened while it was away.
    private var animatesChanges = false

    // MARK: Life cycle

    override func loadView() {
        inputView = KeyboardRootView(frame: .zero, inputViewStyle: .keyboard)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        for key in DefaultsKey.unused { UserDefaults.standard.removeObject(forKey: key) }
        // iOS's own grey is the lowest layer, so that the keyboard and the strip below it are one surface.
        view.backgroundColor = .clear
        view.tintColor = Theme.accent
        place(surface, below: view.topAnchor)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.onTouchDown = { [weak self] in self?.haptics.press($0) }
        topBar.onMic = { [weak self] in self?.tapMic() }
        topBar.onMiddle = { [weak self] in self?.perform($0) }
        topBar.onWord = { [weak self] in self?.type($0) }
        topBar.onEmoji = { [weak self] in self?.type($0) }
        words.onWords = { [weak self] in
            guard let self else { return }
            automaticChange.typing.offered($0)
            // As the keys would type them.
            topBar.show(punctuation.hasQuotes ? $0?.withCurlyApostrophes : $0)
        }
        topBar.canHold = { [weak self] in self?.canHoldToTalk ?? false }
        topBar.onHold = { [weak self] in self?.follow($0) }
        topBar.onClipboard = { [weak self] in self?.openClipboard() }
        view.addSubview(topBar)
        holdRow.onFeel = { [weak self] in self?.haptics.play($0) }
        holdRow.onOpenChange = { [weak self] in self?.setBack($0) }
        place(holdRow, below: view.topAnchor)
        let height = view.heightAnchor.constraint(equalToConstant: metrics.height)
        // iOS adds its own height for a moment while the phone turns.
        height.priority = .defaultHigh
        heightConstraint = height
        let topBarHeight = topBar.heightAnchor.constraint(equalToConstant: metrics.topBar)
        self.topBarHeight = topBarHeight
        let topBarAtTop = topBar.topAnchor.constraint(equalTo: view.topAnchor)
        self.topBarAtTop = topBarAtTop
        topBarAboveKeys = topBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBarAtTop,
            topBarHeight,
            height,
        ])
        showKeys()
        updateStatus()
        updateMetrics()
        // iOS answers on a thread of its own. A closure from here would end the process there, and this comes back.
        Task { [weak self] in
            guard let lexicon = await self?.requestSupplementaryLexicon() else { return }
            self?.words.use(lexicon)
        }
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (controller: KeyboardViewController, _) in
            controller.updateMetrics()
        }
    }

    /// iOS ends a keyboard that uses too much. Only the letter above the finger goes. Open emoji need the most, and
    /// stay: closing them under the finger has to wait until an iPhone shows that it is necessary.
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        grid?.releasePopup()
        dictation?.makeRoom()
    }

    override func viewWillLayoutSubviews() {
        // Known only once the keyboard is in a window, and different for each iPhone.
        updateGlobe()
        super.viewWillLayoutSubviews()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // So that nobody sees the letters turn into a pad.
        followKind()
        updateKeyLooks()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        // iOS then leaves out its own microphone key, where it would show a second one. It hears this only while the
        // keyboard is connected to the field.
        hasDictationKey = true
        // The keyboard can come back for another field, with the keys of the last one.
        shift = ShiftState()
        followKind()
        startWithHome()
        followField(cursor)
        updateKeyLooks()
        connect()
        dictation?.appear()
        client?.appear(now: .now)
        tripCheck?.cancel()
        notice.comeBack(now: .now)
        let hasWaited = notice.reason != nil
        sheet?.appear()
        stoppedSheet.appear()
        // First, because the next step may type a text that waits, and learn from it.
        followMemory()
        refresh()
        // After the status, because it may say that the history is off or was cleared.
        clipboard?.appear()
        // It was announced while the app came to the front, if at all.
        if hasWaited, notice.reason != nil { announce() }
        // After the settings have been read, and before the first finger lands.
        haptics.prepare()
        animatesChanges = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        animatesChanges = false
        endMessage()
        memory?.disappear()
        words.stop()
        lastInsertion.clear()
        // A running dictation keeps its sheet, and goes on without the finger.
        endHold()
        holdRow.close(animated: false)
        closeEmoji()
        emojiPlace = nil
        closeClipboard()
        clipboard?.disappear()
        closeTest()
        // On the way to the app, the user has not read it yet.
        if !notice.isWaitingForUser { dismissNotice() }
        hostSignals?.cancel()
        hostSignals = nil
        client?.disappear()
        dictation?.leave()
        sheet?.forgetWords()
        stopAlarm()
        insertedText = nil
        stoppedView?.forgetWords()
        updateTicker()
        haptics.rest()
    }

    /// Full Access can change while the keyboard process lives, so this runs each time it appears.
    private func connect() {
        isOpeningRefused = false
        connectMemory()
        guard hasFullAccess, let identity else {
            disconnect()
            status = .noFullAccess
            return
        }
        guard let directory = IPCLocation.directory(appGroupID: identity.appGroupID) else {
            disconnect()
            status = .noSharedFolder
            return
        }
        let groupID = identity.appGroupID
        if client == nil, EzraFeatureFlags.dictatesInKeyboard {
            dictation = OwnDictation(
                identity: identity, in: { [weak self] in self?.view },
                learn: { [weak self] in self?.memory?.learn(dictation: $0) },
                hasNews: { [weak self] in self?.refresh() })
            client = dictation?.client
        } else if client == nil {
            client = DictationClient(
                store: KeyboardStore(directory: directory),
                privateDirectory: .applicationSupportDirectory, urlScheme: identity.urlScheme,
                post: { DarwinNotification($0, appGroupID: groupID).post() })
        }
        if clipboard == nil, let copies = ClipboardLocation.directory(appGroupID: groupID) {
            clipboard = ClipboardKeeper(
                client: ClipboardClient(
                    directory: copies, privateDirectory: .applicationSupportDirectory,
                    temporaryDirectory: .temporaryDirectory),
                pasteboard: Pasteboard(),
                surroundings: { [weak self] in self?.surroundings })
            clipboard?.onJoin = { [weak self] in self?.copyJoined() }
        }
        // Without signals the keyboard still reads the files on a timer.
        guard let signals = try? DarwinNotification(.statusChanged, appGroupID: groupID).signals() else {
            return
        }
        hostSignals?.cancel()
        hostSignals = Task { [weak self] in
            for await _ in signals {
                self?.dictation?.follow()
                self?.refresh()
            }
        }
    }

    private func disconnect() {
        dictation?.close()
        (dictation, client, clipboard) = (nil, nil, nil)
    }

    // MARK: What was learned

    private func connectMemory() {
        guard memory == nil, let vocabulary = words.vocabulary, let groupID = identity?.appGroupID,
            let directory = MemoryLocation.directory(appGroupID: groupID)
        else { return }
        let keeper = MemoryKeeper(store: KeyboardMemoryStore(directory: directory), vocabulary: vocabulary)
        keeper.onMemory = { [weak self] in self?.words.use($0) }
        keeper.onOpen = { [weak self] in self?.updateWords() }
        memory = keeper
    }

    private func followMemory() {
        guard let memory else { return }
        if let client { return memory.follow(client.memoryOptions, mayWrite: true) }
        // Without Full Access, what the app has said can still be read.
        let status = identity.flatMap { IPCLocation.directory(appGroupID: $0.appGroupID) }
            .flatMap { try? KeyboardStore(directory: $0).readStatus() }
        memory.follow(status?.memory, mayWrite: false)
    }

    /// Whether the user has said nothing that is private here. A dictation follows the same rule.
    private var mayLearn: Bool { field.wantsWords && !field.isPrivate }

    /// The message was sent, or the user leaves it.
    private func endMessage() {
        memory?.learn(automaticChange.typing.endMessage())
        automaticChange = AutomaticChange()
    }

    // MARK: Dictation

    private func refresh() {
        guard isOnScreen else { return }
        if let client {
            let link = client.refresh(
                // While the user is asked whether to throw it away, a text waits.
                field: stoppedSheet.letsTextIn ? fieldID : nil, now: .now, mayLearn: mayLearn,
                insert: {
                    // The client has read the settings by now. Without this, the first text after the keyboard
                    // starts would be felt although haptics are off.
                    followHapticSettings(of: client)
                    insertResult($0, isNews: client.stoppedByItself)
                })
            followHapticSettings(of: client)
            followKeys(of: client)
            clipboard?.follow(client.clipboard)
            followMemory()
            if let link { open(link) }
        }
        updateStatus()
    }

    private func followHapticSettings(of client: DictationClient) {
        haptics.feedback = KeyboardFeedback(isEnabled: client.hapticsEnabled, strength: client.hapticStrength)
    }

    private func tapMic() {
        guard let client else { return explain() }
        lastInsertion.clear()
        isOpeningRefused = false
        carryOut(client.tapMic(field: fieldID, now: .now))
    }

    private func getText() {
        guard let client else { return }
        isOpeningRefused = false
        carryOut(client.getText(now: .now))
    }

    private func carryOut(_ action: DictationClient.MicAction) {
        switch action {
        // The finger felt the button when it landed.
        case .started, .stopped, .cancelled, .fetching: break
        case .open(let link): open(link)
        case .showWaiting:
            haptics.play(.failed)
            showWaiting(isAfterMicrophone: true)
        case .explain: return explain()
        }
        updateStatus()
    }

    private func insertWaitingResult() {
        client?.insertWaitingResult(
            now: .now, mayLearn: mayLearn, insert: { insertResult($0, isNews: false) })
    }

    /// Nothing can be recorded now. The message above the keys says why.
    private func explain() {
        haptics.play(.failed)
        // The sheet has changed, and says it itself.
        guard stoppedSheet.page == nil else { return updateStatus() }
        // This message gets its full time, even if another one was there.
        noticeExpiry?.cancel()
        noticeExpiry = nil
        notice.explain(now: .now)
        updateStatus()
        announce()
    }

    private func cancel() {
        client?.cancel(now: .now)
        updateStatus()
    }

    private func open(_ link: HandoffLink) {
        // The app takes over. Lifting the finger must not end the recording it is about to start.
        endHold()
        dismissNotice()
        notice.leaveForApp()
        tripCheck?.cancel()
        Task {
            guard await !HostLauncher.open(link, from: self) else { return stayIfAppIsHere() }
            isOpeningRefused = true
            client?.handoffFailed(now: .now)
            // Before the message, which the finger feels too. Otherwise it would feel the end of the dictation as well.
            if let client { status = .dictation(client.state) }
            explain()
        }
    }

    /// In the app's own fields there is no trip: the keyboard stays, and a message has to leave as always.
    private func stayIfAppIsHere() {
        tripCheck?.cancel()
        tripCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, isOnScreen, notice.isWaitingForUser else { return }
            notice.comeBack(now: .now)
            updateStatus()
        }
    }

    private func open(_ page: AppPage) {
        guard let link = client?.link(to: page) else { return }
        open(link)
        // The message has gone, and the bar must not show it again.
        updateStatus()
    }

    private func perform(_ middle: TopBar.Middle) {
        switch middle {
        case .undo: undo()
        case .insertLast: insertWaitingResult()
        case .writing, .recordingWaits: showWaiting(isAfterMicrophone: false)
        case .notice(_, _, _, let opensApp):
            let page = message.page
            dismissNotice()
            if opensApp, let page { open(page) }
        }
        updateStatus()
    }

    // MARK: A dictation that has stopped

    private func showWaiting(isAfterMicrophone: Bool) {
        guard let stopped = client?.stopped else { return }
        stoppedSheet.open(stopped, isAfterMicrophone: isAfterMicrophone, now: .now)
    }

    private func tapStopped(_ place: StoppedSheet.Place) {
        guard let client else { return }
        switch stoppedSheet.tap(place, of: client, now: .now) {
        case .getText: getText()
        case .insert:
            insertWaitingResult()
            updateStatus()
        case .startAgain: tapMic()
        case .keep: refresh()
        case .putAside, .throwAway, .close, nil: updateStatus()
        }
    }

    /// The user still speaks and does not look at the phone, so it is felt more than once.
    private func startAlarm() {
        guard isOnScreen else { return }
        alarm?.cancel()
        alarm = Task { [weak self] in
            for number in 1...StoppedSheet.alarmCount {
                if number > 1 { try? await Task.sleep(for: .seconds(StoppedSheet.alarmPause)) }
                guard !Task.isCancelled, let self else { return }
                haptics.play(.failed)
            }
            self?.alarm = nil
        }
    }

    private func stopAlarm() {
        alarm?.cancel()
        alarm = nil
    }

    // MARK: Hold to talk

    /// Only if a tap would start a dictation. If the app does the work, only while its microphone is on: anything else first
    /// opens the app, and the finger would lose its touch.
    private var canHoldToTalk: Bool {
        guard let client, !client.holdsDictation, !status.isInProgress else { return false }
        guard dictation != nil else { return client.isSessionLive(now: .now) }
        if case .needsSetup = client.state { return false }
        return true
    }

    private func follow(_ step: TopBar.Hold) {
        switch step {
        case .began:
            // Before the tap, because that opens the sheet.
            hold = MicHold()
            haptics.play(.threshold)
            tapMic()
            if !status.isInProgress { endHold() }
        case .moved(let distance):
            // Nothing is left to cancel once the dictation has stopped by itself.
            guard sheet != nil, hold?.move(by: distance) == true else { return }
            haptics.play(.threshold)
            updateHoldHint()
        case .lifted:
            guard let hold else { return }
            stopAlarm()
            endHold()
            // Once the dictation has stopped by itself, a finger that was on its way to cancel it throws nothing away.
            let cancels = hold.isCancelling && client?.holdsDictation != true
            haptics.play(cancels ? .cancel : .recordingDone)
            if cancels { cancel() } else { client?.finish(now: .now) }
            updateStatus()
        case .lost: endHold()
        }
    }

    private func endHold() {
        guard hold != nil else { return }
        hold = nil
        topBar.isHidden = isSheetOpen
        updateHoldHint()
    }

    private func updateHoldHint() {
        sheet?.show(hint: hold.map { $0.isCancelling ? .releaseToCancel : .swipeToCancel })
    }

    // MARK: The hidden keyboard test

    private func openTest() {
        guard testView == nil, !isSheetOpen else { return }
        // Before anything changes, so that this is the keyboard as it is while typing.
        let memory = ProcessMemory.current
        let highestMemory = ProcessMemory.highest
        let isAppSessionLive = client?.isSessionLive(now: .now) ?? false
        let testView = KeyboardTestView()
        testView.onTouchDown = { [weak self] in self?.haptics.press($0) }
        testView.onClose = { [weak self] in self?.closeTest() }
        testView.onInsert = { [weak self] in
            self?.closeTest()
            self?.insertDictation($0)
            self?.haptics.play(.inserted)
            self?.updateStatus()
        }
        self.testView = testView
        place(testView, below: view.topAnchor)
        grid?.removeFromSuperview()
        grid = nil
        topBar.isHidden = true
        UIAccessibility.post(notification: .screenChanged, argument: nil)

        let previous = test
        test = Task { [weak testView] in
            await previous?.value
            guard !Task.isCancelled else { return }
            let recording = await MicrophoneTest.record()
            guard !Task.isCancelled else { return }
            testView?.show(
                KeyboardTestReport(
                    recording: recording, memory: memory, highestMemory: highestMemory,
                    isAppSessionLive: isAppSessionLive, device: Hardware.identifier,
                    system: UIDevice.current.systemVersion))
        }
    }

    /// Also turns the microphone off if the test still runs.
    private func closeTest() {
        guard let testView else { return }
        test?.cancel()
        testView.removeFromSuperview()
        self.testView = nil
        topBar.isHidden = false
        showKeys()
        if isOnScreen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    // MARK: Following the recording

    private func tick() {
        tickCount += 1
        if case .dictation(.recording) = status, let reading = client?.level(after: lastLevelAt) {
            lastLevelAt = reading.writtenAt
            sheet?.hear(reading.level)
        }
        if tickCount.isMultiple(of: Self.ticksPerRefresh) { refresh() }
    }

    /// Runs only while there is something to follow.
    private func updateTicker() {
        guard isOnScreen, status.isInProgress else {
            ticker?.invalidate()
            ticker = nil
            return
        }
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    // MARK: Text

    /// The field of the app. Nothing else may ask iOS for it, because iOS can be replacing it just then. Ask again after
    /// each `await`, because a copy of it does not wait.
    private var field: any UITextDocumentProxy {
        waitForField()
        return textDocumentProxy
    }

    /// Whether the keyboard needs a globe of its own. iOS answers from what it knows about the field.
    private var needsGlobe: Bool {
        waitForField()
        return needsInputModeSwitchKey
    }

    private func waitForField() {
        let rest = fieldArrival.rest(at: ProcessInfo.processInfo.systemUptime)
        if rest > 0 { Thread.sleep(forTimeInterval: rest) }
    }

    /// The SDK says that `documentIdentifier` is never nil. It is, for a moment, while the text changes or the
    /// field goes away, and reading it as a Swift property then ends the keyboard. This asks the same public
    /// property in a way that allows nil.
    private var fieldID: UUID? {
        let selector = #selector(getter: UITextDocumentProxy.documentIdentifier)
        guard field.responds(to: selector) else { return nil }
        return field.perform(selector)?.takeUnretainedValue() as? UUID
    }

    private var cursor: CursorContext {
        let proxy = field
        return CursorContext(
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput,
            hasSelection: !(proxy.selectedText ?? "").isEmpty, field: fieldID)
    }

    /// Where Return sends or searches, a line break could do the same. Only the user may press Return.
    private var returnActs: Bool { (field.returnKeyType ?? .default) != .default }

    /// The text of the latest dictation, by itself or on a tap.
    ///
    /// - Parameter isNews: the recording ended early, and no tap has asked for its text.
    private func insertResult(_ text: String, isNews: Bool) {
        // Before the text, because iOS may report the change before `insertText` returns, and the keyboard then looks at the
        // files again.
        if isNews { insertedText = text }
        let isAlarming = stoppedSheet.inserted(
            isNews: isNews, length: client?.recordedLength(now: .now), now: .now)
        // The sheet has said it, or says it now.
        notice.inserted(wasCutOff: client?.wasCutOff == true && !isNews && client?.saidThatItStopped != true)
        insertDictation(text, isNews: isNews)
        if isAlarming { startAlarm() }
        // One feeling at a time.
        if alarm == nil { haptics.play(.inserted) }
    }

    private func insertDictation(_ text: String, isNews: Bool = false) {
        // Each panel has keys of its own.
        for keys in [grid, emojiPanel?.keys, clipboardView?.keys] { keys?.giveUpDelete() }
        let context = cursor
        var text = returnActs ? InsertionSpacing.onOneLine(text) : text
        if field.capitals != .none {
            text = InsertionSpacing.capitalizingSentenceStart(text, before: context.before)
        }
        let fitted = InsertionSpacing.fit(text, before: context.before, after: context.after)
        insert(fitted, before: context.before) { $0.record(fitted, insertedAt: context) }
        // The sheet says it, and more.
        guard !isNews else { return }
        sheet?.showInserted(text)
        stoppedView?.showInserted(text)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Inserted: \(fitted)"))
    }

    private func insert(_ text: String, before: String, record: (inout LastInsertion) -> Void) {
        // First, because iOS may report the change before `insertText` returns.
        record(&lastInsertion)
        automaticChange.forget()
        field.insertText(text)
        textChanged(from: before, inserting: text)
        // Of several quick insertions, only the last one can be undone.
        undoCheck?.cancel()
        undoCheck = Task { [weak self] in
            // The field needs a moment before it shows the new text. Without proof, there is no undo.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let self, !lastInsertion.isEmpty,
                lastInsertion.deletionCount(in: cursor) == nil
            else { return }
            lastInsertion.clear()
            updateStatus()
        }
    }

    private func undo() {
        let cursor = cursor
        guard let count = lastInsertion.deletionCount(in: cursor) else {
            haptics.play(.failed)
            return lastInsertion.clear()
        }
        lastInsertion.clear()
        automaticChange.forget()
        deleteBackward(count)
        textChanged(from: cursor.before, deleting: count)
    }

    /// Shift follows what the keyboard does to the text at once. iOS reports it later.
    ///
    /// - Parameter before: the text before the cursor until now. Nil if nobody has read it.
    private func textChanged(from before: String?, deleting deleted: Int = 0, inserting text: String = "") {
        shift.textChanged(
            from: before, deleting: deleted, inserting: text, capitals: field.capitals,
            at: ProcessInfo.processInfo.systemUptime)
        showShift()
        guard !text.isEmpty else { return checkReturnKeySoon() }
        for keys in returnKeys { keys.isReturnEnabled = true }
    }

    /// On an iPhone, iOS reports that the last character is gone while `hasText` still says yes, and then says nothing
    /// more. Return would stay active in an empty field.
    private func checkReturnKeySoon() {
        guard field.enablesReturnKeyAutomatically == true else { return }
        returnCheck?.cancel()
        returnCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.updateKeyLooks()
        }
    }

    /// Some apps want no Return while the field is empty.
    private var isReturnEnabled: Bool {
        field.enablesReturnKeyAutomatically != true || field.hasText
    }

    /// Writes into the app, or into the search while there is one.
    ///
    /// - Parameter isExact: a quote or a hyphen stays as it is.
    private func press(_ key: Key, isExact: Bool = false) {
        if search == nil { pressInApp(key, isExact: isExact) } else { pressInSearch(key) }
    }

    private func pressInApp(_ key: Key, isExact: Bool = false) {
        // Read once, because the field is in another process.
        let before = field.documentContextBeforeInput
        // The key may still be grey although a text has just come, and the other way round.
        if key == .enter, before?.isEmpty ?? true, !isReturnEnabled { return }
        let space = automaticSpace.meets(key, before: before)
        lastInsertion.clear()
        dismissNotice()
        if key != .space { doubleSpace.reset() }
        switch key {
        case .character(let text):
            write(
                shift.type(text), deleting: space == .hasToGo ? 1 : 0, isExact: isExact, before: before)
        case .space: typeSpace(isThere: space == .isAlreadyThere, before: before)
        case .enter: write("\n", before: before)
        case .delete: delete(before: before)
        // `liftShift` ends it.
        case .shift: shift.press(at: ProcessInfo.processInfo.systemUptime)
        case .layer(let layer): show(layer)
        case .globe: break
        }
        // As on Apple's keyboard, a space, Return or an apostrophe leads back from the numbers and symbols.
        if key.leadsToLetters { leaveNumbers() }
        showShift()
        updateStatus()
    }

    /// Types what a key stands for. If that finishes a word which the keyboard writes differently, the word changes first.
    ///
    /// - Parameters:
    ///   - deleted: how many characters go before that. It is a space, so the key then finishes no word.
    ///   - isExact: a quote or a hyphen stays as it is.
    private func write(
        _ text: String, deleting deleted: Int = 0, isExact: Bool = false, before: String?
    ) {
        let (text, hyphens) = isExact ? (text, 0) : punctuated(text, before: before)
        let change = change(endedBy: text, deleting: deleted, hyphens: hyphens, before: before)
        let deletions = deleted + hyphens + (change?.deletions ?? 0)
        deleteBackward(deletions)
        // Two steps, because an app that sends on Return waits for a line break of its own.
        if let change { field.insertText(change.text) }
        field.insertText(text)
        // Where Return sends or searches, only iOS knows what is there afterwards.
        if text == "\n", returnActs {
            endMessage()
            return textChanged(from: before)
        }
        textChanged(from: before, deleting: deletions, inserting: (change?.text ?? "") + text)
    }

    /// Curly quotes, and a dash in place of the second hyphen.
    private func punctuated(_ text: String, before: String?) -> (text: String, deletions: Int) {
        guard SmartPunctuation.mayChange(text) else { return (text, 0) }
        let known = shift.known(before, at: ProcessInfo.processInfo.systemUptime)
        let typed = punctuation.typed(text, before: known)
        // With a selection, a delete would take that and not the first hyphen.
        return typed.deletions > 0 && cursor.hasSelection ? (text, 0) : typed
    }

    private var punctuation: SmartPunctuation {
        hasSmartPunctuation
            ? field.smartPunctuation : SmartPunctuation(hasQuotes: false, hasDashes: false)
    }

    /// - Parameters:
    ///   - deleted: how many characters the key deletes first.
    ///   - hyphens: the same, for a hyphen that turns into a dash.
    private func change(endedBy text: String, deleting deleted: Int, hyphens: Int, before: String?)
        -> AutomaticChange.Change?
    {
        let proxy = field
        // Nothing of a password stays in memory.
        automaticChange.typing.isPrivate = !mayLearn
        // The app has sent the message. Shift knows which reports of iOS are only late. If there still is text, it may
        // also be a moment in which iOS shows nothing, and then nobody knows which words are finished.
        if shift.showsNothing, before?.isEmpty ?? true {
            if proxy.hasText { automaticChange.forget() } else { endMessage() }
            automaticChange.typing.isPrivate = !mayLearn
        }
        automaticChange.deleted(hyphens)
        let found = automaticChange.change(
            endedBy: text, before: before, capitals: proxy.capitals, text: words.automaticText)
        automaticChange.deleted(deleted)
        let known = shift.known(before, at: ProcessInfo.processInfo.systemUptime)
        automaticChange.typed(
            text, before: known.map { String($0.dropLast(deleted + hyphens)) }, capitals: proxy.capitals)
        // Also if nothing changes, the word before this one is finished now.
        defer { memory?.learn(automaticChange.typing.finishedWords(before: before)) }
        guard let found else { return nil }
        let cursor = cursor
        guard AutomaticChange.isPossible(at: cursor) else { return nil }
        automaticChange.record(found, at: cursor)
        return found
    }

    private func delete(before: String?) {
        let cursor = cursor
        beforeDelete = cursor
        guard let old = automaticChange.takeBack(at: cursor) else {
            if cursor.hasSelection { automaticChange.forget() } else { automaticChange.deleted() }
            field.deleteBackward()
            return textChanged(from: before, deleting: cursor.hasSelection ? 0 : 1)
        }
        deleteBackward(old.deletions)
        field.insertText(old.typed)
        // A swipe that starts here removes the word that has come back, as if only the space had gone.
        beforeDelete?.before = cursor.before.dropLast(old.deletions) + old.typed + " "
        textChanged(from: before, deleting: old.deletions, inserting: old.typed)
    }

    private func showShift() { grid?.shift = (search?.shift ?? shift).mode }

    private func liftShift(isTap: Bool) {
        guard search == nil else {
            search?.liftShift(isTap: isTap)
            return showShift()
        }
        shift.lift(isTap: isTap)
        showShift()
        updateWords()
    }

    private func lockShift() {
        if search == nil { shift.lock() } else { search?.lockShift() }
        showShift()
    }

    private func repeatDelete(tick: Int) {
        guard search == nil else { return repeatDeleteInSearch(tick: tick) }
        let before = field.documentContextBeforeInput
        let count = DeleteRepeat.count(tick: tick, before: before)
        guard count > 0 else { return }
        automaticChange.deleted(count)
        // Once the field is empty, the finger feels that nothing happens any more.
        if field.hasText { haptics.press(.init(repeatOfDelete: tick)) }
        deleteBackward(count)
        textChanged(from: before, deleting: count)
    }

    /// A swipe to the left on delete. The first character went when the finger landed.
    private func deleteRestOfWord() {
        guard search == nil else { return deleteRestOfWordInSearch() }
        guard let beforeDelete else { return }
        haptics.play(.deleteWord)
        let count = DeleteRepeat.restOfWord(
            before: beforeDelete.before, hadSelection: beforeDelete.hasSelection)
        automaticChange.deleted(count)
        deleteBackward(count)
        // iOS may have reported it by now, so what is there now does not count.
        textChanged(
            from: beforeDelete.hasSelection ? beforeDelete.before : String(beforeDelete.before.dropLast()),
            deleting: count)
    }

    private func deleteBackward(_ count: Int) {
        for _ in 0..<count { field.deleteBackward() }
    }

    /// A suggested word. The finger felt its place when it landed.
    private func type(_ word: SuggestedWord) {
        let cursor = cursor
        // The cursor has just moved somewhere else. The words follow it.
        guard let edit = word.edit(at: cursor) else { return updateWords() }
        var isKept = false
        if case .typed = word.kind { isKept = true }
        carryOut(edit, at: cursor, isKept: isKept)
    }

    /// A suggested emoji. It takes the place of a whole word, so a text that is a letter late would leave a piece of it.
    private func type(_ emoji: SuggestedEmoji) {
        var cursor = cursor
        let time = ProcessInfo.processInfo.systemUptime
        cursor.before = shift.known(field.documentContextBeforeInput, at: time) ?? ""
        guard let edit = emoji.edit(at: cursor) else { return updateWords() }
        emojiMemory.use(emoji.text, of: emoji.emoji)
        if mayLearn { memory?.learn(TypedWords(emoji)) }
        carryOut(edit, at: cursor)
    }

    /// - Parameter isKept: it is the word as it was typed.
    private func carryOut(_ edit: SuggestedWord.Edit, at cursor: CursorContext, isKept: Bool = false) {
        lastInsertion.clear()
        automaticChange.typing.isPrivate = !mayLearn
        automaticChange.tapped(edit, at: cursor, isKept: isKept, capitals: field.capitals)
        memory?.learn(automaticChange.typing.finishedWords(before: cursor.before))
        dismissNotice()
        doubleSpace.reset()
        deleteBackward(edit.deletions)
        field.insertText(edit.insertion)
        if edit.steps > 0 { field.adjustTextPosition(byCharacterOffset: edit.steps) }
        automaticSpace = AutomaticSpace(after: edit, before: cursor.before)
        textChanged(
            from: cursor.before, deleting: edit.deletions,
            inserting: edit.insertion + cursor.after.prefix(edit.steps))
        // As after the space bar.
        leaveNumbers()
        updateStatus()
    }

    private var emojiMemory: EmojiMemory {
        get { EmojiMemory(data: UserDefaults.standard.data(forKey: DefaultsKey.emoji)) }
        set { UserDefaults.standard.set(newValue.data, forKey: DefaultsKey.emoji) }
    }

    private var wordContext: WordContext? {
        guard isOnScreen, field.wantsWords, !field.isPrivate else { return nil }
        return WordContext(
            cursor, isFinished: !lastInsertion.isEmpty,
            capitals: shift.isTakenBack ? .none : field.capitals, shift: shift.mode,
            hasText: field.hasText)
    }

    /// The words above the keys follow the text a moment later.
    private func updateWords() {
        guard isOnScreen else { return }
        topBar.hasWords = field.wantsWords
        words.textChanged()
    }

    /// - Parameter isThere: a suggested word brought its space along. A second quick tap still makes the full stop.
    private func typeSpace(isThere: Bool, before: String?) {
        let isFullStop = doubleSpace.tap(at: ProcessInfo.processInfo.systemUptime, before: before)
        if isThere { return textChanged(from: before) }
        write(isFullStop ? ". " : " ", deleting: isFullStop ? 1 : 0, before: before)
    }

    private func moveCursor(by offset: Int) {
        guard search == nil else { return moveCursorInSearch(by: offset) }
        field.adjustTextPosition(byCharacterOffset: offset)
    }

    /// iOS replaces the field after this, on another thread, and then calls `textDidChange`.
    override func textWillChange(_ textInput: (any UITextInput)?) {
        super.textWillChange(textInput)
        fieldArrival.begin(at: ProcessInfo.processInfo.systemUptime)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        fieldArrival.end()
        super.textDidChange(textInput)
        contextChanged()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        contextChanged()
    }

    private func contextChanged() {
        guard isOnScreen else { return }
        let cursor = cursor
        lastInsertion.contextChanged(to: cursor)
        followField(cursor)
        automaticChange.typing.isPrivate = !mayLearn
        automaticChange.typing.see(cursor)
        updateKeyLooks()
        // The user may have moved to the field that waits for a result.
        refresh()
    }

    /// iOS reports the text, the cursor or another field, which starts with its own keys.
    private func followField(_ cursor: CursorContext) {
        // iOS says nothing about the field for a moment while text changes, and the keys must not change then.
        if cursor.field != nil { followKind() }
        let isNewField = shift.follow(
            cursor, hasText: { field.hasText }, capitals: field.capitals,
            at: ProcessInfo.processInfo.systemUptime)
        if isNewField {
            words.fieldChanged()
            endMessage()
            if search != nil { closeEmoji() }
            startWithHome()
        }
        showShift()
    }

    /// Other fields have other keys. A finger that is still down then types nothing, because its key may be gone.
    private func followKind() {
        let kind = field.fieldKind
        guard kind != fieldKind else { return }
        fieldKind = kind
        if !kind.hasEmoji { closeEmoji() }
        // The letters of a search are not for the app.
        guard search == nil else { return }
        grid?.releaseAll()
        layer = home
        grid?.layout = keys(of: layer)
    }

    /// The keys that the field starts with.
    private var home: KeyLayer { search == nil ? fieldKind.home : FieldKind.text.home }

    private func startWithHome() { if layer != home { show(home) } }

    // MARK: Views

    /// What a dictation puts in front of the keys.
    private enum Front {
        case nothing
        /// Exactly as long as it runs.
        case listening
        case stopped(StoppedSheet.Page)
    }

    private var front: Front {
        if let page = stoppedSheet.page { return .stopped(page) }
        // After "Later", the app can still write the text behind the keys.
        return status.isInProgress && client?.stopped == nil ? .listening : .nothing
    }

    private var isSheetOpen: Bool { sheet != nil || stoppedView != nil }

    private func updateSheet() {
        switch front {
        case .nothing:
            guard let old: UIView = sheet ?? stoppedView else { break }
            forgetSheets()
            endHold()
            bringKeysBack(from: old)
        case .listening: openSheet()
        case .stopped(let page): openStoppedSheet(page)
        }
        // Nobody looks for new copies behind it.
        clipboard?.isCovered = isSheetOpen
    }

    /// The next one is in front already, or the keys are.
    private func forgetSheets(but front: UIView? = nil) {
        if let sheet, sheet !== front {
            self.sheet = nil
            UserDefaults.standard.set(!sheet.hasWords, forKey: DefaultsKey.hadNoWords)
        }
        if let stoppedView, stoppedView !== front {
            self.stoppedView = nil
            insertedText = nil
            stopAlarm()
        }
    }

    /// The other sheet, or the keys, make room for a sheet.
    private func bringUp(sheet front: UIView, from old: UIView?, firstElement: UIView) {
        closeTest()
        closeEmoji()
        closeClipboard()
        grid?.stopWaiting()
        holdRow.close()
        place(front, below: view.topAnchor)
        view.layoutIfNeeded()
        if let old {
            replace(old, with: front)
        } else {
            change(to: front) { [weak self] in self?.removeKeys() }
        }
        if isOnScreen {
            // The sheet has no content yet. VoiceOver looks for the button after this change.
            Task { UIAccessibility.post(notification: .screenChanged, argument: firstElement) }
        }
    }

    /// Behind a sheet, the keys need no memory. The user may have closed it again already.
    private func removeKeys() {
        guard isSheetOpen else { return }
        grid?.removeFromSuperview()
        grid = nil
        // A finger that holds the microphone button needs it to stay. It cannot be seen any more.
        topBar.isHidden = hold == nil
    }

    private func openStoppedSheet(_ page: StoppedSheet.Page) {
        guard stoppedView == nil else { return }
        let stoppedView = StoppedSheetView(
            globe: needsGlobe ? makeGlobe(color: Theme.secondaryText) : nil,
            appName: identity?.displayName ?? "")
        stoppedView.onLanding = { [weak self] in
            self?.stopAlarm()
            return self?.stoppedSheet.accepts(now: .now) ?? false
        }
        stoppedView.onTouchDown = { [weak self] in self?.haptics.press($0) }
        stoppedView.onTap = { [weak self] in self?.tapStopped($0) }
        show(page, in: stoppedView)
        self.stoppedView = stoppedView
        bringUp(sheet: stoppedView, from: sheet, firstElement: stoppedView.firstElement)
        forgetSheets(but: stoppedView)
    }

    private func show(_ page: StoppedSheet.Page, in stoppedView: StoppedSheetView) {
        let words =
            switch page.words {
            case .heard: client?.words
            case .waitingText: client?.waitingText
            case .insertedText: insertedText
            }
        let before = stoppedView.spoken
        stoppedView.show(page, words: words, animated: animatesChanges)
        if isOnScreen, let spoken = stoppedView.spoken, spoken != before { announce(spoken, isUrgent: true) }
    }

    private func openSheet() {
        guard sheet == nil else { return }
        let sheet = ListeningSheetView(
            globe: needsGlobe ? makeGlobe(color: Theme.secondaryText) : nil,
            hasWords: !UserDefaults.standard.bool(forKey: DefaultsKey.hadNoWords))
        sheet.acceptsTouch = { [weak self] in self?.stoppedSheet.accepts(now: .now) ?? false }
        sheet.onTouchDown = { [weak self] in self?.haptics.press($0) }
        // A finger can land before the dictation stops by itself, and lift after that. What it meant is not here any more.
        sheet.onCancel = { [weak self] in if self?.sheet != nil { self?.cancel() } }
        sheet.onDone = { [weak self] in if self?.sheet != nil { self?.tapMic() } }
        sheet.use(metrics)
        self.sheet = sheet
        updateHoldHint()
        bringUp(sheet: sheet, from: stoppedView, firstElement: sheet.firstElement)
        forgetSheets(but: sheet)
    }

    /// Lets a panel take the place of the keys and the bar above them. It has its size already.
    ///
    /// - Parameter isOpen: whether the panel is still the one in front. The user may have closed it before it had
    ///   arrived.
    private func bringUp(_ panel: UIView, isOpen: @escaping () -> Bool) {
        change(to: panel) { [weak self] in
            guard let self, isOpen() else { return }
            grid?.removeFromSuperview()
            grid = nil
            topBar.isHidden = true
        }
        if isOnScreen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    private func bringKeysBack(from front: UIView) {
        topBar.isHidden = false
        if grid == nil {
            showKeys()
            setAway(true, for: front)
        }
        front.isUserInteractionEnabled = false
        front.accessibilityElementsHidden = true
        view.layoutIfNeeded()
        changeBack(from: front)
        if isOnScreen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    /// The keys step back, the sheet or a panel comes up from below, and for the sheet the microphone turns into the
    /// check mark.
    private func change(to front: UIView, completion: @escaping () -> Void) {
        guard animatesChanges else {
            setAway(true, for: front)
            return completion()
        }
        front.alpha = 0
        if !Motion.isReduced { front.transform = CGAffineTransform(translationX: 0, y: 12) }
        (front as? ListeningSheetView)?.morphDone(from: topBar.micFrame(in: view), in: view)
        Motion.ease(0.26) {
            front.alpha = 1
            front.transform = .identity
        } completion: {
            completion()
        }
        Motion.ease(0.16) { self.setAway(true, for: front) }
    }

    /// One sheet takes the place of the other. The keys stay away.
    private func replace(_ old: UIView, with new: UIView) {
        old.isUserInteractionEnabled = false
        old.accessibilityElementsHidden = true
        guard animatesChanges else { return old.removeFromSuperview() }
        if let old = old as? ListeningSheetView, let new = new as? StoppedSheetView {
            new.takeOver(from: old)
        } else {
            new.alpha = 0
            Motion.ease(0.26) { new.alpha = 1 }
        }
        Motion.ease(0.16) {
            old.alpha = 0
        } completion: {
            old.removeFromSuperview()
        }
    }

    /// The same way back.
    private func changeBack(from front: UIView) {
        guard animatesChanges else {
            setAway(false, for: front)
            return front.removeFromSuperview()
        }
        if let sheet = front as? ListeningSheetView {
            topBar.morphMic(from: sheet.doneFrame(in: topBar))
            // The words leave in front of the keys.
            view.bringSubviewToFront(sheet)
            sheet.leave { sheet.removeFromSuperview() }
        } else if let stoppedView = front as? StoppedSheetView {
            view.bringSubviewToFront(stoppedView)
            stoppedView.leave { stoppedView.removeFromSuperview() }
        } else {
            Motion.stepBack(front).addCompletion { _ in front.removeFromSuperview() }
        }
        Motion.ease(0.25) { self.setAway(false, for: front) }
    }

    /// Hides the keys and the bar above them without letting go of a finger that is on them.
    private func setAway(_ isAway: Bool, for front: UIView) {
        topBar.alpha = isAway ? 0 : 1
        grid?.alpha = isAway ? 0 : 1
        grid?.transform = isAway && !Motion.isReduced ? .init(scaleX: 0.965, y: 0.965) : .identity
        surface.setEven(isAway && (front is ListeningSheetView || front is StoppedSheetView))
    }

    /// Behind an open Row, the keys and the bar above them are half as strong. So are the emoji.
    private func setBack(_ isBack: Bool) {
        Motion.ease(0.18) {
            self.topBar.alpha = isBack ? 0.5 : 1
            self.grid?.alpha = isBack ? 0.5 : 1
            self.emojiPanel?.alpha = isBack ? 0.5 : 1
            self.clipboardView?.setBack(isBack)
        }
    }

    private func showKeys() {
        layer = home
        shift.startOver()
        let grid = makeGrid(keys(of: layer))
        self.grid = grid
        showShift()
        place(grid, below: topBar.bottomAnchor)
        updateKeyLooks()
    }

    /// - Parameter keepsShift: the letters were only away for a moment, and shift is as it was. Otherwise it starts over
    ///   with them, and caps lock ends.
    private func show(_ newLayer: KeyLayer, keepsShift: Bool = false) {
        guard newLayer != .emoji else { return openEmoji() }
        layer = newLayer
        if newLayer == .letters, !keepsShift {
            if search == nil { shift.startOver() } else { search?.startShiftOver() }
        }
        showShift()
        grid?.layout = keys(of: newLayer)
        // Only the panel has an ABC that leads out of it. In the search, it brings the letters back.
        if search == nil { closeEmoji() }
    }

    /// The letters come back from the numbers and symbols, and in a field for numbers 123. The emoji stay.
    private func leaveNumbers() {
        if layer == .numbers || layer == .symbols { startWithHome() }
    }

    private func keys(of layer: KeyLayer) -> KeyLayout {
        let kind = search == nil ? fieldKind : .text
        // On its side, a pad would have its middle column where no thumb reaches, so there it is 123.
        if case .digits(let sign) = kind, metrics.isUpright {
            return .pad(sign: sign, showsGlobe: needsGlobe)
        }
        return .qwerty(
            layer, showsGlobe: needsGlobe,
            money: MoneySign(currency: Locale.current.currency?.identifier), field: kind,
            endings: WebEndings(region: Locale.current.region?.identifier))
    }

    private func makeGrid(_ layout: KeyLayout) -> KeyGridView {
        let grid = KeyGridView(
            layout: layout,
            // There is no globe below a panel.
            globeControl: layout.layer != nil || layout.isPad ? makeGlobe(color: Theme.text) : nil,
            holdRow: holdRow)
        grid.metrics = metrics
        grid.hasTrackpad = search == nil || emojiPanel?.searchText.hasCursor == true
        grid.onTouchDown = { [weak self] in self?.haptics.press(.init($0)) }
        grid.onKey = { [weak self] in self?.press($0) }
        grid.onExact = { [weak self] in self?.press(.character($0), isExact: true) }
        grid.onShiftLift = { [weak self] in self?.liftShift(isTap: $0) }
        grid.onGoBack = { [weak self] layer, isDone in
            guard let self, layer != self.layer else { return }
            show(layer, keepsShift: !isDone)
        }
        grid.onCapsLock = { [weak self] in self?.lockShift() }
        grid.onEscape = { [weak self] in
            guard let self, search != nil else { return false }
            closeSearch()
            return true
        }
        grid.onDeleteRepeat = { [weak self] in self?.repeatDelete(tick: $0) }
        grid.onDeleteWord = { [weak self] in self?.deleteRestOfWord() }
        grid.onCursorStart = { [weak self] in
            guard let self else { return }
            haptics.play(.trackpad)
            // The cursor of the app stays where it is.
            guard search == nil else { return }
            lastInsertion.clear()
            automaticSpace = AutomaticSpace()
            automaticChange.forget()
            updateStatus()
        }
        grid.onCursorMove = { [weak self] in self?.moveCursor(by: $0) }
        return grid
    }

    /// A tap switches to the next keyboard, and a long press shows the list. iOS does both.
    private func makeGlobe(color: UIColor) -> UIButton {
        let globe = UIButton(configuration: .plain())
        globe.configuration?.image = .symbol("globe", size: 18, weight: .regular)
        globe.configuration?.baseForegroundColor = color
        globe.accessibilityLabel = String(localized: "Next keyboard")
        globe.accessibilityIdentifier = "globe-key"
        globe.onTouchDown { [weak self] in
            self?.stopAlarm()
            self?.haptics.press(.functionKey)
        }
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return globe
    }

    private func updateGlobe() {
        guard let grid, grid.layout.keys.contains(.globe) != needsGlobe else { return }
        grid.layout = keys(of: layer)
    }

    private func place(_ content: UIView, below top: NSLayoutYAxisAnchor) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: top),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// Kept here too: the first keys appear before a file of the app is read, and without Full Access none is read.
    private var splitsKeys: Bool {
        get { !UserDefaults.standard.bool(forKey: DefaultsKey.keepsKeysTogether) }
        set { UserDefaults.standard.set(!newValue, forKey: DefaultsKey.keepsKeysTogether) }
    }

    /// Kept here for the same reason.
    private var hasGraphiteKeys: Bool {
        get { UserDefaults.standard.bool(forKey: DefaultsKey.hasGraphiteKeys) }
        set { UserDefaults.standard.set(newValue, forKey: DefaultsKey.hasGraphiteKeys) }
    }

    /// And for this one.
    private var hasSmartPunctuation: Bool {
        get { !UserDefaults.standard.bool(forKey: DefaultsKey.keepsPunctuationPlain) }
        set { UserDefaults.standard.set(!newValue, forKey: DefaultsKey.keepsPunctuationPlain) }
    }

    private func followKeys(of client: DictationClient) {
        if let isSmart = client.hasSmartPunctuation, isSmart != hasSmartPunctuation {
            hasSmartPunctuation = isSmart
            updateKeyLooks()
        }
        if let splits = client.splitsKeys, splits != splitsKeys { splitsKeys = splits }
        if let isGraphite = client.hasGraphiteKeys, isGraphite != hasGraphiteKeys {
            hasGraphiteKeys = isGraphite
        }
        updateMetrics()
    }

    private func updateMetrics() {
        let onItsSide: KeyboardMetrics = splitsKeys ? .split : .onItsSide
        let screen = UIScreen.main.bounds
        var metrics =
            traitCollection.verticalSizeClass == .compact
            ? onItsSide : .upright(width: min(screen.width, screen.height))
        metrics.hasDepth = hasGraphiteKeys
        // Everything starts upright.
        guard metrics != self.metrics else { return }
        self.metrics = metrics
        // First, because it says how high the keyboard is.
        emojiPanel?.use(metrics)
        updateHeight(animated: false)
        topBarHeight?.constant = metrics.topBar
        surface.use(metrics)
        topBar.use(metrics)
        grid?.metrics = metrics
        if case .digits = fieldKind, search == nil {
            layer = home
            grid?.layout = keys(of: layer)
        }
        clipboardView?.use(metrics)
        sheet?.use(metrics)
    }

    /// The emoji make the keyboard higher. The keys and the bar above them stay where they
    /// are on the screen and keep their size, whenever iOS gives the keyboard its new height. So as long as the height
    /// may still change, the bar hangs on the bottom of the keyboard and not on its top.
    private func updateHeight(animated: Bool) {
        emojiPanel?.updateHeight()
        heightConstraint?.constant = emojiPanel?.neededHeight ?? metrics.height
        topBarAboveKeys?.constant = metrics.topBar - metrics.height
        if emojiPanel != nil {
            topBarAtTop?.isActive = false
            topBarAboveKeys?.isActive = true
        }
        heightChanges += 1
        guard animated else { return letTopBarFollow() }
        let change = heightChanges
        Motion.ease(0.26) {
            self.view.superview?.layoutIfNeeded()
            self.view.layoutIfNeeded()
        } completion: { [weak self] in
            // An earlier animation ends while a later one still runs.
            guard let self, change == heightChanges else { return }
            letTopBarFollow()
        }
    }

    /// Not if the emoji are open, or open again by now.
    private func letTopBarFollow() {
        guard emojiPanel == nil else { return }
        topBarAboveKeys?.isActive = false
        topBarAtTop?.isActive = true
    }

    /// Return, and the keys for quotes.
    private func updateKeyLooks() {
        grid?.hasSmartQuotes = search == nil && punctuation.hasQuotes
        // The one of the search does not depend on the app.
        if search != nil {
            grid?.returnKey = .done
            grid?.isReturnEnabled = true
            return
        }
        let type = field.returnKeyType ?? .default
        let isEnabled = isReturnEnabled
        for keys in returnKeys {
            keys.returnKey = type
            keys.isReturnEnabled = isEnabled
        }
    }

    private var returnKeys: [KeyGridView] { [grid, clipboardView?.keys].compactMap(\.self) }

    private var canOpenApp: Bool { !isOpeningRefused && client?.link(to: .customize) != nil }

    private func updateStatus() {
        let previous = status
        let wasListening = sheet != nil
        if let client {
            status = .dictation(client.state)
            if stoppedSheet.follow(client.state, client.stopped, now: .now) { startAlarm() }
        } else {
            stoppedSheet = StoppedSheet()
        }
        updateTicker()
        followNotice()
        updateSheet()
        let message = message
        sheet?.show(sheetContent, words: client?.words, title: message.title, animated: animatesChanges)
        if let page = stoppedSheet.page, let stoppedView { show(page, in: stoppedView) }
        topBar.show(
            status, isLive: client?.isSessionLive(now: .now) ?? false,
            holdsDictation: client?.holdsDictation ?? false, message: message)
        topBar.show(middle(for: message), animated: animatesChanges)
        // During a dictation, the sheet is in front of them.
        if !isSheetOpen { updateWords() }

        guard isOnScreen else { return }
        if stoppedSheet.page != nil {
            // The app died after the check mark. Nobody speaks any more, so once is enough.
            if wasListening, animatesChanges, alarm == nil { haptics.play(.failed) }
            return
        }
        // The elapsed time changes ten times a second. Only a new step is worth saying.
        guard previous != status else { return }
        if status.isFailure { haptics.play(.failed) }
        // Of a dictation that the user has put aside, only the text is news.
        let isTextWaiting = if case .dictation(.resultWaiting) = status { true } else { false }
        if client?.stopped == nil || isTextWaiting { announce() }
    }

    private var sheetContent: ListeningSheetView.Content {
        switch status {
        case .dictation(.recording):
            .listening(elapsed: client?.elapsed(at: .now) ?? 0, isQuiet: client?.isQuiet ?? false)
        case .dictation(.transcribing): .transcribing
        default: .starting
        }
    }

    private func middle(for message: KeyboardStatus.Message) -> TopBar.Middle? {
        guard !isSheetOpen else { return nil }
        if notice.reason != nil {
            return .notice(
                message.title, spoken: message.spoken, tone: message.tone,
                opensApp: message.page != nil && canOpenApp)
        }
        if !lastInsertion.isEmpty { return .undo }
        switch client?.stopped?.barLine {
        case .writing: return .writing
        case .recordingSaved: return .recordingWaits(isSaved: true)
        case .getText: return .recordingWaits(isSaved: false)
        case .insert, nil: break
        }
        guard case .dictation(.resultWaiting(let mayBeInserted)) = status else { return nil }
        return .insertLast(mayBeInserted: mayBeInserted)
    }

    // MARK: Messages

    /// Each message goes away by itself.
    private func followNotice() {
        let previous = notice
        // What the sheet says, no message has to say again afterwards.
        notice.follow(stoppedSheet.page == nil ? status.state : nil, now: .now)
        startNoticeExpiry(since: previous)
    }

    private func startNoticeExpiry(since previous: KeyboardNotice) {
        guard notice.reason != nil, !notice.isWaitingForUser, notice != previous || noticeExpiry == nil
        else { return }
        noticeExpiry?.cancel()
        noticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(KeyboardNotice.duration))
            guard !Task.isCancelled, let self else { return }
            noticeExpiry = nil
            if notice.expire(now: .now) == .failure { client?.dismissFailure(now: .now) }
            updateStatus()
        }
    }

    private func dismissNotice() {
        isOpeningRefused = false
        client?.dismissFailure(now: .now)
        noticeExpiry?.cancel()
        noticeExpiry = nil
        notice.dismiss()
    }

    private var message: KeyboardStatus.Message {
        switch notice.reason {
        case .limitReached: KeyboardStatus.limitReached
        case .stoppedEarly: KeyboardStatus.stoppedEarly
        case .explanation, .failure, nil:
            status.message(
                appName: identity?.displayName ?? "",
                canOpenApp: EzraFeatureFlags.coldHandoffEnabled && !isOpeningRefused,
                isGettingReady: dictation?.isGettingReady ?? false)
        }
    }

    private func announce() {
        // Otherwise the change from the sheet to the keys would cut a failure off.
        announce(message.spoken, isUrgent: notice.reason != nil)
    }

    private func announce(_ text: String, isUrgent: Bool) {
        let priority = isUrgent ? UIAccessibilityPriority.high : .default
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(
                string: text, attributes: [.accessibilitySpeechAnnouncementPriority: priority]))
    }
}

// MARK: The emoji and their search

extension KeyboardViewController {
    private func openEmoji() {
        // A finger can still lift from a key that fades out below a sheet.
        guard emojiPanel == nil, !isSheetOpen else { return }
        grid?.stopWaiting()
        // The emoji need the most memory of all.
        dictation?.makeRoom()
        let panel = EmojiPanelView(
            memory: emojiMemory, keys: makeGrid(.emoji), holdRow: holdRow, place: emojiPlace,
            canHaveFocus: hasFullAccess)
        panel.onTouchDown = { [weak self] in self?.haptics.press($0) }
        panel.onFeel = { [weak self] in self?.haptics.play($0) }
        panel.onEmoji = { [weak self, weak panel] in
            // Also from a search.
            self?.pressInApp(.character($0))
            if let panel { self?.emojiMemory = panel.memory }
        }
        panel.onSearch = { [weak self] in self?.openSearch() }
        panel.onCross = { [weak self] in self?.tapCross() }
        panel.onSearchText = { [weak self] in self?.searchTextChanged() }
        panel.onClose = { [weak self] in
            if self?.search == nil { self?.show(.letters) } else { self?.closeSearch() }
        }
        panel.use(metrics)
        emojiPanel = panel
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        // It has its own height, and grows out of the top until the keyboard is as high.
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        view.layoutIfNeeded()
        updateHeight(animated: animatesChanges)
        bringUp(panel) { [weak self] in self?.emojiPanel === panel && self?.search == nil }
    }

    /// Nothing of the panel stays, apart from what it remembers, and nothing of a search.
    private func closeEmoji() {
        guard let panel = emojiPanel else { return }
        emojiPlace = panel.place
        emojiPanel = nil
        if search != nil {
            grid?.releaseAll()
            search = nil
            // The field fades out with its text, and must not keep the focus.
            panel.endEditing(true)
            // The keys are there already, and write into the app again.
            layer = home
            shift.startOver()
            grid?.hasTrackpad = true
            grid?.layout = keys(of: layer)
            showShift()
            updateKeyLooks()
        }
        updateHeight(animated: animatesChanges)
        bringKeysBack(from: panel)
    }

    /// The letters come back below the field, with a row of emoji between them.
    private func openSearch() {
        guard let panel = emojiPanel, search == nil else { return }
        holdRow.close()
        search = OwnField()
        panel.startSearch()
        // The keys of before, if the panel has only just come up.
        grid?.removeFromSuperview()
        topBar.isHidden = true
        showKeys()
        view.layoutIfNeeded()
        updateHeight(animated: animatesChanges)
        if let grid { Motion.comeUp(grid) }
        UIAccessibility.post(notification: .screenChanged, argument: panel.fieldElement)
    }

    /// Back to all emoji.
    private func closeSearch() {
        guard let panel = emojiPanel, search != nil else { return }
        // Before the keys would write into the app.
        grid?.releaseAll()
        search = nil
        if let grid {
            self.grid = nil
            grid.isUserInteractionEnabled = false
            grid.accessibilityElementsHidden = true
            Motion.stepBack(grid).addCompletion { _ in grid.removeFromSuperview() }
        }
        panel.endSearch(keys: makeGrid(.emoji))
        updateHeight(animated: animatesChanges)
        UIAccessibility.post(notification: .screenChanged, argument: panel.fieldElement)
    }

    private func pressInSearch(_ key: Key) {
        switch key {
        case .layer(.emoji): return closeSearch()
        case .layer(let layer): return show(layer)
        case .enter: return closeEmoji()
        case .globe: return
        case .character, .space, .delete, .shift:
            writeInSearch { search?.press(key, at: $0, time: $1) }
        }
        if key.leadsToLetters { leaveNumbers() }
        showShift()
    }

    /// - Parameter edit: what a key changes, from the cursor and the time.
    /// - Returns: false if it changes nothing.
    @discardableResult
    private func writeInSearch(_ edit: (CursorContext, TimeInterval) -> OwnField.Edit?) -> Bool {
        guard let text = emojiPanel?.searchText,
            let edit = edit(text.cursor, ProcessInfo.processInfo.systemUptime)
        else { return false }
        text.write(edit)
        return true
    }

    /// Through a key, the cross or something that iOS offers, such as Paste.
    private func searchTextChanged() {
        search?.textChanged(at: ProcessInfo.processInfo.systemUptime)
        showShift()
    }

    private func repeatDeleteInSearch(tick: Int) {
        if writeInSearch({ search?.repeatDelete(tick: tick, at: $0, time: $1) }) {
            haptics.press(.init(repeatOfDelete: tick))
        }
    }

    private func deleteRestOfWordInSearch() {
        haptics.play(.deleteWord)
        writeInSearch { search?.deleteRestOfWord(at: $0, time: $1) }
    }

    private func moveCursorInSearch(by offset: Int) {
        emojiPanel?.searchText.moveCursor(by: offset)
    }

    /// Empties the field, and closes the search if there is nothing to empty.
    private func tapCross() {
        guard let text = emojiPanel?.searchText, !text.written.isEmpty else { return closeSearch() }
        text.empty()
    }
}

// MARK: The clipboard

extension KeyboardViewController {
    private func openClipboard() {
        guard clipboardView == nil, emojiPanel == nil, testView == nil, !isSheetOpen else { return }
        // The panel covers the message. Undo stays, because nothing was typed.
        dismissNotice()
        grid?.stopWaiting()
        holdRow.close()
        let keys = makeGrid(.clipboard)
        keys.onKey = { [weak self] in
            // Every other key ends Undo.
            if $0 == .layer(.letters) { self?.closeClipboard() } else { self?.press($0) }
        }
        let panel = ClipboardView(
            keeper: clipboard, appName: identity?.displayName ?? "",
            offered: KeyboardShortcut.offered(
                canOpenApp: canOpenApp, showsKeyboardTest: client?.showsKeyboardTest ?? false),
            canOpenApp: canOpenApp, keys: keys, holdRow: holdRow)
        panel.onTouchDown = { [weak self] in self?.haptics.press($0) }
        panel.onFeel = { [weak self] in self?.haptics.play($0) }
        panel.onText = { [weak self] in self?.insertCopy($0) }
        panel.onClose = { [weak self] in self?.closeClipboard() }
        panel.onShortcut = { [weak self] in
            // The keys first: a message stands above them, and the test measures the keyboard as it is while typing.
            self?.closeClipboard()
            switch $0 {
            case .page(let page): self?.open(page)
            case .keyboardTest: self?.openTest()
            }
        }
        panel.use(metrics)
        clipboard?.onChange = { [weak panel] in panel?.update() }
        clipboardView = panel
        updateKeyLooks()
        place(panel, below: view.topAnchor)
        view.layoutIfNeeded()
        bringUp(panel) { [weak self] in self?.clipboardView === panel }
        clipboard?.open()
        updateStatus()
    }

    /// Nothing that was copied stays in memory.
    private func closeClipboard() {
        guard let panel = clipboardView else { return }
        clipboardView = nil
        clipboard?.onChange = nil
        clipboard?.close()
        bringKeysBack(from: panel)
    }

    /// What decides whether a new copy may join by itself.
    private var surroundings: ClipboardSurroundings {
        ClipboardSurroundings(ownCopy: client?.ownCopy, isFieldPrivate: field.isPrivate)
    }

    /// A copy has joined the history by itself, and the user has to see that. In an open panel, the new card is the sign.
    private func copyJoined() {
        guard isOnScreen else { return }
        if clipboardView == nil { topBar.showJoin(isCovered: isSheetOpen || emojiPanel != nil) }
        // VoiceOver reads the panel anyway while it opens.
        guard clipboard?.isOpening != true else { return }
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(
                string: String(localized: "Added to the clipboard"),
                attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.low]))
    }

    /// A tapped card. The panel stays, for the next one.
    private func insertCopy(_ text: String) {
        let context = cursor
        let fitted = InsertionSpacing.pasted(
            text, before: context.before, after: context.after, isProse: field.wantsWords,
            returnActs: returnActs)
        doubleSpace.reset()
        insert(fitted, before: context.before) { $0.recordCopy(fitted, insertedAt: context) }
        haptics.play(.clipInserted)
        updateStatus()
    }
}
