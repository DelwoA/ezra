import EzraIPC
import UIKit

/// The sheet in place of the keys during a dictation: what the microphone hears, and below it X on the left and
/// the check mark on the right, where the thumbs are.
///
/// It has no background of its own. The keyboard's surface shows through.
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

    /// A finger landed on one of the buttons.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?

    private let waveform = WaveformView()
    private let glow = GlowView()
    private let cancelButton = RoundButton(
        .quiet, symbol: "xmark", symbolSize: 18, color: Theme.text, diameter: 50)
    private let doneButton = RoundButton(
        .main, symbol: "checkmark", symbolSize: 24, color: Theme.onAccent, diameter: 60, glow: 5.5)
    private let time = UILabel()
    private let title = UILabel()
    private let hint = UILabel()
    private var waveformHeight: NSLayoutConstraint?

    /// The row with the two buttons.
    private static let dockHeight: CGFloat = 82

    /// - Parameter globe: nil when iOS shows its own.
    init(globe: UIControl?) {
        super.init(frame: .zero)
        // The keys behind it stay out of reach for VoiceOver too.
        accessibilityViewIsModal = true
        // Without this, the fade would draw the whole sheet into a second layer first.
        layer.allowsGroupOpacity = false
        maximumContentSizeCategory = .extraExtraExtraLarge

        cancelButton.accessibilityIdentifier = "cancel"
        cancelButton.accessibilityLabel = String(localized: "Cancel")
        cancelButton.accessibilityHint = String(localized: "Throws the recording away")
        cancelButton.onTouchDown { [weak self] in self?.onTouchDown?(.cancel) }
        cancelButton.addAction(UIAction { [weak self] _ in self?.onCancel?() }, for: .touchUpInside)
        doneButton.accessibilityIdentifier = "done"
        doneButton.accessibilityLabel = String(localized: "Done")
        doneButton.accessibilityHint = String(localized: "Stops recording and inserts the text")
        doneButton.onTouchDown { [weak self] in self?.onTouchDown?(.recordingDone) }
        doneButton.addAction(UIAction { [weak self] _ in self?.onDone?() }, for: .touchUpInside)

        time.font = .label(.monospacedDigitSystemFont(ofSize: 17, weight: .semibold), max: 24)
        time.accessibilityTraits.insert(.updatesFrequently)
        time.accessibilityIdentifier = "elapsed"
        title.accessibilityIdentifier = "listening-status"
        hint.accessibilityIdentifier = "hold-hint"
        for label in [title, hint] { label.font = .label(.systemFont(ofSize: 13, weight: .medium), max: 18) }
        for label in [time, title, hint] {
            label.adjustsFontForContentSizeCategory = true
            // Between the buttons there are 140 points on the narrowest phone.
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.textAlignment = .center
        }

        let caption = UIStackView(arrangedSubviews: [time, title, hint])
        caption.axis = .vertical
        caption.alignment = .center
        caption.spacing = 1
        for view in [glow, waveform, cancelButton, doneButton, caption, globe].compactMap(\.self) {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let waveformHeight = waveform.heightAnchor.constraint(equalToConstant: 72)
        self.waveformHeight = waveformHeight
        let dock = UILayoutGuide()
        addLayoutGuide(dock)
        let stage = UILayoutGuide()
        addLayoutGuide(stage)
        NSLayoutConstraint.activate([
            dock.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            dock.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            dock.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            dock.heightAnchor.constraint(equalToConstant: Self.dockHeight - 6),
            cancelButton.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
            cancelButton.centerYAnchor.constraint(equalTo: dock.centerYAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: 50),
            cancelButton.heightAnchor.constraint(equalToConstant: 50),
            doneButton.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
            doneButton.centerYAnchor.constraint(equalTo: dock.centerYAnchor),
            doneButton.widthAnchor.constraint(equalToConstant: 60),
            doneButton.heightAnchor.constraint(equalToConstant: 60),
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.centerYAnchor.constraint(equalTo: dock.centerYAnchor),
            caption.trailingAnchor.constraint(
                lessThanOrEqualTo: doneButton.leadingAnchor, constant: -14),

            stage.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stage.bottomAnchor.constraint(equalTo: dock.topAnchor),
            waveform.centerXAnchor.constraint(equalTo: centerXAnchor),
            waveform.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            waveformHeight,
            waveform.widthAnchor.constraint(equalToConstant: WaveformView.width),
            // As high as the keyboard allows around the waveform, so that no edge cuts through it.
            glow.topAnchor.constraint(equalTo: topAnchor),
            glow.centerXAnchor.constraint(equalTo: centerXAnchor),
            glow.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            glow.widthAnchor.constraint(equalToConstant: 500),
        ])
        if let globe {
            NSLayoutConstraint.activate([
                globe.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
                globe.topAnchor.constraint(equalTo: topAnchor, constant: 2),
                globe.widthAnchor.constraint(equalToConstant: 44),
                globe.heightAnchor.constraint(equalToConstant: 44),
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

    /// The disc of the check mark, which starts as the microphone and ends as it.
    func doneFrame(in view: UIView) -> CGRect { doneButton.convert(doneButton.circle, to: view) }

    /// - Parameter frame: where the microphone was, in the given view.
    func morphDone(from frame: CGRect, in view: UIView) { doneButton.morph(from: frame, in: view) }

    /// A new loudness, only for sound that has really arrived.
    func hear(_ level: Float) {
        waveform.add(level)
        light(up: 0.55 + 0.45 * CGFloat(level), over: 0.12)
    }

    /// The light appears with the first audio and changes only when more arrives. With Reduce Motion it does not
    /// follow the voice.
    private func light(up strength: CGFloat, over duration: TimeInterval) {
        let strength = Motion.isReduced && strength > 0 ? 0.55 : strength
        guard glow.alpha != strength else { return }
        UIView.animate(withDuration: duration, delay: 0, options: [.curveLinear, .beginFromCurrentState]) {
            self.glow.alpha = strength
        }
    }

    func show(hint newHint: HoldHint?) {
        hint.isHidden = newHint == nil
        // It takes the place of the state, which VoiceOver has said already.
        title.isHidden = newHint != nil
        switch newHint {
        case .swipeToCancel:
            hint.text = "‹ " + String(localized: "Swipe left to cancel")
            hint.textColor = Theme.secondaryText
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

        if elapsed == nil {
            waveform.rest()
            light(up: 0, over: 0.35)
        }
        waveform.isDim = elapsed == nil
        time.isHidden = elapsed == nil
        if let elapsed { show(elapsed: elapsed) }

        doneButton.isEnabled = elapsed != nil
        doneButton.alpha = elapsed != nil || isWorking ? 1 : 0.5
        doneButton.look = isWorking ? .quiet : .main
        doneButton.isWorking = isWorking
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
