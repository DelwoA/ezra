import EzraFormatting
import EzraIPC
import UIKit

/// The result of the hidden keyboard test, in front of the keys.
final class KeyboardTestView: UIView {
    /// A finger landed on one of the buttons.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onClose: (() -> Void)?
    /// The text of the report, for the field the user types in.
    var onInsert: ((String) -> Void)?

    private let closeButton = UIButton(configuration: .plain())
    private let insertButton = UIButton(configuration: .plain())
    private let label = UILabel()
    private var report: KeyboardTestReport?

    init() {
        super.init(frame: .zero)
        backgroundColor = Theme.sheet
        accessibilityViewIsModal = true
        maximumContentSizeCategory = .extraExtraExtraLarge

        closeButton.configuration?.image = .symbol("xmark", size: 15, weight: .semibold)
        closeButton.configuration?.baseForegroundColor = Theme.text
        closeButton.setFill(Theme.control, pressed: Theme.functionKeyPressed)
        closeButton.setCapsule(inset: 6, stroke: Theme.hairline)
        closeButton.accessibilityIdentifier = "test-close"
        closeButton.accessibilityLabel = String(localized: "Close")
        closeButton.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)

        insertButton.setTitle(String(localized: "Insert result"), size: 14, max: 20)
        insertButton.configuration?.baseForegroundColor = Theme.onAccent
        insertButton.setFill(Theme.accent, pressed: Theme.accentPressed)
        insertButton.setCapsule(inset: 6)
        insertButton.accessibilityIdentifier = "test-insert"
        insertButton.accessibilityHint = String(localized: "Types the result at the cursor")
        insertButton.isHidden = true
        insertButton.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        insertButton.addAction(
            UIAction { [weak self] _ in
                guard let self, let report else { return }
                onInsert?(report.text)
            }, for: .touchUpInside)

        label.numberOfLines = 0
        label.font = .label(.systemFont(ofSize: 13), max: 20)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.text
        label.text = String(localized: "Listening for two seconds. Say something.")
        label.accessibilityIdentifier = "test-result"

        // Eleven lines do not fit on a phone that lies on its side.
        let scroll = UIScrollView()
        scroll.addSubview(label)
        for view in [closeButton, insertButton, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            closeButton.topAnchor.constraint(equalTo: topAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 48),
            closeButton.heightAnchor.constraint(equalToConstant: 48),
            insertButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            insertButton.topAnchor.constraint(equalTo: topAnchor),
            insertButton.heightAnchor.constraint(equalToConstant: 48),
            insertButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: closeButton.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            label.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -14),
            label.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -28),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ report: KeyboardTestReport) {
        self.report = report
        label.text = report.text
        insertButton.isHidden = false
        UIAccessibility.post(notification: .layoutChanged, argument: label)
    }
}
