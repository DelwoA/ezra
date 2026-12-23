import EzraFormatting
import EzraIPC
import UIKit

/// The default view: a large microphone, one line of help or one action, and a row of keys.
final class DictationPadView: UIView {
    var onMic: (() -> Void)?
    var onAction: ((Action) -> Void)?

    /// What the pill under the microphone does. One at a time.
    enum Action: Equatable {
        case undo
        case insertLast
        case cancel

        fileprivate var title: String {
            switch self {
            case .undo: String(localized: "Undo last insertion")
            case .insertLast: String(localized: "Insert last dictation")
            case .cancel: String(localized: "Cancel")
            }
        }
        fileprivate var hint: String {
            switch self {
            case .undo: String(localized: "Removes the dictated text again")
            case .insertLast: String(localized: "Types the waiting text at the cursor")
            case .cancel: String(localized: "Throws the recording away")
            }
        }
        fileprivate var identifier: String {
            switch self {
            case .undo: "undo"
            case .insertLast: "insert-last"
            case .cancel: "cancel"
            }
        }
        fileprivate var symbol: String {
            switch self {
            case .undo: "arrow.uturn.backward"
            case .insertLast: "text.insert"
            case .cancel: "xmark"
            }
        }
    }

    let keys: KeyGridView
    private let mic = UIButton(configuration: .filled())
    private let pill = UIButton(configuration: .gray())
    private let detail = UILabel()
    private let middle: UIStackView
    private var action: Action?

    init(keys: KeyGridView) {
        self.keys = keys
        let side = UIStackView(arrangedSubviews: [detail, pill])
        middle = UIStackView(arrangedSubviews: [mic, side])
        super.init(frame: .zero)
        // Three lines of help still fit at this size. VoiceOver reads all of it at any size.
        maximumContentSizeCategory = .extraExtraExtraLarge

        mic.configuration?.cornerStyle = .capsule
        mic.accessibilityIdentifier = "mic-button"
        mic.addAction(UIAction { [weak self] _ in self?.onMic?() }, for: .touchUpInside)
        pill.configuration?.cornerStyle = .capsule
        pill.configuration?.imagePadding = 6
        pill.configuration?.preferredSymbolConfigurationForImage = .init(scale: .small)
        pill.addAction(
            UIAction { [weak self] _ in
                guard let self, let action else { return }
                onAction?(action)
            }, for: .touchUpInside)
        detail.font = .preferredFont(forTextStyle: .footnote)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center
        detail.numberOfLines = 0
        detail.adjustsFontForContentSizeCategory = true
        detail.adjustsFontSizeToFitWidth = true
        detail.minimumScaleFactor = 0.7
        detail.accessibilityIdentifier = "detail"
        detail.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

        side.axis = .vertical
        side.alignment = .center
        side.spacing = 8
        middle.alignment = .center
        middle.spacing = 10
        for view in [middle, keys] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let center = UILayoutGuide()
        addLayoutGuide(center)
        NSLayoutConstraint.activate([
            mic.widthAnchor.constraint(equalToConstant: 72),
            mic.heightAnchor.constraint(equalToConstant: 72),
            center.topAnchor.constraint(equalTo: topAnchor),
            center.bottomAnchor.constraint(equalTo: keys.topAnchor),
            middle.centerXAnchor.constraint(equalTo: centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: center.centerYAnchor),
            middle.heightAnchor.constraint(lessThanOrEqualTo: center.heightAnchor),
            middle.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
            keys.leadingAnchor.constraint(equalTo: leadingAnchor),
            keys.trailingAnchor.constraint(equalTo: trailingAnchor),
            keys.bottomAnchor.constraint(equalTo: bottomAnchor),
            keys.heightAnchor.constraint(equalToConstant: 52),
        ])
        updateAxis()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (view: DictationPadView, _) in
            view.updateAxis()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// A phone on its side has room beside the microphone and not below it.
    private func updateAxis() {
        middle.axis = traitCollection.verticalSizeClass == .compact ? .horizontal : .vertical
    }

    func show(_ status: KeyboardStatus, detail text: String?, action newAction: Action?) {
        detail.text = text
        detail.isHidden = text == nil
        action = newAction
        pill.isHidden = newAction == nil
        if let newAction {
            pill.configuration?.title = newAction.title
            pill.configuration?.image = UIImage(systemName: newAction.symbol)
            pill.accessibilityIdentifier = newAction.identifier
            pill.accessibilityHint = newAction.hint
        }

        var symbol = "mic.fill"
        var color = UIColor.tintColor
        var label = String(localized: "Dictate")
        var hint: String?
        var isEnabled = true
        var isWorking = false
        switch status {
        case .noFullAccess, .noSharedFolder:
            symbol = "mic.slash.fill"
            color = .systemGray
            hint = String(localized: "Not available yet")
        case .dictation(.preparing):
            color = .systemGray
            label = String(localized: "Cancel")
        case .dictation(.recording):
            symbol = "stop.fill"
            color = .systemRed
            label = String(localized: "Stop")
            hint = String(localized: "Stops recording and inserts the text")
        case .dictation(.transcribing):
            label = String(localized: "Transcribing")
            isEnabled = false
            isWorking = true
        case .dictation(.sessionOff): hint = String(localized: "Opens the app and starts recording")
        case .dictation(.ready): hint = String(localized: "Starts recording")
        case .dictation: break
        }
        mic.configuration?.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold))
        mic.configuration?.baseBackgroundColor = color
        mic.configuration?.showsActivityIndicator = isWorking
        mic.isEnabled = isEnabled
        mic.accessibilityLabel = label
        mic.accessibilityHint = hint
    }
}
