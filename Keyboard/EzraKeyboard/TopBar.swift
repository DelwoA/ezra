import EzraFormatting
import EzraIPC
import UIKit

/// The row above the keys: shortcuts, room for one message or action, and the microphone.
final class TopBar: UIView, UIGestureRecognizerDelegate {
    /// What stands in the middle. Nothing most of the time.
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
    private let mic = MicButton()
    private let line = UIView()
    private let row = UIStackView()
    /// Made when the user taps the button on the left, and gone afterwards.
    private var shortcuts: UIStackView?
    private var shown: Middle?
    private var holdStart: CGFloat = 0

    init(appName: String) {
        self.appName = appName
        super.init(frame: .zero)
        // One row of 44 points. Longer text would push the microphone out.
        maximumContentSizeCategory = .extraExtraLarge
        line.backgroundColor = Theme.hairline
        more.configuration?.image = .symbol("ellipsis", size: 14, weight: .semibold)
        more.configuration?.baseForegroundColor = Theme.text
        more.setFill(Theme.functionKey, pressed: Theme.functionKeyPressed)
        more.accessibilityIdentifier = "shortcuts"
        more.isHidden = true
        setFingerWidth(of: more)
        more.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        more.addAction(UIAction { [weak self] _ in self?.openShortcuts() }, for: .touchUpInside)

        middle.configuration?.imagePadding = 5
        middle.configuration?.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 11)
        middle.configuration?.titleLineBreakMode = .byTruncatingTail
        middle.isHidden = true
        middle.onTouchDown { [weak self] in self?.onTouchDown?(self?.shown == .undo ? .undo : .functionKey) }
        middle.addAction(
            UIAction { [weak self] _ in
                guard let self, let shown else { return }
                onMiddle?(shown)
            }, for: .touchUpInside)

        mic.onTouchDown { [weak self] in
            guard let self else { return }
            // Without a dictation to start, it is a button that only explains.
            onTouchDown?(mic.isPossible ? .recordingStart : .functionKey)
        }
        mic.addAction(UIAction { [weak self] _ in self?.onMic?() }, for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdMic))
        hold.minimumPressDuration = MicHold.delay
        hold.delegate = self
        mic.addGestureRecognizer(hold)

        mic.setContentCompressionResistancePriority(.required, for: .horizontal)
        mic.setContentHuggingPriority(.required, for: .horizontal)
        let space = UIStackView(arrangedSubviews: [middle])
        space.axis = .vertical
        space.alignment = .center
        for view in [more, space, mic] { row.addArrangedSubview(view) }
        row.spacing = 6
        row.alignment = .fill
        for view in [line, row] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            // The button is wider than its circle, so this puts the circle 8 points from the edge.
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            middle.heightAnchor.constraint(equalTo: row.heightAnchor),
            mic.widthAnchor.constraint(equalToConstant: 48),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.5),
        ])
        use(.upright)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        mic.diameter = metrics.micButton
        more.setCapsule(inset: (metrics.topBar - 30) / 2, stroke: Theme.hairline)
        middle.setCapsule(inset: (metrics.topBar - 28) / 2)
    }

    func show(_ status: KeyboardStatus, isLive: Bool, message: KeyboardStatus.Message) {
        mic.isPossible = status.state != nil
        mic.isLive = isLive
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

    func show(_ newMiddle: Middle?, animated: Bool) {
        guard newMiddle != shown else { return }
        let appears = shown == nil
        shown = newMiddle
        middle.isHidden = newMiddle == nil
        guard let newMiddle else { return }
        closeShortcuts()
        middle.setTitle(newMiddle.title, size: newMiddle.isNotice ? 12 : 13, max: 18)
        middle.configuration?.image = newMiddle.symbol.flatMap { .symbol($0, size: 12, weight: .medium) }
        middle.configuration?.imagePlacement = newMiddle.isNotice ? .trailing : .leading
        middle.configuration?.baseForegroundColor = newMiddle.color
        middle.configuration?.background.strokeColor = newMiddle.isTinted ? nil : Theme.hairline
        middle.configuration?.background.strokeWidth = newMiddle.isTinted ? 0 : 1
        middle.setFill(
            newMiddle.isTinted ? Theme.accentSoft : Theme.control, pressed: Theme.functionKeyPressed)
        middle.accessibilityIdentifier = newMiddle.identifier
        middle.accessibilityLabel = newMiddle.label
        middle.accessibilityHint = newMiddle.hint
        guard appears, animated, !UIAccessibility.isReduceMotionEnabled else { return }
        middle.alpha = 0
        middle.transform = .init(scaleX: 0.9, y: 0.9)
        UIView.animate(springDuration: 0.24, bounce: 0.15, options: .allowUserInteraction) {
            self.middle.alpha = 1
            self.middle.transform = .identity
        }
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
        return button
    }

    private func openShortcuts() {
        guard shortcuts == nil else { return }
        let close = makeShortcut(String(localized: "Close"), "xmark", showsTitle: false) { [weak self] in
            // VoiceOver goes back to where it came from.
            UIAccessibility.post(notification: .layoutChanged, argument: self?.more)
        }
        close.accessibilityIdentifier = "shortcuts-close"
        let buttons = offered.map(makeButton)
        let stack = UIStackView(arrangedSubviews: [close] + buttons)
        stack.spacing = 6
        row.insertArrangedSubview(stack, at: 0)
        shortcuts = stack
        more.isHidden = true
        middle.isHidden = true
        UIAccessibility.post(notification: .layoutChanged, argument: buttons.first)
    }

    func closeShortcuts() {
        guard let shortcuts else { return }
        shortcuts.removeFromSuperview()
        self.shortcuts = nil
        more.isHidden = offered.isEmpty
        middle.isHidden = shown == nil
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
        button.configuration?.image = .symbol(symbol, size: 12, weight: .medium)
        button.configuration?.baseForegroundColor = Theme.text
        button.configuration?.imagePadding = 5
        button.configuration?.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 11)
        button.setCapsule(inset: (bounds.height - 30) / 2, stroke: Theme.hairline)
        if showsTitle { button.setTitle(title, size: 13, max: 16) } else { setFingerWidth(of: button) }
        button.setFill(Theme.functionKey, pressed: Theme.functionKeyPressed)
        button.accessibilityLabel = title
        button.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        button.addAction(
            UIAction { [weak self] _ in
                self?.closeShortcuts()
                action()
            }, for: .touchUpInside)
        return button
    }
}

extension TopBar.Middle {
    fileprivate var isNotice: Bool { if case .notice = self { true } else { false } }
    fileprivate var isTinted: Bool { if case .insertLast = self { true } else { false } }

    fileprivate var title: String {
        switch self {
        case .undo: String(localized: "Undo")
        case .insertLast(mayBeInserted: false): String(localized: "Insert last")
        case .insertLast(mayBeInserted: true): String(localized: "Insert again?")
        case .notice(let text, _, _, _): text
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
