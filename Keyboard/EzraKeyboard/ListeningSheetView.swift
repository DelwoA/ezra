import EzraFormatting
import EzraIPC
import UIKit

/// The sheet in place of the keys during a dictation: what the user has said so far, and below it X on the left and
/// the check mark on the right, where the thumbs are, with the waveform between them.
///
/// When no words come, a large waveform has their place. The sheet has no background of its own. The keyboard's
/// surface shows through.
final class ListeningSheetView: UIView {
    enum Content: Equatable {
        case starting
        /// The first audio has arrived. `isQuiet`: for a moment, none came any more.
        case listening(elapsed: TimeInterval, isQuiet: Bool)
        case transcribing
    }

    /// While a finger holds the microphone button.
    enum HoldHint {
        case swipeToCancel
        case releaseToCancel
    }

    /// Asked when a finger lands on one of the buttons. Right after the sheet has taken the place of another one, the finger
    /// may have been on its way to that one.
    var acceptsTouch: () -> Bool = { true } {
        didSet { for button in [cancelButton, doneButton] { button.acceptsTouch = acceptsTouch } }
    }
    /// A finger landed on one of the buttons.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?

    /// Everything but the words, which can leave in their own way.
    private let rest = UIView()
    private let words = WordsView()
    private let waveform = WaveformView()
    private let glow = GlowView()
    private let cancelButton = RoundButton(
        .quiet, symbol: "xmark", symbolSize: 18, color: Theme.text, diameter: 50)
    private let doneButton = RoundButton(
        .main, symbol: "checkmark", symbolSize: 24, color: Theme.onAccent, diameter: 60, glow: 5.5)
    private let time = UILabel()
    private let title = UILabel()
    private let hint = UILabel()
    private let caption = UIStackView()

    private var layout: ListeningLayout
    private var speech = SpeechHint()
    /// What the words say is in the text field now.
    private var isInserted = false
    private var waveformHeight: NSLayoutConstraint?
    private var forWords: [NSLayoutConstraint] = []
    private var forWaveform: [NSLayoutConstraint] = []

    /// The row with the two buttons.
    private static let dockHeight: CGFloat = 82

    /// - Parameters:
    ///   - globe: nil when iOS shows its own.
    ///   - hasWords: the layout to start with, until the app says whether it will send words.
    init(globe: UIControl?, hasWords: Bool) {
        layout = ListeningLayout(hasWords: hasWords, now: .now)
        super.init(frame: .zero)
        // The keys behind it stay out of reach for VoiceOver too.
        accessibilityViewIsModal = true
        // Without this, the fade would draw the whole sheet into a second layer first.
        layer.allowsGroupOpacity = false
        rest.layer.allowsGroupOpacity = false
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

        // In one row with the state, the time is the part that is never cut.
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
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

        for label in [time, title, hint] { caption.addArrangedSubview(label) }
        caption.alignment = .center
        for view in [glow, waveform, cancelButton, doneButton, caption, globe].compactMap(\.self) {
            view.translatesAutoresizingMaskIntoConstraints = false
            rest.addSubview(view)
        }
        for view in [rest, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let dock = UILayoutGuide()
        addLayoutGuide(dock)
        let stage = UILayoutGuide()
        addLayoutGuide(stage)
        NSLayoutConstraint.activate([
            rest.leadingAnchor.constraint(equalTo: leadingAnchor),
            rest.trailingAnchor.constraint(equalTo: trailingAnchor),
            rest.topAnchor.constraint(equalTo: topAnchor),
            rest.bottomAnchor.constraint(equalTo: bottomAnchor),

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
            caption.trailingAnchor.constraint(
                lessThanOrEqualTo: doneButton.leadingAnchor, constant: -14),

            stage.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stage.bottomAnchor.constraint(equalTo: dock.topAnchor),
            // On iPhones with a home button, the globe stands where the words would begin.
            words.leadingAnchor.constraint(
                equalTo: globe?.trailingAnchor ?? leadingAnchor, constant: globe == nil ? 20 : 3),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            words.topAnchor.constraint(equalTo: stage.topAnchor),
            words.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
            waveform.centerXAnchor.constraint(equalTo: centerXAnchor),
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
        let waveformHeight = waveform.heightAnchor.constraint(equalToConstant: 72)
        self.waveformHeight = waveformHeight
        forWaveform = [
            waveform.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            waveform.widthAnchor.constraint(equalToConstant: WaveformView.width),
            waveformHeight,
            caption.centerYAnchor.constraint(equalTo: dock.centerYAnchor),
        ]
        // Six points from bar to bar, where the phone is wide enough.
        let width = waveform.widthAnchor.constraint(equalToConstant: 192)
        width.priority = .defaultHigh
        forWords = [
            waveform.centerYAnchor.constraint(equalTo: dock.topAnchor, constant: 26),
            waveform.heightAnchor.constraint(equalToConstant: 34),
            width,
            waveform.trailingAnchor.constraint(
                lessThanOrEqualTo: doneButton.leadingAnchor, constant: -14),
            caption.centerYAnchor.constraint(equalTo: dock.topAnchor, constant: 57.5),
        ]
        arrange()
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

    /// The clock, from where it moves to the sheet that comes next. Nil if there is none.
    func timeFrame(in view: UIView) -> CGRect? {
        time.isHidden ? nil : time.convert(time.bounds, to: view)
    }

    /// - Parameter frame: where the microphone was, in the given view.
    func morphDone(from frame: CGRect, in view: UIView) { doneButton.morph(from: frame, in: view) }

    // MARK: With and without words

    /// For the next sheet, which starts in the same layout.
    var hasWords: Bool { layout.hasWords }

    private func arrange() {
        let hasWords = layout.hasWords
        NSLayoutConstraint.deactivate(hasWords ? forWaveform : forWords)
        NSLayoutConstraint.activate(hasWords ? forWords : forWaveform)
        // One row, or the time above the state.
        caption.axis = hasWords ? .horizontal : .vertical
        caption.spacing = hasWords ? 5 : 1
        let size: CGFloat = hasWords ? 13 : 17
        time.font = .label(
            .monospacedDigitSystemFont(ofSize: size, weight: .semibold), max: hasWords ? 18 : 24)
    }

    /// The waveform makes room for the words, or takes its place back.
    private func rearrange(animated: Bool) {
        guard animated else {
            arrange()
            if !hasWords { words.clear(animated: false) }
            return
        }
        let old = waveform.frame
        if Motion.isReduced { Motion.crossfade(rest.layer, 0.25) }
        arrange()
        layoutIfNeeded()
        if !Motion.isReduced {
            let new = waveform.frame
            waveform.transform = CGAffineTransform(translationX: old.midX - new.midX, y: old.midY - new.midY)
                .scaledBy(x: old.width / new.width, y: old.height / new.height)
            caption.alpha = 0
        }
        Motion.ease(0.25) { [self] in
            waveform.transform = .identity
            caption.alpha = 1
            if !hasWords { words.alpha = 0 }
        } completion: { [self] in
            if !hasWords { words.clear(animated: false) }
            // Empty now, and ready for words that may come back.
            words.alpha = 1
        }
    }

    /// The keyboard is back on screen, and asks the app again for the words.
    func appear() { layout.appear(now: .now) }

    /// The keyboard goes. Until the app answers again, nobody can say whether these are still the right words.
    func forgetWords() { words.clear(animated: true) }

    /// This text is in the field now, so it is what leaves the sheet, also where it differs from the last draft.
    func showInserted(_ text: String) {
        guard hasWords else { return }
        isInserted = true
        words.show(text, isSolid: true, animated: false)
    }

    /// Steps back for the keys. Words that were inserted go up instead, to where the text is.
    func leave(completion: @escaping () -> Void) {
        let animator = Motion.stepBack(isInserted ? rest : self)
        guard isInserted else { return animator.addCompletion { _ in completion() } }
        Motion.rise(words, completion: completion)
    }

    // MARK: State and loudness

    /// A new loudness, only for sound that has really arrived.
    func hear(_ level: Float) {
        speech.hear(level)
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

    /// - Parameters:
    ///   - live: what the app has understood so far. Empty until the first words come, and nil if there are none.
    ///   - animated: false while the keyboard catches up.
    func show(_ content: Content, words live: String?, title text: String, animated: Bool) {
        title.text = text
        var elapsed: TimeInterval?
        var isWorking = false
        var isSilent = true
        switch content {
        case .starting: title.textColor = Theme.mutedText
        case .listening(let time, let isQuiet):
            elapsed = time
            isSilent = isQuiet
            title.textColor = Theme.secondaryText
        case .transcribing:
            isWorking = true
            title.textColor = Theme.accentText
        }

        if isSilent {
            waveform.rest()
            light(up: 0, over: 0.35)
        }
        // Nobody listens, so nothing says so. The clock keeps its place and stands.
        let titleAlpha: CGFloat = elapsed != nil && isSilent ? 0 : 1
        if title.alpha != titleAlpha { Motion.ease(0.16) { self.title.alpha = titleAlpha } }
        waveform.isDim = elapsed == nil
        time.isHidden = elapsed == nil
        if let elapsed { show(elapsed: elapsed) }

        doneButton.isEnabled = elapsed != nil
        doneButton.alpha = elapsed != nil || isWorking ? 1 : 0.5
        doneButton.look = isWorking ? .quiet : .main
        doneButton.isWorking = isWorking

        switch layout.follow(offersWords: live != nil, isRecording: elapsed != nil, now: .now) {
        case .none: break
        case .atOnce: rearrange(animated: false)
        case .animated: rearrange(animated: animated)
        }
        words.isAsking = speech.isShown(elapsed: elapsed, words: live)
        // The app writes the result before it says that it is done. Until then, the last draft must not come back.
        if let live, !isInserted { words.show(live, isSolid: isWorking, animated: animated) }
    }

    private func show(elapsed: TimeInterval) {
        time.text = elapsed.clock
        time.textColor = elapsed >= DictationLimit.warning ? Theme.warning : Theme.text
        time.accessibilityLabel = String(localized: "Recording, \(elapsed.spoken)")
    }
}
