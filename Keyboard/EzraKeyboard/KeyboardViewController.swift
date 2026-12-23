import EzraFormatting
import EzraIPC
import UIKit

/// Connects the views, the text field and the dictation client. The rules are in the packages.
final class KeyboardViewController: UIInputViewController {
    private enum DefaultsKey {
        static let mode = "dictationMode"
        static let appDefaultMode = "appDefaultMode"
    }
    /// Fast enough for a smooth waveform.
    private static let tickInterval: TimeInterval = 0.1
    /// Reads the files every second tick.
    private static let ticksPerRefresh = 2

    private let haptics = Haptics()
    private let identity = try? AppIdentity()
    private let topBar = TopBar()
    /// Only the one in front exists, apart from the moment when one replaces the other.
    private var grid: KeyGridView?
    private var sheet: ListeningView?
    private var panel = KeyboardPanel()
    private var heightConstraint: NSLayoutConstraint?

    private var modeChoice = ModeChoice(
        mode: UserDefaults.standard.string(forKey: DefaultsKey.mode).flatMap(DictationMode.init),
        appDefault: UserDefaults.standard.string(forKey: DefaultsKey.appDefaultMode)
            .flatMap(DictationMode.init))
    private var layer = KeyLayer.letters
    private var shift = ShiftState()
    private var lastInsertion = LastInsertion()

    private var client: DictationClient?
    private var status = KeyboardStatus.noFullAccess
    private var isOpeningRefused = false
    private var hostSignals: Task<Void, Never>?
    private var ticker: Timer?
    private var tickCount = 0
    private var lastLevelAt = Date.distantPast
    private var isOnScreen = false
    /// False until the keyboard has caught up with what happened while it was away.
    private var animatesChanges = false

    // MARK: Life cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        view.tintColor = Theme.accent
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.show(mode: modeChoice.mode)
        topBar.onMode = { [weak self] in self?.toggleMode() }
        topBar.onMic = { [weak self] in self?.tapMic() }
        topBar.onAction = { [weak self] in self?.perform($0) }
        view.addSubview(topBar)
        let height = view.heightAnchor.constraint(equalToConstant: 260)
        // iOS adds its own height for a moment while the phone turns.
        height.priority = .defaultHigh
        heightConstraint = height
        NSLayoutConstraint.activate([
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.topAnchor.constraint(equalTo: view.topAnchor),
            topBar.heightAnchor.constraint(equalToConstant: Theme.topBarHeight),
            height,
        ])
        showKeys()
        updateStatus()
        updateHeight()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (controller: KeyboardViewController, _) in
            controller.updateHeight()
        }
    }

    override func viewWillLayoutSubviews() {
        // Known only once the keyboard is in a window, and different for each iPhone.
        updateGlobe()
        super.viewWillLayoutSubviews()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        updateReturnKey()
        haptics.prepare()
        connect()
        client?.appear(now: .now)
        refresh()
        animatesChanges = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        animatesChanges = false
        lastInsertion.clear()
        // The user has seen it. A running dictation keeps its sheet.
        client?.dismissFailure(now: .now)
        if panel.content == .notice {
            panel.close()
            updatePanel()
        }
        hostSignals?.cancel()
        hostSignals = nil
        updateTicker()
    }

    /// Full Access can change while the keyboard process lives, so this runs each time it appears.
    private func connect() {
        isOpeningRefused = false
        guard hasFullAccess, let identity else {
            client = nil
            status = .noFullAccess
            return
        }
        guard let directory = IPCLocation.directory(appGroupID: identity.appGroupID) else {
            client = nil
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
                field: fieldID, now: .now, insert: { insertDictation($0) })
            haptics.isEnabled = client.hapticsEnabled
            followDefaultMode(client.defaultMode)
            if let link { open(link) }
        }
        updateStatus()
    }

    private func tapMic() {
        guard let client else { return explain() }
        lastInsertion.clear()
        isOpeningRefused = false
        switch client.tapMic(mode: modeChoice.mode, field: fieldID, now: .now) {
        case .started: haptics.play(.recordingStart)
        case .stopped: haptics.play(.recordingStop)
        case .cancelled: haptics.play(.cancelled)
        case .open(let link):
            haptics.play(.recordingStart)
            open(link)
        case .explain: return explain()
        }
        updateStatus()
    }

    /// Nothing can be recorded now. The sheet says why.
    private func explain() {
        haptics.play(.failed)
        panel.explain()
        updateStatus()
        announce()
    }

    /// The X on the sheet.
    private func closeSheet() {
        if status.isInProgress {
            client?.cancel(now: .now)
            haptics.play(.cancelled)
        } else {
            client?.dismissFailure(now: .now)
            haptics.play(.keyPress)
        }
        panel.close()
        updateStatus()
    }

    private func open(_ link: HandoffLink) {
        Task {
            guard await !HostLauncher.open(link, from: self) else { return }
            isOpeningRefused = true
            client?.handoffFailed(now: .now)
            explain()
        }
    }

    private func perform(_ action: TopBar.Action) {
        switch action {
        case .undo: undo()
        case .insertLast:
            client?.insertWaitingResult(now: .now, insert: { insertDictation($0) })
        }
        updateStatus()
    }

    private func tick() {
        tickCount += 1
        if case .dictation(.recording) = status, let reading = client?.level(after: lastLevelAt) {
            lastLevelAt = reading.writtenAt
            sheet?.waveform.add(reading.level)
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

    private func insertDictation(_ text: String) {
        let context = cursor
        // Where Return sends or searches, a line break could do the same. Only the user may press Return.
        let returnActs = (textDocumentProxy.returnKeyType ?? .default) != .default
        let fitted = InsertionSpacing.fit(
            returnActs ? InsertionSpacing.onOneLine(text) : text, before: context.before, after: context.after
        )
        // Recorded first, because iOS may report the change before `insertText` returns.
        lastInsertion.record(fitted, insertedAt: context)
        textDocumentProxy.insertText(fitted)
        haptics.play(.inserted)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Inserted: \(fitted)"))
        Task {
            // The field needs a moment before it shows the new text. Without proof, there is no undo.
            try? await Task.sleep(for: .milliseconds(200))
            guard !lastInsertion.isEmpty, lastInsertion.deletionCount(in: cursor) == nil else { return }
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
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
        haptics.play(.keyPress)
    }

    private func press(_ key: Key) {
        lastInsertion.clear()
        isOpeningRefused = false
        client?.dismissFailure(now: .now)
        switch key {
        case .character(let text): textDocumentProxy.insertText(shift.type(text))
        case .space:
            textDocumentProxy.insertText(" ")
            // As on Apple's keyboard, a space after a symbol returns to the letters.
            if layer != .letters { show(.letters) }
        case .enter: textDocumentProxy.insertText("\n")
        case .delete: textDocumentProxy.deleteBackward()
        case .shift: shift.tap(at: ProcessInfo.processInfo.systemUptime)
        case .layer(let layer): show(layer)
        case .globe: break
        }
        grid?.shift = shift.mode
        updateStatus()
    }

    private func repeatDelete(tick: Int) {
        let count = DeleteRepeat.count(tick: tick, before: textDocumentProxy.documentContextBeforeInput)
        for _ in 0..<count { textDocumentProxy.deleteBackward() }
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

    private func toggleMode() {
        modeChoice.toggle()
        saveMode()
        haptics.play(.modeChange)
    }

    /// The user can also choose the mode in the app.
    private func followDefaultMode(_ mode: DictationMode?) {
        let previous = modeChoice
        modeChoice.follow(appDefault: mode)
        if modeChoice != previous { saveMode() }
    }

    private func saveMode() {
        UserDefaults.standard.set(modeChoice.mode.rawValue, forKey: DefaultsKey.mode)
        UserDefaults.standard.set(modeChoice.appDefault?.rawValue, forKey: DefaultsKey.appDefaultMode)
        topBar.show(mode: modeChoice.mode)
    }

    /// Brings the keys or the sheet to the front, whichever `panel` asks for.
    private func updatePanel() {
        let showsSheet = panel.content != .keys
        guard showsSheet != (sheet != nil) else { return }
        if showsSheet { openSheet() } else { dismissSheet() }
    }

    private func openSheet() {
        let sheet = ListeningView(globe: needsInputModeSwitchKey ? makeGlobe() : nil)
        sheet.onClose = { [weak self] in self?.closeSheet() }
        sheet.onConfirm = { [weak self] in self?.tapMic() }
        self.sheet = sheet
        place(sheet, below: view.topAnchor)
        fade(sheet, isOpening: true) { [weak self] in
            // The user may have closed it again already.
            guard let self, self.sheet != nil else { return }
            grid?.removeFromSuperview()
            grid = nil
            topBar.isHidden = true
        }
        if isOnScreen {
            // The sheet has no content yet. VoiceOver looks for the button after this change.
            Task { UIAccessibility.post(notification: .screenChanged, argument: sheet.firstElement) }
        }
    }

    private func dismissSheet() {
        guard let sheet else { return }
        self.sheet = nil
        topBar.isHidden = false
        if grid == nil { showKeys() }
        sheet.isUserInteractionEnabled = false
        sheet.accessibilityElementsHidden = true
        view.bringSubviewToFront(sheet)
        fade(sheet, isOpening: false) { sheet.removeFromSuperview() }
        if isOnScreen { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    /// A short fade. The sheet also moves a little, unless the user wants less motion.
    private func fade(_ sheet: ListeningView, isOpening: Bool, completion: @escaping () -> Void) {
        guard animatesChanges else { return completion() }
        let isStill = UIAccessibility.isReduceMotionEnabled
        let away = isStill ? CGAffineTransform.identity : .init(translationX: 0, y: 18)
        if isOpening {
            sheet.alpha = 0
            sheet.transform = away
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            sheet.alpha = isOpening ? 1 : 0
            sheet.transform = isOpening ? .identity : away
        } completion: { _ in
            completion()
        }
    }

    private func showKeys() {
        layer = .letters
        shift = ShiftState()
        let grid = makeGrid()
        self.grid = grid
        place(grid, below: topBar.bottomAnchor)
        updateReturnKey()
    }

    private func show(_ newLayer: KeyLayer) {
        layer = newLayer
        grid?.layout = .qwerty(newLayer, showsGlobe: needsInputModeSwitchKey)
    }

    private func makeGrid() -> KeyGridView {
        let grid = KeyGridView(
            layout: .qwerty(layer, showsGlobe: needsInputModeSwitchKey),
            spaceTitle: identity?.displayName ?? String(localized: "space"), globeControl: makeGlobe())
        grid.onTouchDown = { [weak self] in self?.haptics.play(.keyPress) }
        grid.onKey = { [weak self] in self?.press($0) }
        grid.onCapsLock = { [weak self, weak grid] in
            self?.shift.lock()
            grid?.shift = .locked
        }
        grid.onDeleteRepeat = { [weak self] in self?.repeatDelete(tick: $0) }
        return grid
    }

    /// A tap switches to the next keyboard, and a long press shows the list. iOS does both.
    private func makeGlobe() -> UIControl {
        let globe = UIButton(configuration: .plain())
        globe.configuration?.image = UIImage(systemName: "globe")
        globe.configuration?.baseForegroundColor = Theme.text
        globe.accessibilityLabel = String(localized: "Next keyboard")
        globe.accessibilityIdentifier = "globe-key"
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return globe
    }

    private func updateGlobe() {
        guard let grid, grid.layout.keys.contains(.globe) != needsInputModeSwitchKey else { return }
        show(layer)
    }

    private func place(_ content: UIView, below top: NSLayoutYAxisAnchor) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: top),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
        ])
    }

    private func updateHeight() {
        heightConstraint?.constant = traitCollection.verticalSizeClass == .compact ? 206 : 264
    }

    private func updateReturnKey() {
        grid?.returnTitle = (textDocumentProxy.returnKeyType ?? .default).title
    }

    private func updateStatus() {
        let previous = status
        if let client { status = .dictation(client.state) }
        updateTicker()
        panel.follow(status.state)
        updatePanel()
        let message = message
        sheet?.show(sheetContent(detail: message.detail), title: message.title)

        let isInserted = !lastInsertion.isEmpty && !status.isInProgress
        let action: TopBar.Action? =
            if isInserted {
                .undo
            } else if case .dictation(.resultWaiting(let mayBeInserted)) = status {
                .insertLast(mayBeInserted: mayBeInserted)
            } else {
                nil
            }
        topBar.show(status, title: message.title, spoken: message.spoken, action: action)

        // The elapsed time changes ten times a second. Only a new step is worth saying.
        guard previous != status, isOnScreen else { return }
        if status.isFailure { haptics.play(.failed) }
        announce()
    }

    private func sheetContent(detail: String?) -> ListeningView.Content {
        switch status {
        case .dictation(.recording(let start)): .listening(elapsed: Date.now.timeIntervalSince(start))
        case .dictation(.preparing): .starting
        case .dictation(.transcribing): .transcribing
        default: .notice(detail: detail, canRetry: status.isFailure)
        }
    }

    private var message: KeyboardStatus.Message {
        status.message(
            appName: identity?.displayName ?? "",
            canOpenApp: EzraFeatureFlags.coldHandoffEnabled && !isOpeningRefused)
    }

    private func announce() {
        UIAccessibility.post(notification: .announcement, argument: message.spoken)
    }
}

extension UIReturnKeyType {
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
