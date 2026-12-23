import EzraIPC
import UIKit

/// The sheet in front of the keys during a dictation: cancel, done, and what the microphone hears. If there is
/// no dictation, it says why.
final class ListeningView: UIView {
    enum Content: Equatable {
        case starting
        /// The first audio has arrived.
        case listening(elapsed: TimeInterval)
        case transcribing
        case notice(detail: String?, canRetry: Bool)
    }

    var onClose: (() -> Void)?
    /// Done while listening, and try again after a failure.
    var onConfirm: (() -> Void)?

    let waveform = WaveformView()
    private let closeButton = UIButton(configuration: .plain())
    private let confirmButton = UIButton(configuration: .plain())
    private let time = UILabel()
    private let title = UILabel()
    private let detail = UILabel()
    private var waveformHeight: NSLayoutConstraint?

    /// - Parameter globe: nil when iOS shows its own.
    init(globe: UIControl?) {
        super.init(frame: .zero)
        backgroundColor = Theme.background
        // The keys behind it stay out of reach for VoiceOver too.
        accessibilityViewIsModal = true
        // Without this, the fade would draw the whole sheet into a second layer first.
        layer.allowsGroupOpacity = false
        // Four lines of help still fit at this size. VoiceOver reads all of it at any size.
        maximumContentSizeCategory = .extraExtraExtraLarge

        closeButton.configuration?.image = Self.symbol("xmark")
        closeButton.configuration?.baseForegroundColor = Theme.text
        closeButton.setFill(Theme.control, pressed: Theme.functionKey)
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        confirmButton.configuration?.baseForegroundColor = Theme.onAccent
        confirmButton.setFill(Theme.accent, pressed: Theme.accentPressed)
        confirmButton.addAction(UIAction { [weak self] _ in self?.onConfirm?() }, for: .touchUpInside)

        time.font = UIFontMetrics(forTextStyle: .title2).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 22, weight: .medium))
        time.textColor = Theme.text
        time.accessibilityTraits.insert(.updatesFrequently)
        time.accessibilityIdentifier = "elapsed"
        title.font = .preferredFont(forTextStyle: .subheadline)
        title.textColor = Theme.secondaryText
        title.accessibilityIdentifier = "listening-status"
        detail.font = .preferredFont(forTextStyle: .footnote)
        detail.textColor = Theme.mutedText
        detail.numberOfLines = 0
        detail.minimumScaleFactor = 0.7
        detail.accessibilityIdentifier = "detail"
        for label in [time, title, detail] {
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            label.adjustsFontSizeToFitWidth = true
        }
        title.minimumScaleFactor = 0.7

        let middle = UIStackView(arrangedSubviews: [waveform, time, title, detail])
        middle.axis = .vertical
        middle.alignment = .center
        middle.spacing = 8
        for view in [closeButton, confirmButton, middle, globe].compactMap(\.self) {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let waveformHeight = waveform.heightAnchor.constraint(equalToConstant: 72)
        self.waveformHeight = waveformHeight
        for button in [closeButton, confirmButton] {
            button.configuration?.cornerStyle = .capsule
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 48),
                button.heightAnchor.constraint(equalToConstant: 48),
                button.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            ])
        }
        // Between the two buttons, so that long help can use the whole height.
        let width = middle.widthAnchor.constraint(equalToConstant: 320)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            confirmButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            waveformHeight,
            waveform.widthAnchor.constraint(equalTo: middle.widthAnchor),
            width,
            middle.centerXAnchor.constraint(equalTo: centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: centerYAnchor),
            middle.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 8),
            middle.leadingAnchor.constraint(
                greaterThanOrEqualTo: closeButton.trailingAnchor, constant: 10),
        ])
        if let globe {
            NSLayoutConstraint.activate([
                globe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
                globe.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
                globe.widthAnchor.constraint(equalToConstant: 48),
                globe.heightAnchor.constraint(equalToConstant: 46),
            ])
        }
        updateHeight()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (view: ListeningView, _) in
            view.updateHeight()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Where VoiceOver goes when the sheet opens, so that the same double tap that started also stops.
    var firstElement: UIView { confirmButton.isHidden ? closeButton : confirmButton }

    private func updateHeight() {
        waveformHeight?.constant = traitCollection.verticalSizeClass == .compact ? 52 : 72
    }

    private static func symbol(_ name: String) -> UIImage? {
        UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
    }

    func show(_ content: Content, title text: String) {
        title.text = text
        var elapsed: TimeInterval?
        var help: String?
        var isNotice = false
        var canConfirm = false
        var isWorking = false
        var canRetry = false
        switch content {
        case .starting: break
        case .listening(let time):
            elapsed = time
            canConfirm = true
        case .transcribing: isWorking = true
        case .notice(let detail, let retry):
            isNotice = true
            help = detail
            canRetry = retry
            canConfirm = retry
        }

        waveform.isHidden = isNotice
        if elapsed == nil { waveform.rest() }
        show(elapsed: elapsed)
        // The time keeps its place, so that nothing jumps when the recording starts or ends.
        time.isHidden = isNotice
        detail.text = help
        detail.isHidden = help == nil

        closeButton.accessibilityLabel = isNotice ? String(localized: "Close") : String(localized: "Cancel")
        closeButton.accessibilityHint =
            isNotice
            ? String(localized: "Goes back to the keys") : String(localized: "Throws the recording away")
        closeButton.accessibilityIdentifier = isNotice ? "close" : "cancel"
        confirmButton.isHidden = isNotice && !canRetry
        confirmButton.isEnabled = canConfirm
        confirmButton.configuration?.image = Self.symbol(isNotice ? "mic.fill" : "checkmark")
        confirmButton.configuration?.showsActivityIndicator = isWorking
        confirmButton.accessibilityLabel =
            isNotice ? String(localized: "Try again") : String(localized: "Done")
        confirmButton.accessibilityHint =
            isNotice
            ? String(localized: "Starts recording")
            : String(localized: "Stops recording and inserts the text")
        confirmButton.accessibilityIdentifier = isNotice ? "retry" : "done"
    }

    private func show(elapsed: TimeInterval?) {
        let seconds = max(0, Int(elapsed ?? 0))
        time.alpha = elapsed == nil ? 0 : 1
        time.isAccessibilityElement = elapsed != nil
        time.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
        let spoken = Duration.seconds(seconds).formatted(
            .units(allowed: [.minutes, .seconds], width: .wide))
        time.accessibilityLabel = String(localized: "Recording, \(spoken)")
    }
}
