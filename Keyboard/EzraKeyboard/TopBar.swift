import EzraFormatting
import EzraIPC
import UIKit

/// The row above the keys: the clipboard, three suggested words or two and an emoji, and the microphone. A message or an
/// action takes the place of words.
final class TopBar: UIView, UIGestureRecognizerDelegate {
    /// What stands in the middle instead of words. Nothing most of the time.
    enum Middle: Equatable {
        case undo
        case insertLast(mayBeInserted: Bool)
        /// The app writes the text of a dictation that has stopped, and the user has asked for the keys.
        case writing
        /// The app has a recording without a text. A tap shows its sheet.
        case recordingWaits(isSaved: Bool)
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
    var onEmoji: ((SuggestedEmoji) -> Void)?
    /// Whether holding the microphone would record at once. If not, the touch stays a tap.
    var canHold: (() -> Bool)?
    var onHold: ((Hold) -> Void)?
    var onClipboard: (() -> Void)?

    /// Always there, also while the history is off: the panel then says how to switch it on.
    private let clipboard = ToolButton(
        "clipboard", label: String(localized: "Clipboard"), identifier: "clipboard")
    private let middle = UIButton(configuration: .plain())
    private let mic = RoundButton(
        .main, symbol: "mic.fill", symbolSize: 17, color: Theme.onAccent, diameter: 40, ring: 3, glow: 6)
    private lazy var words = WordRow(accessory: middle)
    private let row = UIStackView()
    private var shown: Middle?
    private var holdStart: CGFloat = 0
    private var isPossible = true
    /// Whether a tap on the microphone records, or says what is missing for that.
    private var startsDictation = true
    private var height: CGFloat = 0
    /// Fills the symbol of the clipboard while it runs.
    private var joinSign: Task<Void, Never>?
    /// A copy has joined while something else was in place of the bar.
    private var owesJoinSign = false

    // What is drawn. What reacts to a finger is as high as the bar.
    private static let chipHeight: CGFloat = 34
    private static let chipRadius: CGFloat = 10
    /// On a narrower phone, a suggested word is worth more than the symbol of a wide offer.
    private static let narrowestForSymbol: CGFloat = 350
    private var hasRoomForSymbol = true {
        didSet { if hasRoomForSymbol != oldValue, let shown { fillMiddle(with: shown) } }
    }

    init() {
        super.init(frame: .zero)
        // One row of 48 points. Longer text would push the microphone out.
        maximumContentSizeCategory = .extraExtraLarge
        // Without this, a fade would first draw the whole bar into another layer.
        layer.allowsGroupOpacity = false
        clipboard.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        clipboard.addAction(UIAction { [weak self] _ in self?.onClipboard?() }, for: .touchUpInside)

        words.onTouchDown = { [weak self] in self?.onTouchDown?(.functionKey) }
        words.onWord = { [weak self] in self?.onWord?($0) }
        words.onEmoji = { [weak self] in self?.onEmoji?($0) }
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
            // Without a dictation to start, it is a button like any other.
            onTouchDown?(startsDictation ? .recordingStart : .functionKey)
        }
        mic.addAction(UIAction { [weak self] _ in self?.onMic?() }, for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdMic))
        hold.minimumPressDuration = MicHold.delay
        hold.delegate = self
        mic.addGestureRecognizer(hold)

        mic.setContentCompressionResistancePriority(.required, for: .horizontal)
        mic.setContentHuggingPriority(.required, for: .horizontal)
        for view in [clipboard, words, mic] { row.addArrangedSubview(view) }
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
        clipboard.use(height: height)
        middle.setShape(cornerRadius: Self.chipRadius, inset: (height - Self.chipHeight) / 2)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hasRoomForSymbol = bounds.width >= Self.narrowestForSymbol
    }

    /// The disc of the microphone, which turns into the check mark.
    func micFrame(in view: UIView) -> CGRect { mic.convert(mic.circle, to: view) }

    /// - Parameter frame: where the check mark was, in this view.
    func morphMic(from frame: CGRect) { mic.morph(from: frame, in: self) }

    /// - Parameter holdsDictation: a tap on the microphone shows the dictation that still waits, and starts none.
    func show(
        _ status: KeyboardStatus, isLive: Bool, holdsDictation: Bool, message: KeyboardStatus.Message
    ) {
        // Otherwise there can be no dictation, and a tap only says why.
        isPossible = status.state != nil
        startsDictation = isPossible && !holdsDictation
        mic.look = isPossible ? .main : .quiet
        mic.symbol = isPossible ? "mic.fill" : "mic.slash"
        mic.color = isPossible ? Theme.onAccent : Theme.mutedText
        // A dictation starts at once, without opening the app.
        mic.hasDot = startsDictation && isLive
        // The bar says nothing at rest, so this is where VoiceOver finds the state.
        mic.accessibilityValue = message.title
        mic.accessibilityHint =
            switch status {
            case .noFullAccess, .noSharedFolder: String(localized: "Not available yet. Says what is missing.")
            case .dictation where holdsDictation: String(localized: "Shows the dictation that still waits")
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
        fillMiddle(with: newMiddle)
        if appears, animated { Motion.appear(middle) }
    }

    /// Messages need the whole middle. The others stand beside words.
    private func coverWords() {
        middle.isHidden = shown == nil
        words.offer =
            switch shown {
            case .undo, .insertLast, .writing: .short
            case .recordingWaits: .wide
            case .notice, nil: nil
            }
        words.isCovered = shown?.isNotice ?? false
    }

    private func fillMiddle(with newMiddle: Middle) {
        // In the first place there is room for one short word.
        let isShort = words.hasPlaces && words.offer == .short
        let inset: CGFloat = isShort ? 4 : words.offer == .wide ? 9 : 12
        middle.configuration?.contentInsets = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
        middle.configuration?.imagePadding = isShort ? 4 : 5
        if newMiddle.isNotice {
            middle.setTitle(newMiddle.title, size: 13, max: 18)
        } else {
            middle.setTitle(
                isShort ? newMiddle.shortTitle : newMiddle.title, size: 14.5, max: isShort ? 16 : 18,
                weight: .semibold)
        }
        let symbol = words.offer == .wide && !hasRoomForSymbol ? nil : newMiddle.symbol
        middle.configuration?.image = symbol.flatMap { .symbol($0, size: 13, weight: .semibold) }
        middle.configuration?.imagePlacement = newMiddle.isNotice ? .trailing : .leading
        // Only the symbol of a calm offer is orange, and its word is not.
        let orange = Theme.accentText
        middle.configuration?.imageColorTransformer =
            newMiddle.isCalm ? .init { @Sendable _ in orange } : nil
        middle.configuration?.baseForegroundColor = newMiddle.color
        middle.setFill(newMiddle.fill, pressed: Theme.toolPressed)
        middle.accessibilityIdentifier = newMiddle.identifier
        middle.accessibilityLabel = newMiddle.label
        middle.accessibilityHint = newMiddle.hint
        words.setNeedsLayout()
    }

    // MARK: The clipboard

    /// A copy has just joined the history by itself. The symbol of the clipboard is filled for a second, or as soon as
    /// the bar is back. While something covers the bar, it is transparent at first and hidden only later.
    func showJoin(isCovered: Bool) {
        guard !isHidden, !isCovered else {
            owesJoinSign = true
            return
        }
        owesJoinSign = false
        joinSign?.cancel()
        joinSign = Task { [weak self] in
            self?.setClipboard("clipboard.fill")
            try? await Task.sleep(for: .seconds(1))
            // Another copy has joined, and starts the second again.
            guard !Task.isCancelled else { return }
            self?.setClipboard("clipboard")
        }
    }

    override var isHidden: Bool {
        didSet { if !isHidden, owesJoinSign { showJoin(isCovered: false) } }
    }

    private func setClipboard(_ symbol: String) {
        guard clipboard.symbol != symbol else { return }
        clipboard.symbol = symbol
        if let image = clipboard.imageView { Motion.fadeIn(image) }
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
}

extension TopBar.Middle {
    fileprivate var isNotice: Bool { if case .notice = self { true } else { false } }
    /// Only a text that a tap types right away stands out.
    fileprivate var isCalm: Bool {
        switch self {
        case .undo, .writing, .recordingWaits: true
        case .insertLast, .notice: false
        }
    }
    fileprivate var fill: UIColor {
        switch self {
        case .undo, .writing, .recordingWaits: Theme.tool
        case .insertLast: Theme.accentSoft
        case .notice: Theme.chip
        }
    }

    fileprivate var title: String {
        switch self {
        case .undo: String(localized: "Undo")
        case .insertLast(mayBeInserted: false): String(localized: "Insert last")
        case .insertLast(mayBeInserted: true): String(localized: "Insert again?")
        case .writing: String(localized: "Writing…")
        case .recordingWaits(isSaved: true): String(localized: "Recording saved")
        case .recordingWaits(isSaved: false): String(localized: "Get the text")
        case .notice(let text, _, _, _): text
        }
    }
    /// For the first of three places, which is 80 points wide on the smaller iPhones.
    fileprivate var shortTitle: String {
        switch self {
        case .insertLast(mayBeInserted: false): String(localized: "Insert")
        case .insertLast(mayBeInserted: true): String(localized: "Again?", comment: "Insert the text again?")
        case .undo, .writing, .recordingWaits, .notice: title
        }
    }
    fileprivate var label: String {
        switch self {
        case .undo: String(localized: "Undo last insertion")
        case .insertLast: String(localized: "Insert last dictation")
        case .writing: String(localized: "Writing what you said…")
        case .recordingWaits(isSaved: true): String(localized: "Recording saved. Get the text")
        case .recordingWaits(isSaved: false): String(localized: "Get the text")
        case .notice(_, let spoken, _, _): spoken
        }
    }
    fileprivate var hint: String {
        switch self {
        case .undo: String(localized: "Removes what was just inserted")
        case .insertLast(mayBeInserted: false): String(localized: "Types the waiting text at the cursor")
        case .insertLast(mayBeInserted: true):
            String(localized: "It may already be in your text. Check before you insert it.")
        case .writing, .recordingWaits: String(localized: "Shows the dictation that still waits")
        case .notice(_, _, _, opensApp: true): String(localized: "Opens the app")
        case .notice(_, _, _, opensApp: false): String(localized: "Hides this message")
        }
    }
    fileprivate var identifier: String {
        switch self {
        case .undo: "undo"
        case .insertLast: "insert-last"
        case .writing: "writing-chip"
        case .recordingWaits: "recording-waits"
        case .notice: "notice"
        }
    }
    fileprivate var symbol: String? {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .insertLast: "text.insert"
        case .recordingWaits: "tray"
        // Beside suggested words, the button has only 80 points.
        case .writing: nil
        case .notice(_, _, _, let opensApp): opensApp ? "chevron.right" : nil
        }
    }
    fileprivate var color: UIColor {
        switch self {
        case .undo, .writing, .recordingWaits: Theme.text
        case .insertLast: Theme.accentText
        case .notice(_, _, .neutral, _): Theme.mutedText
        case .notice(_, _, .warning, _): Theme.warning
        case .notice(_, _, .error, _): Theme.destructive
        }
    }
}
