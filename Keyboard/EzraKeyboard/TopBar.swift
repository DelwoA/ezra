import EzraIPC
import UIKit

/// Stays in place in both views: the mode, what is happening, and the way to the other view.
final class TopBar: UIView {
    var onModeChange: ((DictationMode) -> Void)?
    var onSwitchView: (() -> Void)?

    let waveform = WaveformView()
    private let modes = UISegmentedControl()
    private let title = UILabel()
    private let time = UILabel()
    private let switchButton = UIButton(configuration: .gray())

    init(mode: DictationMode) {
        super.init(frame: .zero)
        for (index, mode) in DictationMode.allCases.enumerated() {
            modes.insertSegment(withTitle: mode.title, at: index, animated: false)
        }
        modes.selectedSegmentIndex = DictationMode.allCases.firstIndex(of: mode) ?? 0
        modes.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                onModeChange?(DictationMode.allCases[modes.selectedSegmentIndex])
            }, for: .valueChanged)
        modes.accessibilityIdentifier = "mode"

        title.font = .preferredFont(forTextStyle: .footnote)
        title.textColor = .secondaryLabel
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        title.accessibilityIdentifier = "status"
        time.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
        time.accessibilityIdentifier = "elapsed"

        switchButton.addAction(UIAction { [weak self] _ in self?.onSwitchView?() }, for: .touchUpInside)
        modes.setContentCompressionResistancePriority(.required, for: .horizontal)
        modes.setContentHuggingPriority(.required, for: .horizontal)
        switchButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        switchButton.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [modes, title, waveform, time, switchButton])
        row.spacing = 8
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            waveform.heightAnchor.constraint(equalToConstant: 28),
            switchButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter elapsed: not nil while recording, when the waveform replaces the title.
    func show(title text: String, spoken: String, elapsed: TimeInterval?) {
        title.text = text
        title.accessibilityLabel = spoken
        title.isHidden = elapsed != nil
        waveform.isHidden = elapsed == nil
        time.isHidden = elapsed == nil
        if let elapsed {
            let seconds = max(0, Int(elapsed))
            time.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
            time.accessibilityLabel = "Recording, \(seconds) seconds"
        }
    }

    func showsKeys(_ showsKeys: Bool) {
        switchButton.configuration?.title = showsKeys ? nil : "ABC"
        switchButton.configuration?.image = showsKeys ? UIImage(systemName: "mic.fill") : nil
        switchButton.accessibilityLabel = showsKeys ? "Dictate" : "Letters"
        switchButton.accessibilityIdentifier = showsKeys ? "show-pad" : "show-keys"
    }
}

extension DictationMode {
    var title: String {
        switch self {
        case .prompt: "Prompt"
        case .dictation: "Dictation"
        }
    }
}
