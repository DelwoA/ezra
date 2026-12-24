import EzraFormatting
import EzraIPC
import UIKit

/// The row above the keys: shortcuts, three suggested words, and the microphone. A message or an action takes the place
/// of words.
final class TopBar: UIView, UIGestureRecognizerDelegate {
    /// What stands in the middle instead of words. Nothing most of the time.
    enum Middle: Equatable {
        case undo
        case insertLast(mayBeInserted: Bool)
        /// `opensApp` adds an arrow, and a tap then opens the app.
        case notice(String, spoken: String, tone: Tone, opensApp: Bool)
    }

    enum Tone {
        case neutral
        case warning
        case error
    }

    enum Hold {
        case began
        /// How far from where the finger landed. Negative is to the left.
        case moved(CGFloat)
        case lifted
        /// iOS took the touch away.
        case lost
    }

    /// A finger landed on one of the buttons.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onMic: (() -> Void)?
    var onMiddle: ((Middle) -> Void)?
    var onWord: ((SuggestedWord) -> Void)?
    /// Whether holding the microphone would record at once. If not, the touch stays a tap.
    var canHold: (() -> Bool)?
    var onHold: ((Hold) -> Void)?
    var onShortcut: ((KeyboardShortcut) -> Void)?
    /// What the button on the left opens. The button is gone while this is empty.
    var offered: [KeyboardShortcut] = [] {
        didSet {
            guard offered != oldValue else { return }
            closeShortcuts()
            more.isHidden = offered.isEmpty
            more.accessibilityLabel =
                hasTest ? String(localized: "Shortcuts") : String(localized: "Settings and glossary")
        }
    }
    private var hasTest: Bool { offered.contains(.keyboardTest) }

    private let appName: String
    /// Opens the shortcuts.
    private let more = UIButton(configuration: .plain())
    private let middle = UIButton(configuration: .plain())
    private let mic = RoundButton(
        .main, symbol: "mic.fill", symbolSize: 17, color: Theme.onAccent, diameter: 40, ring: 3, glow: 6)
    private lazy var words = WordRow(accessory: middle)
    private let row = UIStackView()
    /// Made when the user taps the button on the left, and gone afterwards.
    private var shortcuts: UIStackView?
    private var shown: Middle?
    private var holdStart: CGFloat = 0
    private var isPossible = true
    private var height: CGFloat = 0

    // What is drawn. What reacts to a finger is as high as the bar.
    private static let toolSize: CGFloat = 38
    private static let chipHeight: CGFloat = 34
    private static let chipRadius: CGFloat = 10

    init(appName: String) {
        self.appName = appName
        super.init(frame: .zero)
        // One row of 48 points. Longer text would push the microphone out.
        maximumContentSizeCategory = .extraExtraLarge
        // Without this, a fade would first draw the whole bar into another layer.
        layer.allowsGroupOpacity = false
        makeTool(more, symbol: "ellipsis")
        more.accessibilityIdentifier = "shortcuts"
        more.isHidden = true
        more.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        more.addAction(UIAction { [weak self] _ in self?.openShortcuts() }, for: .touchUpInside)

        words.onTouchDown = { [weak self] in self?.onTouchDown?(.functionKey) }
        words.onWord = { [weak self] in self?.onWord?($0) }
        middle.configuration?.titleLineBreakMode = .byTruncatingTail
        middle.isHidden = true
        middle.onTouchDown { [weak self] in self?.onTouchDown?(self?.shown == .undo ? .undo : .functionKey) }
        middle.addAction(
            UIAction { [weak self] _ in
                guard let self, let shown else { return }
                onMiddle?(shown)
            }, for: .touchUpInside)

        mic.accessibilityIdentifier = "mic-button"
        mic.accessibilityLabel = String(localized: "Dictate")
        mic.onTouchDown { [weak self] in
            guard let self else { return }
            // Without a dictation to start, it is a button that only explains.
            onTouchDown?(isPossible ? .recordingStart : .functionKey)
        }
        mic.addAction(UIAction { [weak self] _ in self?.onMic?() }, for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdMic))
        hold.minimumPressDuration = MicHold.delay
        hold.delegate = self
        mic.addGestureRecognizer(hold)

        mic.setContentCompressionResistancePriority(.required, for: .horizontal)
        mic.setContentHuggingPriority(.required, for: .horizontal)
        for view in [more, words, mic] { row.addArrangedSubview(view) }
        row.spacing = 4
        row.alignment = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            // The button is wider than its disc, so this puts the disc 12 points from the edge. Closer, its dot would
            // touch the round corner that iOS gives a keyboard.
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            mic.widthAnchor.constraint(equalToConstant: 48),
        ])
        use(.upright)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        height = metrics.topBar
        closeShortcuts()
        shapeTool(more)
        middle.setShape(cornerRadius: Self.chipRadius, inset: (height - Self.chipHeight) / 2)
    }

    /// The disc of the microphone, which turns into the check mark.
    func micFrame(in view: UIView) -> CGRect { mic.convert(mic.circle, to: view) }

    /// - Parameter frame: where the check mark was, in this view.
    func morphMic(from frame: CGRect) { mic.morph(from: frame, in: self) }

    func show(_ status: KeyboardStatus, isLive: Bool, message: KeyboardStatus.Message) {
        // Otherwise there can be no dictation, and a tap only says why.
        isPossible = status.state != nil
        mic.look = isPossible ? .main : .quiet
        mic.symbol = isPossible ? "mic.fill" : "mic.slash"
        mic.color = isPossible ? Theme.onAccent : Theme.mutedText
        // A dictation starts at once, without opening the app.
        mic.hasDot = isPossible && isLive
        // The bar says nothing at rest, so this is where VoiceOver finds the state.
        mic.accessibilityValue = message.title
        mic.accessibilityHint =
            switch status {
            case .noFullAccess, .noSharedFolder: String(localized: "Not available yet. Says what is missing.")
            case .dictation(.sessionOff), .dictation(.needsSetup):
                String(localized: "Opens the app and starts recording")
            case .dictation: String(localized: "Starts recording")
            }
    }

    /// Whether this field wants words. The places for them are there at once, and the words follow.
    var hasWords: Bool {
        get { words.hasPlaces }
        set {
            guard newValue != words.hasPlaces else { return }
            words.hasPlaces = newValue
            if let shown { fillMiddle(with: shown) }
        }
    }

    func show(_ suggestions: Suggestions?) { words.suggestions = suggestions }

    func show(_ newMiddle: Middle?, animated: Bool) {
        guard newMiddle != shown else { return }
        let appears = shown == nil
        shown = newMiddle
        coverWords()
        guard let newMiddle else { return }
        closeShortcuts()
        fillMiddle(with: newMiddle)
        if appears, animated { Motion.appear(middle) }
    }

    /// Messages and the shortcuts need the whole middle. Undo and a waiting dictation only need the first place.
    private func coverWords() {
        middle.isHidden = shown == nil || shortcuts != nil
        words.hasOffer = shown.map { !$0.isNotice } ?? false
        words.isCovered = shortcuts != nil || shown?.isNotice ?? false
    }

    private func fillMiddle(with newMiddle: Middle) {
        // In the first place there is room for one short word.
        let isShort = words.hasPlaces && !newMiddle.isNotice
        let inset: CGFloat = isShort ? 4 : 12
        middle.configuration?.contentInsets = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
        middle.configuration?.imagePadding = isShort ? 4 : 5
        if newMiddle.isNotice {
            middle.setTitle(newMiddle.title, size: 13, max: 18)
        } else {
            middle.setTitle(
                isShort ? newMiddle.shortTitle : newMiddle.title, size: 14.5, max: isShort ? 16 : 18,
                weight: .semibold)
        }
        middle.configuration?.image = newMiddle.symbol.flatMap { .symbol($0, size: 13, weight: .semibold) }
        middle.configuration?.imagePlacement = newMiddle.isNotice ? .trailing : .leading
        // Only the arrow of Undo is orange, and its word is not.
        let orange = Theme.accentText
        middle.configuration?.imageColorTransformer =
            newMiddle == .undo ? .init { @Sendable _ in orange } : nil
        middle.configuration?.baseForegroundColor = newMiddle.color
        middle.setFill(newMiddle.fill, pressed: Theme.toolPressed)
        middle.accessibilityIdentifier = newMiddle.identifier
        middle.accessibilityLabel = newMiddle.label
        middle.accessibilityHint = newMiddle.hint
        words.setNeedsLayout()
    }

    // MARK: Holding

    /// A touch that is not worth holding stays with its button, which then sees a slow tap.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        canHold?() ?? false
    }

    @objc private func holdMic(_ recognizer: UILongPressGestureRecognizer) {
        let x = recognizer.location(in: nil).x
        switch recognizer.state {
        case .began:
            holdStart = x
            onHold?(.began)
        case .changed: onHold?(.moved(x - holdStart))
        case .ended: onHold?(.lifted)
        case .cancelled, .failed: onHold?(.lost)
        default: break
        }
    }

    // MARK: Shortcuts

    private func makeButton(for shortcut: KeyboardShortcut) -> UIButton {
        let (title, symbol, name) =
            switch shortcut {
            case .page(.glossary): (String(localized: "Glossary"), "text.book.closed", "glossary")
            case .page(let page):
                (String(localized: "\(appName) settings"), "slider.horizontal.3", page.rawValue)
            case .keyboardTest: (String(localized: "Test"), "stethoscope", "test")
            }
        // On the narrowest phone, three titles would leave less than a finger for each button.
        let showsTitle = !hasTest || shortcut == .keyboardTest
        let button = makeShortcut(title, symbol, showsTitle: showsTitle) { [weak self] in
            self?.onShortcut?(shortcut)
        }
        button.accessibilityIdentifier = "shortcut-\(name)"
        // Where both titles do not fit, the longer one gives way. Otherwise the other could lose its whole word.
        if shortcut == .page(.customize) {
            button.setContentCompressionResistancePriority(.defaultHigh - 1, for: .horizontal)
        }
        return button
    }

    private func openShortcuts() {
        guard shortcuts == nil else { return }
        let close = UIButton(configuration: .plain())
        makeTool(close, symbol: "xmark")
        shapeTool(close)
        connect(close, title: String(localized: "Close")) { [weak self] in
            // VoiceOver goes back to where it came from.
            UIAccessibility.post(notification: .layoutChanged, argument: self?.more)
        }
        close.accessibilityIdentifier = "shortcuts-close"
        let buttons = offered.map(makeButton)
        let stack = UIStackView(arrangedSubviews: [close] + buttons)
        stack.spacing = 5
        row.insertArrangedSubview(stack, at: 0)
        shortcuts = stack
        more.isHidden = true
        coverWords()
        for button in buttons { Motion.appear(button) }
        UIAccessibility.post(notification: .layoutChanged, argument: buttons.first)
    }

    func closeShortcuts() {
        guard let shortcuts else { return }
        shortcuts.removeFromSuperview()
        self.shortcuts = nil
        more.isHidden = offered.isEmpty
        coverWords()
    }

    /// A symbol without a background until a finger lands on it.
    private func makeTool(_ button: UIButton, symbol: String) {
        button.configuration?.image = .symbol(symbol, size: 18, weight: .medium)
        button.configuration?.baseForegroundColor = Theme.secondaryText
        button.setFill(.clear, pressed: Theme.tool)
        setFingerWidth(of: button)
    }

    private func shapeTool(_ button: UIButton) {
        button.setShape(
            cornerRadius: 11, inset: (height - Self.toolSize) / 2, sideInset: (44 - Self.toolSize) / 2)
    }

    /// A button with only a symbol would be 20 points wide. Not required, because the row makes a hidden button
    /// 0 points wide.
    private func setFingerWidth(of button: UIButton) {
        let width = button.widthAnchor.constraint(equalToConstant: 44)
        width.priority = .required - 1
        width.isActive = true
    }

    private func makeShortcut(
        _ title: String, _ symbol: String, showsTitle: Bool, action: @escaping () -> Void
    ) -> UIButton {
        let button = UIButton(configuration: .plain())
        button.configuration?.image = .symbol(symbol, size: 13, weight: .medium)
        button.configuration?.baseForegroundColor = Theme.text
        button.configuration?.imagePadding = 6
        button.configuration?.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 11)
        // On the narrowest phones a title ends in "…" instead of breaking inside a word.
        button.configuration?.titleLineBreakMode = .byTruncatingTail
        button.setShape(cornerRadius: Self.chipRadius, inset: (height - Self.chipHeight) / 2)
        if showsTitle { button.setTitle(title, size: 14, max: 16) } else { setFingerWidth(of: button) }
        button.setFill(Theme.tool, pressed: Theme.toolPressed)
        connect(button, title: title, action: action)
        return button
    }

    private func connect(_ button: UIButton, title: String, action: @escaping () -> Void) {
        button.accessibilityLabel = title
        button.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        button.addAction(
            UIAction { [weak self] _ in
                self?.closeShortcuts()
                action()
            }, for: .touchUpInside)
    }
}

extension TopBar.Middle {
    fileprivate var isNotice: Bool { if case .notice = self { true } else { false } }
    fileprivate var fill: UIColor {
        switch self {
        case .undo: Theme.tool
        case .insertLast: Theme.accentSoft
        case .notice: Theme.chip
        }
    }

    fileprivate var title: String {
        switch self {
        case .undo: String(localized: "Undo")
        case .insertLast(mayBeInserted: false): String(localized: "Insert last")
        case .insertLast(mayBeInserted: true): String(localized: "Insert again?")
        case .notice(let text, _, _, _): text
        }
    }
    /// For the first of three places, which is 80 points wide on the smaller iPhones.
    fileprivate var shortTitle: String {
        switch self {
        case .insertLast(mayBeInserted: false): String(localized: "Insert")
        case .insertLast(mayBeInserted: true): String(localized: "Again?", comment: "Insert the text again?")
        case .undo, .notice: title
        }
    }
    fileprivate var label: String {
        switch self {
        case .undo: String(localized: "Undo last insertion")
        case .insertLast: String(localized: "Insert last dictation")
        case .notice(_, let spoken, _, _): spoken
        }
    }
    fileprivate var hint: String {
        switch self {
        case .undo: String(localized: "Removes the dictated text again")
        case .insertLast(mayBeInserted: false): String(localized: "Types the waiting text at the cursor")
        case .insertLast(mayBeInserted: true):
            String(localized: "It may already be in your text. Check before you insert it.")
        case .notice(_, _, _, opensApp: true): String(localized: "Opens the app")
        case .notice(_, _, _, opensApp: false): String(localized: "Hides this message")
        }
    }
    fileprivate var identifier: String {
        switch self {
        case .undo: "undo"
        case .insertLast: "insert-last"
        case .notice: "notice"
        }
    }
    fileprivate var symbol: String? {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .insertLast: "text.insert"
        case .notice(_, _, _, let opensApp): opensApp ? "chevron.right" : nil
        }
    }
    fileprivate var color: UIColor {
        switch self {
        case .undo: Theme.text
        case .insertLast: Theme.accentText
        case .notice(_, _, .neutral, _): Theme.mutedText
        case .notice(_, _, .warning, _): Theme.warning
        case .notice(_, _, .error, _): Theme.destructive
        }
    }
}
