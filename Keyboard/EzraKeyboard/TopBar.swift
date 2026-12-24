import EzraFormatting
import EzraIPC
import UIKit

/// The row above the keys: the clipboard, three suggested words, and the microphone. A message or an action takes the
/// place of words.
final class TopBar: UIView, UIGestureRecognizerDelegate {
    /// What stands in the middle instead of words. Nothing most of the time.
    enum Middle: Equatable {
        case undo
        case insertLast(mayBeInserted: Bool)
        /// The app has a recording without a text.
        case getText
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

    /// The disc of the microphone, which turns into the check mark.
    func micFrame(in view: UIView) -> CGRect { mic.convert(mic.circle, to: view) }

    /// - Parameter frame: where the check mark was, in this view.
    func morphMic(from frame: CGRect) { mic.morph(from: frame, in: self) }

    /// - Parameter holdsDictation: a tap on the microphone first gets the text of the last dictation, or says that it waits.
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
            case .dictation(.sessionOff), .dictation(.needsSetup):
                String(localized: "Opens the app and starts recording")
            case .dictation(.soundWaiting): String(localized: "Gets the text of your last dictation")
            case .dictation(.resultWaiting) where holdsDictation:
                String(localized: "Says that a text still waits. The next tap starts recording.")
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

    /// Messages need the whole middle. Undo and a waiting dictation only need the first place.
    private func coverWords() {
        middle.isHidden = shown == nil
        words.hasOffer = shown.map { !$0.isNotice } ?? false
        words.isCovered = shown?.isNotice ?? false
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
    fileprivate var fill: UIColor {
        switch self {
        case .undo: Theme.tool
        case .insertLast, .getText: Theme.accentSoft
        case .notice: Theme.chip
        }
    }

    fileprivate var title: String {
        switch self {
        case .undo: String(localized: "Undo")
        case .insertLast(mayBeInserted: false): String(localized: "Insert last")
        case .insertLast(mayBeInserted: true): String(localized: "Insert again?")
        case .getText: String(localized: "Get the text")
        case .notice(let text, _, _, _): text
        }
    }
    /// For the first of three places, which is 80 points wide on the smaller iPhones.
    fileprivate var shortTitle: String {
        switch self {
        case .insertLast(mayBeInserted: false): String(localized: "Insert")
        case .insertLast(mayBeInserted: true): String(localized: "Again?", comment: "Insert the text again?")
        case .getText: String(localized: "Get text")
        case .undo, .notice: title
        }
    }
    fileprivate var label: String {
        switch self {
        case .undo: String(localized: "Undo last insertion")
        case .insertLast: String(localized: "Insert last dictation")
        case .getText: String(localized: "Get the text of your last dictation")
        case .notice(_, let spoken, _, _): spoken
        }
    }
    fileprivate var hint: String {
        switch self {
        case .undo: String(localized: "Removes what was just inserted")
        case .insertLast(mayBeInserted: false): String(localized: "Types the waiting text at the cursor")
        case .insertLast(mayBeInserted: true):
            String(localized: "It may already be in your text. Check before you insert it.")
        case .getText: String(localized: "The app writes it from the saved recording")
        case .notice(_, _, _, opensApp: true): String(localized: "Opens the app")
        case .notice(_, _, _, opensApp: false): String(localized: "Hides this message")
        }
    }
    fileprivate var identifier: String {
        switch self {
        case .undo: "undo"
        case .insertLast: "insert-last"
        case .getText: "get-text"
        case .notice: "notice"
        }
    }
    fileprivate var symbol: String? {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .insertLast: "text.insert"
        // Beside suggested words, the button has only 80 points.
        case .getText: nil
        case .notice(_, _, _, let opensApp): opensApp ? "chevron.right" : nil
        }
    }
    fileprivate var color: UIColor {
        switch self {
        case .undo: Theme.text
        case .insertLast, .getText: Theme.accentText
        case .notice(_, _, .neutral, _): Theme.mutedText
        case .notice(_, _, .warning, _): Theme.warning
        case .notice(_, _, .error, _): Theme.destructive
        }
    }
}
