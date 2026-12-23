import EzraIPC
import UIKit

/// The sheet in front of the keys during a dictation: cancel, the mode, done, and what the microphone hears.
final class ListeningSheetView: UIView {
    enum Content: Equatable {
        case starting
        /// The first audio has arrived.
        case listening(elapsed: TimeInterval)
        case transcribing
    }

    /// While a finger holds the microphone button.
    enum HoldHint {
        case swipeToCancel
        case releaseToCancel
    }

    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?
    var onMode: (() -> Void)?

    let waveform = WaveformView()
    private let cancelButton = UIButton(configuration: .plain())
    private let doneButton = UIButton(configuration: .plain())
    private let mode = ModeButton(.sheet)
    private let time = UILabel()
    private let dot = UILabel()
    private let title = UILabel()
    private let hint = UILabel()
    private var waveformHeight: NSLayoutConstraint?

    /// - Parameter globe: nil when iOS shows its own.
    init(globe: UIControl?) {
        super.init(frame: .zero)
        backgroundColor = Theme.sheet
        // The keys behind it stay out of reach for VoiceOver too.
        accessibilityViewIsModal = true
        // Without this, the fade would draw the whole sheet into a second layer first.
        layer.allowsGroupOpacity = false
        maximumContentSizeCategory = .extraExtraExtraLarge

        cancelButton.configuration?.image = .symbol("xmark", size: 15, weight: .semibold)
        cancelButton.configuration?.baseForegroundColor = Theme.text
        cancelButton.setFill(Theme.control, pressed: Theme.functionKeyPressed)
        cancelButton.accessibilityIdentifier = "cancel"
        cancelButton.accessibilityLabel = String(localized: "Cancel")
        cancelButton.accessibilityHint = String(localized: "Throws the recording away")
        cancelButton.addAction(UIAction { [weak self] _ in self?.onCancel?() }, for: .touchUpInside)
        doneButton.configuration?.baseForegroundColor = Theme.onAccent
        doneButton.configuration?.activityIndicatorColorTransformer = .init { _ in Theme.accent }
        doneButton.accessibilityIdentifier = "done"
        doneButton.accessibilityLabel = String(localized: "Done")
        doneButton.accessibilityHint = String(localized: "Stops recording and inserts the text")
        doneButton.addAction(UIAction { [weak self] _ in self?.onDone?() }, for: .touchUpInside)
        mode.setCapsule(inset: 8)
        mode.onTap = { [weak self] in self?.onMode?() }

        time.font = .label(.monospacedSystemFont(ofSize: 14, weight: .medium), max: 22)
        time.accessibilityTraits.insert(.updatesFrequently)
        time.accessibilityIdentifier = "elapsed"
        dot.text = "·"
        dot.isAccessibilityElement = false
        title.accessibilityIdentifier = "listening-status"
        hint.accessibilityIdentifier = "hold-hint"
        for label in [dot, title] {
            label.font = .label(.systemFont(ofSize: 14, weight: .medium), max: 22)
            label.textColor = Theme.secondaryText
        }
        hint.font = .label(.systemFont(ofSize: 12, weight: .medium), max: 18)
        for label in [time, dot, title, hint] { label.adjustsFontForContentSizeCategory = true }

        let caption = UIStackView(arrangedSubviews: [time, dot, title])
        caption.spacing = 6
        let stage = UIStackView(arrangedSubviews: [waveform, caption])
        stage.axis = .vertical
        stage.alignment = .center
        stage.spacing = 12
        let line = UIView()
        line.backgroundColor = Theme.hairline
        for view in [cancelButton, doneButton, mode, stage, hint, line, globe].compactMap(\.self) {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let waveformHeight = waveform.heightAnchor.constraint(equalToConstant: 52)
        self.waveformHeight = waveformHeight
        // The circles are 36 points, 12 from the top and 14 from the sides. What reacts is larger.
        for button in [cancelButton, doneButton] {
            button.setCapsule(inset: 6)
            button.configuration?.background.backgroundInsets = .init(
                top: 6, leading: 6, bottom: 6, trailing: 6)
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 48),
                button.heightAnchor.constraint(equalToConstant: 48),
                button.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            ])
        }
        cancelButton.configuration?.background.strokeColor = Theme.hairline
        cancelButton.configuration?.background.strokeWidth = 1
        // Between the two rows of buttons.
        let middle = UILayoutGuide()
        addLayoutGuide(middle)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: 0.5),
            cancelButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            mode.centerXAnchor.constraint(equalTo: centerXAnchor),
            mode.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            mode.heightAnchor.constraint(equalToConstant: 44),
            middle.topAnchor.constraint(equalTo: topAnchor, constant: 48),
            middle.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -46),
            stage.centerXAnchor.constraint(equalTo: centerXAnchor),
            stage.centerYAnchor.constraint(equalTo: middle.centerYAnchor),
            waveformHeight,
            waveform.widthAnchor.constraint(equalToConstant: WaveformView.width),
            hint.centerXAnchor.constraint(equalTo: centerXAnchor),
            hint.centerYAnchor.constraint(equalTo: bottomAnchor, constant: -28),
        ])
        if let globe {
            NSLayoutConstraint.activate([
                globe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
                globe.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
                globe.widthAnchor.constraint(equalToConstant: 48),
                globe.heightAnchor.constraint(equalToConstant: 48),
            ])
        }
        show(hint: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Where VoiceOver goes when the sheet opens, so that the same double tap that started also stops.
    var firstElement: UIView { doneButton }

    func use(_ metrics: KeyboardMetrics) {
        waveformHeight?.constant = metrics.waveform
    }

    func show(mode newMode: DictationMode) {
        mode.show(newMode)
    }

    func show(hint newHint: HoldHint?) {
        hint.isHidden = newHint == nil
        switch newHint {
        case .swipeToCancel:
            hint.text = "‹ " + String(localized: "Swipe left to cancel")
            hint.textColor = Theme.mutedText
        case .releaseToCancel:
            hint.text = String(localized: "Release to cancel")
            hint.textColor = Theme.destructive
        case nil: hint.text = nil
        }
    }

    func show(_ content: Content, title text: String) {
        title.text = text
        var elapsed: TimeInterval?
        var isWorking = false
        switch content {
        case .starting: title.textColor = Theme.mutedText
        case .listening(let time):
            elapsed = time
            title.textColor = Theme.secondaryText
        case .transcribing:
            isWorking = true
            title.textColor = Theme.accentText
        }

        if elapsed == nil { waveform.rest() }
        waveform.isDim = elapsed == nil
        for view in [time, dot] { view.isHidden = elapsed == nil }
        if let elapsed { show(elapsed: elapsed) }

        // The mode can change until the recording ends.
        mode.isEnabled = !isWorking
        doneButton.isEnabled = elapsed != nil
        doneButton.alpha = elapsed != nil || isWorking ? 1 : 0.5
        doneButton.configuration?.showsActivityIndicator = isWorking
        doneButton.configuration?.image =
            isWorking ? nil : .symbol("checkmark", size: 16, weight: .bold)
        doneButton.setFill(isWorking ? Theme.control : Theme.accent, pressed: Theme.accentPressed)
    }

    private func show(elapsed: TimeInterval) {
        let seconds = max(0, Int(elapsed))
        time.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
        time.textColor = elapsed >= DictationLimit.warning ? Theme.warning : Theme.text
        let spoken = Duration.seconds(seconds).formatted(
            .units(allowed: [.minutes, .seconds], width: .wide))
        time.accessibilityLabel = String(localized: "Recording, \(spoken)")
    }
}
