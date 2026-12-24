import EzraFormatting
import EzraIPC
import UIKit

/// Connects the views, the text field and the dictation client. The rules are in the packages.
final class KeyboardViewController: UIInputViewController {
    private enum DefaultsKey {
        /// Written by earlier builds, and read by nobody now.
        static let unused = ["dictationMode", "appDefaultMode", "appearance"]
        /// The last emoji and the skin tones. They stay in the keyboard, so they need no Full Access.
        static let emoji = "emoji"
        /// True if the keys stay in one piece with the phone on its side.
        static let keepsKeysTogether = "keepsKeysTogether"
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
    private lazy var words = WordLookup { [weak self] in self?.wordContext }
    /// Only the one in front exists, apart from the moment when one replaces the other.
    private var grid: KeyGridView?
    private var emojiPanel: EmojiPanelView?
    private var clipboardView: ClipboardView?
    private var sheet: ListeningSheetView?
    private var testView: KeyboardTestView?
    private let holdRow = HoldRowView()
    /// The latest keyboard test. It may still be letting go of the microphone after its view has closed.
    private var test: Task<Void, Never>?
    private var metrics = KeyboardMetrics.upright
    private var heightConstraint: NSLayoutConstraint?
    private var topBarHeight: NSLayoutConstraint?

    /// What the grid shows. Never the emoji, which are a view of their own.
    private var layer = KeyLayer.letters
    private var shift = ShiftState()
    private var lastInsertion = LastInsertion()
    /// Finds out whether the last insertion can be undone.
    private var undoCheck: Task<Void, Never>?
    private var doubleSpace = DoubleSpace()
    /// Behind a suggested word, until the next character.
    private var automaticSpace = AutomaticSpace()
    /// What was at the cursor when the finger landed on delete.
    private var beforeDelete: CursorContext?

    private var client: DictationClient?
    /// Nil without Full Access, like the client.
    private var clipboard: ClipboardKeeper?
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
        words.onWords = { [weak self] in self?.topBar.show($0) }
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
        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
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
    }

    override func viewWillLayoutSubviews() {
        // Known only once the keyboard is in a window, and different for each iPhone.
        updateGlobe()
        super.viewWillLayoutSubviews()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        // iOS then leaves out its own microphone key, where it would show a second one. It hears this only while the
        // keyboard is connected to the field.
        hasDictationKey = true
        updateReturnKey()
        connect()
        client?.appear(now: .now)
        tripCheck?.cancel()
        notice.comeBack(now: .now)
        let hasWaited = notice.reason != nil
        sheet?.appear()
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
        words.stop()
        lastInsertion.clear()
        // A running dictation keeps its sheet, and goes on without the finger.
        endHold()
        holdRow.close(animated: false)
        closeEmoji()
        closeClipboard()
        clipboard?.disappear()
        closeTest()
        // On the way to the app, the user has not read it yet.
        if !notice.isWaitingForUser { dismissNotice() }
        hostSignals?.cancel()
        hostSignals = nil
        client?.disappear()
        sheet?.forgetWords()
        updateTicker()
    }

    /// Full Access can change while the keyboard process lives, so this runs each time it appears.
    private func connect() {
        isOpeningRefused = false
        guard hasFullAccess, let identity else {
            (client, clipboard) = (nil, nil)
            status = .noFullAccess
            return
        }
        guard let directory = IPCLocation.directory(appGroupID: identity.appGroupID) else {
            (client, clipboard) = (nil, nil)
            status = .noSharedFolder
            return
        }
        let groupID = identity.appGroupID
        if client == nil {
            client = DictationClient(
                store: KeyboardStore(directory: directory),
                privateDirectory: .applicationSupportDirectory, urlScheme: identity.urlScheme,
                post: { DarwinNotification($0, appGroupID: groupID).post() })
        }
        if clipboard == nil, let copies = ClipboardLocation.directory(appGroupID: groupID) {
            clipboard = ClipboardKeeper(
                client: ClipboardClient(directory: copies, privateDirectory: .applicationSupportDirectory),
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
            for await _ in signals { self?.refresh() }
        }
    }

    // MARK: Dictation

    private func refresh() {
        guard isOnScreen else { return }
        if let client {
            let link = client.refresh(
                field: fieldID, now: .now,
                insert: {
                    // The client has read the settings by now. Without this, the first text after the keyboard
                    // starts would be felt although haptics are off.
                    followHapticSettings(of: client)
                    insertResult($0)
                })
            followHapticSettings(of: client)
            followKeys(of: client)
            clipboard?.follow(client.clipboard)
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
        case .explain: return explain()
        }
        updateStatus()
    }

    private func insertWaitingResult() {
        client?.insertWaitingResult(now: .now, insert: { insertResult($0) })
    }

    /// Nothing can be recorded now. The message above the keys says why.
    private func explain() {
        haptics.play(.failed)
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
        // Its own end, because the app may come to the front.
        case .getText: return getText()
        case .notice(_, _, _, let opensApp):
            let page = message.page
            dismissNotice()
            if opensApp, let page { open(page) }
        }
        updateStatus()
    }

    // MARK: Hold to talk

    /// Only while the microphone is on. Anything else first opens the app, and the finger would lose its touch. And only
    /// if a tap would start a dictation.
    private var canHoldToTalk: Bool {
        guard let client, client.isSessionLive(now: .now), !client.holdsDictation else { return false }
        return !status.isInProgress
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
            guard hold?.move(by: distance) == true else { return }
            haptics.play(.threshold)
            updateHoldHint()
        case .lifted:
            guard let hold else { return }
            endHold()
            haptics.play(hold.isCancelling ? .cancel : .recordingDone)
            if hold.isCancelling { cancel() } else { client?.finish(now: .now) }
            updateStatus()
        case .lost: endHold()
        }
    }

    private func endHold() {
        guard hold != nil else { return }
        hold = nil
        topBar.isHidden = sheet != nil
        updateHoldHint()
    }

    private func updateHoldHint() {
        sheet?.show(hint: hold.map { $0.isCancelling ? .releaseToCancel : .swipeToCancel })
    }

    // MARK: The hidden keyboard test

    private func openTest() {
        guard testView == nil, sheet == nil else { return }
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

    /// The SDK says that `documentIdentifier` is never nil. It is, for a moment, while the text changes or the
    /// field goes away, and reading it as a Swift property then ends the keyboard. This asks the same public
    /// property in a way that allows nil.
    private var fieldID: UUID? {
        let selector = #selector(getter: UITextDocumentProxy.documentIdentifier)
        guard textDocumentProxy.responds(to: selector) else { return nil }
        return textDocumentProxy.perform(selector)?.takeUnretainedValue() as? UUID
    }

    private var cursor: CursorContext {
        let proxy = textDocumentProxy
        return CursorContext(
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput,
            hasSelection: !(proxy.selectedText ?? "").isEmpty, field: fieldID)
    }

    /// Fields for names, addresses and code switch capitals off.
    private var capitalizesSentences: Bool {
        textDocumentProxy.autocapitalizationType != UITextAutocapitalizationType.none
    }

    /// Where Return sends or searches, a line break could do the same. Only the user may press Return.
    private var returnActs: Bool { (textDocumentProxy.returnKeyType ?? .default) != .default }

    /// The text of the latest dictation, by itself or on a tap.
    private func insertResult(_ text: String) {
        insertDictation(text)
        notice.inserted(wasCutOff: client?.wasCutOff ?? false)
    }

    private func insertDictation(_ text: String) {
        // Each panel has keys of its own.
        for keys in [grid, emojiPanel?.keys, clipboardView?.keys] { keys?.giveUpDelete() }
        let context = cursor
        var text = returnActs ? InsertionSpacing.onOneLine(text) : text
        if capitalizesSentences {
            text = InsertionSpacing.capitalizingSentenceStart(text, before: context.before)
        }
        let fitted = InsertionSpacing.fit(text, before: context.before, after: context.after)
        insert(fitted) { $0.record(fitted, insertedAt: context) }
        sheet?.showInserted(text)
        haptics.play(.inserted)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Inserted: \(fitted)"))
    }

    private func insert(_ text: String, record: (inout LastInsertion) -> Void) {
        // First, because iOS may report the change before `insertText` returns.
        record(&lastInsertion)
        textDocumentProxy.insertText(text)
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
        guard let count = lastInsertion.deletionCount(in: cursor) else {
            haptics.play(.failed)
            return lastInsertion.clear()
        }
        lastInsertion.clear()
        deleteBackward(count)
    }

    private func press(_ key: Key) {
        let space = automaticSpace.meets(key, before: textDocumentProxy.documentContextBeforeInput)
        lastInsertion.clear()
        dismissNotice()
        if key != .space { doubleSpace.reset() }
        switch key {
        case .character(let text):
            if space == .hasToGo { textDocumentProxy.deleteBackward() }
            textDocumentProxy.insertText(shift.type(text))
        case .space:
            typeSpace(isThere: space == .isAlreadyThere)
            // As on Apple's keyboard, a space after a symbol returns to the letters.
            if layer != .letters { show(.letters) }
        case .enter: textDocumentProxy.insertText("\n")
        case .delete:
            beforeDelete = cursor
            textDocumentProxy.deleteBackward()
        case .shift: shift.tap(at: ProcessInfo.processInfo.systemUptime)
        case .layer(let layer): show(layer)
        case .globe: break
        }
        grid?.shift = shift.mode
        updateStatus()
    }

    private func repeatDelete(tick: Int) {
        let count = DeleteRepeat.count(tick: tick, before: textDocumentProxy.documentContextBeforeInput)
        guard count > 0 else { return }
        // Once the field is empty, the finger feels that nothing happens any more.
        if textDocumentProxy.hasText { haptics.press(.deleteRepeat) }
        deleteBackward(count)
    }

    /// A swipe to the left on delete. The first character went when the finger landed.
    private func deleteRestOfWord() {
        guard let beforeDelete else { return }
        haptics.play(.threshold)
        deleteBackward(
            DeleteRepeat.restOfWord(before: beforeDelete.before, hadSelection: beforeDelete.hasSelection))
    }

    private func deleteBackward(_ count: Int) {
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
    }

    /// A suggested word. The finger felt its place when it landed.
    private func type(_ word: SuggestedWord) {
        let cursor = cursor
        // The cursor has just moved somewhere else. The words follow it.
        guard let edit = word.edit(at: cursor) else { return updateWords() }
        lastInsertion.clear()
        dismissNotice()
        doubleSpace.reset()
        deleteBackward(edit.deletions)
        textDocumentProxy.insertText(edit.insertion)
        if edit.steps > 0 { textDocumentProxy.adjustTextPosition(byCharacterOffset: edit.steps) }
        automaticSpace = AutomaticSpace(after: edit, before: cursor.before)
        // It was for this word.
        _ = shift.type("")
        grid?.shift = shift.mode
        // As after the space bar.
        if layer != .letters { show(.letters) }
        updateStatus()
    }

    private var wordContext: WordContext? {
        guard isOnScreen, textDocumentProxy.wantsWords else { return nil }
        return WordContext(
            cursor, isFinished: !lastInsertion.isEmpty,
            capitalizesSentences: capitalizesSentences, shift: shift.mode)
    }

    /// The words above the keys follow the text a moment later.
    private func updateWords() {
        guard isOnScreen else { return }
        topBar.hasWords = textDocumentProxy.wantsWords
        words.textChanged()
    }

    /// - Parameter isThere: a suggested word brought its space along. A second quick tap still makes the full stop.
    private func typeSpace(isThere: Bool) {
        let isFullStop = doubleSpace.tap(
            at: ProcessInfo.processInfo.systemUptime, before: textDocumentProxy.documentContextBeforeInput)
        if isThere { return }
        if isFullStop { textDocumentProxy.deleteBackward() }
        textDocumentProxy.insertText(isFullStop ? ". " : " ")
    }

    private func moveCursor(by offset: Int) {
        haptics.play(.cursorStep)
        textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        contextChanged()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        contextChanged()
    }

    private func contextChanged() {
        guard isOnScreen else { return }
        lastInsertion.contextChanged(to: cursor)
        updateReturnKey()
        // The user may have moved to the field that waits for a result.
        refresh()
    }

    // MARK: Views

    /// The sheet is in front of the keys exactly as long as a dictation runs.
    private func updateSheet() {
        // Nobody looks for new copies behind it.
        clipboard?.isCovered = status.isInProgress
        guard status.isInProgress != (sheet != nil) else { return }
        if status.isInProgress { openSheet() } else { dismissSheet() }
    }

    private func openSheet() {
        closeTest()
        closeEmoji()
        closeClipboard()
        grid?.stopWaiting()
        holdRow.close()
        let sheet = ListeningSheetView(
            globe: needsInputModeSwitchKey ? makeGlobe(color: Theme.secondaryText) : nil,
            hasWords: !UserDefaults.standard.bool(forKey: DefaultsKey.hadNoWords))
        sheet.onTouchDown = { [weak self] in self?.haptics.press($0) }
        sheet.onCancel = { [weak self] in self?.cancel() }
        sheet.onDone = { [weak self] in self?.tapMic() }
        sheet.use(metrics)
        self.sheet = sheet
        updateHoldHint()
        place(sheet, below: view.topAnchor)
        view.layoutIfNeeded()
        change(to: sheet) { [weak self] in
            // The user may have closed it again already.
            guard let self, self.sheet === sheet else { return }
            grid?.removeFromSuperview()
            grid = nil
            // A finger that holds the microphone button needs it to stay. It cannot be seen any more.
            topBar.isHidden = hold == nil
        }
        if isOnScreen {
            // The sheet has no content yet. VoiceOver looks for the button after this change.
            Task { UIAccessibility.post(notification: .screenChanged, argument: sheet.firstElement) }
        }
    }

    private func dismissSheet() {
        guard let sheet else { return }
        self.sheet = nil
        UserDefaults.standard.set(!sheet.hasWords, forKey: DefaultsKey.hadNoWords)
        endHold()
        bringKeysBack(from: sheet)
    }

    private func openEmoji() {
        guard emojiPanel == nil else { return }
        grid?.stopWaiting()
        let panel = EmojiPanelView(
            memory: EmojiMemory(data: UserDefaults.standard.data(forKey: DefaultsKey.emoji)),
            keys: makeGrid(.qwerty(.emoji, showsGlobe: false)), holdRow: holdRow)
        panel.onTouchDown = { [weak self] in self?.haptics.press($0) }
        panel.onFeel = { [weak self] in self?.haptics.play($0) }
        panel.onEmoji = { [weak self, weak panel] in
            self?.press(.character($0))
            UserDefaults.standard.set(panel?.memory.data, forKey: DefaultsKey.emoji)
        }
        panel.onClose = { [weak self] in self?.show(.letters) }
        panel.use(metrics)
        emojiPanel = panel
        bringUp(panel) { [weak self] in self?.emojiPanel === panel }
    }

    /// Puts a panel in the place of the keys and the bar above them.
    ///
    /// - Parameter isOpen: whether the panel is still the one in front. The user may have closed it before it had
    ///   arrived.
    private func bringUp(_ panel: UIView, isOpen: @escaping () -> Bool) {
        place(panel, below: view.topAnchor)
        view.layoutIfNeeded()
        change(to: panel) { [weak self] in
            guard let self, isOpen() else { return }
            grid?.removeFromSuperview()
            grid = nil
            topBar.isHidden = true
        }
        if isOnScreen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    /// Nothing of the panel stays, apart from what it remembers.
    private func closeEmoji() {
        guard let panel = emojiPanel else { return }
        emojiPanel = nil
        bringKeysBack(from: panel)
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
        surface.setEven(isAway && front is ListeningSheetView)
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
        layer = .letters
        shift = ShiftState()
        let grid = makeGrid(.qwerty(layer, showsGlobe: needsInputModeSwitchKey))
        self.grid = grid
        place(grid, below: topBar.bottomAnchor)
        updateReturnKey()
    }

    private func show(_ newLayer: KeyLayer) {
        guard newLayer != .emoji else { return openEmoji() }
        layer = newLayer
        grid?.layout = .qwerty(newLayer, showsGlobe: needsInputModeSwitchKey)
        closeEmoji()
    }

    private func makeGrid(_ layout: KeyLayout) -> KeyGridView {
        let grid = KeyGridView(
            layout: layout, spaceTitle: identity?.displayName ?? String(localized: "space"),
            // There is no globe below a panel.
            globeControl: layout.keys.contains(.space) ? makeGlobe(color: Theme.text) : nil, holdRow: holdRow)
        grid.metrics = metrics
        grid.onTouchDown = { [weak self] in self?.haptics.press(.init($0)) }
        grid.onKey = { [weak self] in self?.press($0) }
        grid.onCapsLock = { [weak self, weak grid] in
            self?.shift.lock()
            grid?.shift = .locked
        }
        grid.onDeleteRepeat = { [weak self] in self?.repeatDelete(tick: $0) }
        grid.onDeleteWord = { [weak self] in self?.deleteRestOfWord() }
        grid.onCursorStart = { [weak self] in
            self?.haptics.play(.threshold)
            self?.lastInsertion.clear()
            self?.automaticSpace = AutomaticSpace()
            self?.updateStatus()
        }
        grid.onCursorMove = { [weak self] in self?.moveCursor(by: $0) }
        return grid
    }

    /// A tap switches to the next keyboard, and a long press shows the list. iOS does both.
    private func makeGlobe(color: UIColor) -> UIControl {
        let globe = UIButton(configuration: .plain())
        globe.configuration?.image = .symbol("globe", size: 18, weight: .regular)
        globe.configuration?.baseForegroundColor = color
        globe.accessibilityLabel = String(localized: "Next keyboard")
        globe.accessibilityIdentifier = "globe-key"
        globe.onTouchDown { [weak self] in self?.haptics.press(.functionKey) }
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return globe
    }

    private func updateGlobe() {
        guard let grid, grid.layout.keys.contains(.globe) != needsInputModeSwitchKey else { return }
        grid.layout = .qwerty(layer, showsGlobe: needsInputModeSwitchKey)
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

    private func followKeys(of client: DictationClient) {
        guard let splits = client.splitsKeys, splits != splitsKeys else { return }
        splitsKeys = splits
        updateMetrics()
    }

    private func updateMetrics() {
        let onItsSide: KeyboardMetrics = splitsKeys ? .split : .onItsSide
        let metrics = traitCollection.verticalSizeClass == .compact ? onItsSide : .upright
        // Everything starts upright.
        guard metrics != self.metrics else { return }
        self.metrics = metrics
        heightConstraint?.constant = metrics.height
        topBarHeight?.constant = metrics.topBar
        surface.use(metrics)
        topBar.use(metrics)
        grid?.metrics = metrics
        emojiPanel?.use(metrics)
        clipboardView?.use(metrics)
        sheet?.use(metrics)
    }

    private func updateReturnKey() {
        let type = textDocumentProxy.returnKeyType ?? .default
        for keys in [grid, clipboardView?.keys].compactMap(\.self) {
            keys.returnTitle = type.title
            keys.isReturnAccented = type.isAccented
        }
    }

    private var canOpenApp: Bool { !isOpeningRefused && client?.link(to: .customize) != nil }

    private func updateStatus() {
        let previous = status
        if let client { status = .dictation(client.state) }
        updateTicker()
        followNotice()
        updateSheet()
        let message = message
        sheet?.show(sheetContent, words: client?.words, title: message.title, animated: animatesChanges)
        topBar.show(
            status, isLive: client?.isSessionLive(now: .now) ?? false,
            holdsDictation: client?.holdsDictation ?? false, message: message)
        topBar.show(middle(for: message), animated: animatesChanges)
        // During a dictation, the sheet is in front of them.
        if !status.isInProgress { updateWords() }

        // The elapsed time changes ten times a second. Only a new step is worth saying.
        guard previous != status, isOnScreen else { return }
        // A recording that waits is no news when the keyboard opens, but it is when a dictation ends like that.
        let hasJustStopped = status.state == .soundWaiting && previous.isInProgress
        if status.isFailure || hasJustStopped { haptics.play(.failed) }
        announce()
    }

    private var sheetContent: ListeningSheetView.Content {
        switch status {
        case .dictation(.recording(let start)): .listening(elapsed: Date.now.timeIntervalSince(start))
        case .dictation(.transcribing): .transcribing
        default: .starting
        }
    }

    private func middle(for message: KeyboardStatus.Message) -> TopBar.Middle? {
        guard !status.isInProgress else { return nil }
        if notice.reason != nil {
            return .notice(
                message.title, spoken: message.spoken, tone: message.tone,
                opensApp: message.page != nil && canOpenApp)
        }
        if !lastInsertion.isEmpty { return .undo }
        if case .dictation(.resultWaiting(let mayBeInserted)) = status {
            return .insertLast(mayBeInserted: mayBeInserted)
        }
        return status.state == .soundWaiting ? .getText : nil
    }

    // MARK: Messages

    /// Each message goes away by itself.
    private func followNotice() {
        let previous = notice
        notice.follow(status.state, now: .now)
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
                isExplanation: notice.reason == .explanation)
        }
    }

    private func announce() {
        // Otherwise the change from the sheet to the keys would cut a failure off.
        let isUrgent = notice.reason != nil || status.state == .soundWaiting
        let priority = isUrgent ? UIAccessibilityPriority.high : .default
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(
                string: message.spoken, attributes: [.accessibilitySpeechAnnouncementPriority: priority]))
    }
}

// MARK: The clipboard

extension KeyboardViewController {
    private func openClipboard() {
        guard clipboardView == nil, emojiPanel == nil, testView == nil, sheet == nil else { return }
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
        updateReturnKey()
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
        ClipboardSurroundings(ownCopy: client?.ownCopy, isFieldPrivate: textDocumentProxy.isPrivate)
    }

    /// A copy has joined the history by itself, and the user has to see that. In an open panel, the new card is the sign.
    private func copyJoined() {
        guard isOnScreen else { return }
        if clipboardView == nil { topBar.showJoin(isCovered: sheet != nil || emojiPanel != nil) }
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
            text, before: context.before, after: context.after, isProse: textDocumentProxy.wantsWords,
            returnActs: returnActs)
        doubleSpace.reset()
        insert(fitted) { $0.recordCopy(fitted, insertedAt: context) }
        haptics.play(.clipInserted)
        updateStatus()
    }
}

extension UIReturnKeyType {
    /// The keys that finish something.
    fileprivate var isAccented: Bool {
        switch self {
        case .send, .search, .google, .yahoo, .go, .done, .route: true
        default: false
        }
    }

    fileprivate var title: String {
        switch self {
        case .go: String(localized: "go", comment: "Return key")
        case .google, .yahoo, .search: String(localized: "search", comment: "Return key")
        case .join: String(localized: "join", comment: "Return key")
        case .next: String(localized: "next", comment: "Return key")
        case .route: String(localized: "route", comment: "Return key")
        case .send: String(localized: "send", comment: "Return key")
        case .done: String(localized: "done", comment: "Return key")
        case .emergencyCall: String(localized: "call", comment: "Return key")
        case .continue: String(localized: "continue", comment: "Return key")
        case .default: String(localized: "return", comment: "Return key")
        @unknown default: String(localized: "return", comment: "Return key")
        }
    }
}
