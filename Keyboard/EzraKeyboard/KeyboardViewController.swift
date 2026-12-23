import EzraFormatting
import EzraIPC
import UIKit

/// Connects the views, the text field and the dictation client. The rules are in the packages.
final class KeyboardViewController: UIInputViewController {
    private static let modeKey = "dictationMode"
    /// Fast enough for a smooth waveform.
    private static let tickInterval: TimeInterval = 0.1
    /// Reads the files every second tick.
    private static let ticksPerRefresh = 2

    private let haptics = Haptics()
    private let identity = try? AppIdentity()
    private lazy var topBar = TopBar(mode: mode)
    private var pad: DictationPadView?
    private var qwerty: KeyGridView?
    private var heightConstraint: NSLayoutConstraint?

    private var mode = UserDefaults.standard.string(forKey: modeKey).flatMap(DictationMode.init) ?? .prompt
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

    // MARK: Life cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.onModeChange = { [weak self] in self?.select($0) }
        topBar.onSwitchView = { [weak self] in self?.switchView() }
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
        showPad()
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
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        lastInsertion.clear()
        // The user has seen it.
        client?.dismissFailure(now: .now)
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
            if let link { open(link) }
        }
        updateStatus()
    }

    private func tapMic() {
        guard let client else {
            haptics.play(.failed)
            return announce()
        }
        lastInsertion.clear()
        isOpeningRefused = false
        switch client.tapMic(mode: mode, field: fieldID, now: .now) {
        case .started:
            haptics.play(.recordingStart)
            topBar.waveform.reset()
        case .stopped: haptics.play(.recordingStop)
        case .cancelled: haptics.play(.cancelled)
        case .open(let link):
            haptics.play(.recordingStart)
            open(link)
        case .explain:
            haptics.play(.failed)
            announce()
        }
        updateStatus()
    }

    private func open(_ link: HandoffLink) {
        Task {
            guard await !HostLauncher.open(link, from: self) else { return }
            isOpeningRefused = true
            client?.handoffFailed(now: .now)
            haptics.play(.failed)
            updateStatus()
        }
    }

    private func perform(_ action: DictationPadView.Action) {
        switch action {
        case .undo: undo()
        case .insertLast:
            client?.insertWaitingResult(now: .now, insert: { insertDictation($0) })
        case .cancel:
            client?.cancel(now: .now)
            haptics.play(.cancelled)
        }
        updateStatus()
    }

    private func tick() {
        tickCount += 1
        if case .dictation(.recording) = status, let reading = client?.level(after: lastLevelAt) {
            lastLevelAt = reading.writtenAt
            topBar.waveform.add(reading.level)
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
        qwerty?.shift = shift.mode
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

    private func select(_ newMode: DictationMode) {
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: Self.modeKey)
        haptics.play(.modeChange)
    }

    private func switchView() {
        haptics.play(.keyPress)
        guard qwerty != nil else { return showQwerty() }
        showPad()
        updateStatus()
        if !status.isInProgress { tapMic() }
    }

    private func showPad() {
        qwerty?.removeFromSuperview()
        qwerty = nil
        let pad = DictationPadView(keys: makeGrid(.pad(showsGlobe: needsInputModeSwitchKey)))
        pad.onMic = { [weak self] in self?.tapMic() }
        pad.onAction = { [weak self] in self?.perform($0) }
        self.pad = pad
        place(pad)
        topBar.showsKeys(false)
        updateReturnKey()
        updateStatus()
    }

    private func showQwerty() {
        pad?.removeFromSuperview()
        pad = nil
        layer = .letters
        shift = ShiftState()
        let grid = makeGrid(.qwerty(.letters, showsGlobe: needsInputModeSwitchKey))
        qwerty = grid
        place(grid)
        topBar.showsKeys(true)
        updateReturnKey()
        updateStatus()
    }

    private func show(_ newLayer: KeyLayer) {
        layer = newLayer
        qwerty?.layout = .qwerty(newLayer, showsGlobe: needsInputModeSwitchKey)
    }

    private func makeGrid(_ layout: KeyLayout) -> KeyGridView {
        let grid = KeyGridView(layout: layout, globeControl: makeGlobe())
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
        globe.configuration?.baseForegroundColor = .label
        globe.accessibilityLabel = String(localized: "Next keyboard")
        globe.accessibilityIdentifier = "globe-key"
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        return globe
    }

    private func updateGlobe() {
        for grid in [pad?.keys, qwerty].compactMap(\.self)
        where grid.layout.keys.contains(.globe) != needsInputModeSwitchKey {
            grid.layout =
                grid === qwerty
                ? .qwerty(layer, showsGlobe: needsInputModeSwitchKey)
                : .pad(showsGlobe: needsInputModeSwitchKey)
        }
    }

    private func place(_ content: UIView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
        ])
    }

    private func updateHeight() {
        heightConstraint?.constant = traitCollection.verticalSizeClass == .compact ? 206 : 264
    }

    private func updateReturnKey() {
        let title = (textDocumentProxy.returnKeyType ?? .default).title
        pad?.keys.returnTitle = title
        qwerty?.returnTitle = title
    }

    private func updateStatus() {
        let previous = status
        if let client { status = .dictation(client.state) }
        updateTicker()
        let message = message
        var elapsed: TimeInterval?
        if case .dictation(.recording(let start)) = status { elapsed = Date.now.timeIntervalSince(start) }
        let isInserted = !lastInsertion.isEmpty && !status.isInProgress
        topBar.show(
            title: isInserted ? String(localized: "Inserted") : message.title,
            spoken: isInserted ? String(localized: "Inserted") : message.spoken,
            elapsed: elapsed)
        let action: DictationPadView.Action? =
            if status.isInProgress {
                .cancel
            } else if isInserted {
                .undo
            } else if case .dictation(.resultWaiting) = status {
                .insertLast
            } else {
                nil
            }
        pad?.show(status, detail: isInserted ? nil : message.detail, action: action)

        // The elapsed time changes ten times a second. Only a new step is worth saying.
        guard previous != status, isOnScreen else { return }
        if status.isFailure { haptics.play(.failed) }
        announce()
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
