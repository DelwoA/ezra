import EzraIPC
import UIKit

/// The row above the keys: the mode, one line or one action, and the microphone.
final class TopBar: UIView {
    /// What the button in the middle does. One at a time.
    enum Action: Equatable {
        case undo
        case insertLast(mayBeInserted: Bool)
    }

    var onMode: (() -> Void)?
    var onMic: (() -> Void)?
    var onAction: ((Action) -> Void)?

    private let mode = UIButton(configuration: .plain())
    private let title = UILabel()
    private let action = UIButton(configuration: .plain())
    private let mic = UIButton(configuration: .plain())
    private var currentAction: Action?

    init() {
        super.init(frame: .zero)
        // One row of 44 points. Longer text would push the microphone out.
        maximumContentSizeCategory = .extraExtraLarge

        for button in [mode, action] {
            button.configuration?.cornerStyle = .capsule
            button.configuration?.buttonSize = .small
            button.configuration?.imagePadding = 5
            button.configuration?.preferredSymbolConfigurationForImage = .init(scale: .small)
            button.configuration?.titleLineBreakMode = .byTruncatingTail
        }
        mode.configuration?.baseForegroundColor = Theme.text
        mode.configuration?.image = UIImage(systemName: "chevron.up.chevron.down")
        mode.configuration?.imagePlacement = .trailing
        mode.setFill(Theme.control, pressed: Theme.functionKey)
        mode.accessibilityIdentifier = "mode"
        mode.accessibilityLabel = String(localized: "Mode")
        mode.addAction(UIAction { [weak self] _ in self?.onMode?() }, for: .touchUpInside)

        action.configuration?.baseForegroundColor = Theme.accent
        action.setFill(Theme.accentSoft, pressed: Theme.control)
        action.addAction(
            UIAction { [weak self] _ in
                guard let self, let currentAction else { return }
                onAction?(currentAction)
            }, for: .touchUpInside)

        mic.configuration?.cornerStyle = .capsule
        // The button is as high as the bar, and its colour a little lower.
        mic.configuration?.background.backgroundInsets = .init(top: 4, leading: 0, bottom: 4, trailing: 0)
        mic.accessibilityIdentifier = "mic-button"
        mic.accessibilityLabel = String(localized: "Dictate")
        mic.addAction(UIAction { [weak self] _ in self?.onMic?() }, for: .touchUpInside)

        title.font = .preferredFont(forTextStyle: .footnote)
        title.textColor = Theme.mutedText
        title.textAlignment = .center
        title.adjustsFontForContentSizeCategory = true
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        title.accessibilityIdentifier = "status"

        for button in [mode, mic] {
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        let middle = UIStackView(arrangedSubviews: [title, action])
        middle.axis = .vertical
        middle.alignment = .center
        let row = UIStackView(arrangedSubviews: [mode, middle, mic])
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            mode.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
            mic.widthAnchor.constraint(equalToConstant: 64),
            mic.heightAnchor.constraint(equalTo: heightAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(mode newMode: DictationMode) {
        mode.configuration?.title = newMode.title
        mode.accessibilityValue = newMode.title
        mode.accessibilityHint = newMode.switchHint
    }

    func show(_ status: KeyboardStatus, title text: String, spoken: String, action newAction: Action?) {
        title.text = text
        title.accessibilityLabel = spoken
        title.isHidden = newAction != nil

        currentAction = newAction
        action.isHidden = newAction == nil
        if let newAction {
            action.configuration?.title = newAction.title
            action.configuration?.image = UIImage(systemName: newAction.symbol)
            action.accessibilityIdentifier = newAction.identifier
            action.accessibilityLabel = newAction.label
            action.accessibilityHint = newAction.hint
        }

        let isPossible: Bool
        switch status {
        case .noFullAccess, .noSharedFolder:
            isPossible = false
            mic.accessibilityHint = String(localized: "Not available yet. Says what is missing.")
        case .dictation(.sessionOff), .dictation(.needsSetup):
            isPossible = true
            mic.accessibilityHint = String(localized: "Opens the app and starts recording")
        case .dictation:
            isPossible = true
            mic.accessibilityHint = String(localized: "Starts recording")
        }
        mic.configuration?.image = UIImage(
            systemName: isPossible ? "mic.fill" : "mic.slash.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        mic.configuration?.baseForegroundColor = isPossible ? Theme.onAccent : Theme.mutedText
        mic.setFill(
            isPossible ? Theme.accent : Theme.control,
            pressed: isPossible ? Theme.accentPressed : Theme.functionKey)
    }
}

extension TopBar.Action {
    fileprivate var title: String {
        switch self {
        case .undo: String(localized: "Undo")
        case .insertLast(mayBeInserted: false): String(localized: "Insert last")
        case .insertLast(mayBeInserted: true): String(localized: "Insert again?")
        }
    }
    fileprivate var label: String {
        switch self {
        case .undo: String(localized: "Undo last insertion")
        case .insertLast: String(localized: "Insert last dictation")
        }
    }
    fileprivate var hint: String {
        switch self {
        case .undo: String(localized: "Removes the dictated text again")
        case .insertLast(mayBeInserted: false): String(localized: "Types the waiting text at the cursor")
        case .insertLast(mayBeInserted: true):
            String(localized: "It may already be in your text. Check before you insert it.")
        }
    }
    fileprivate var identifier: String {
        switch self {
        case .undo: "undo"
        case .insertLast: "insert-last"
        }
    }
    fileprivate var symbol: String {
        switch self {
        case .undo: "arrow.uturn.backward"
        case .insertLast: "text.insert"
        }
    }
}

extension DictationMode {
    fileprivate var title: String {
        switch self {
        case .prompt: String(localized: "Prompt")
        case .dictation: String(localized: "Dictation")
        }
    }
    fileprivate var switchHint: String {
        switch self {
        case .prompt: String(localized: "Switches to Dictation, which keeps your wording")
        case .dictation: String(localized: "Switches to Prompt, which is made for AI prompts")
        }
    }
}
