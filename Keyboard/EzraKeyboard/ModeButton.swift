import EzraIPC
import UIKit

/// Shows the mode and switches to the other one. Above the keys and on the listening sheet.
final class ModeButton: UIButton {
    enum Style {
        case bar
        /// Tinted, because the sheet has nothing else in the accent colour on the left.
        case sheet
    }

    var onTap: (() -> Void)?
    private var mode: DictationMode?

    init(_ style: Style) {
        super.init(frame: .zero)
        configuration = .plain()
        configuration?.imagePadding = 5
        configuration?.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 12)
        configuration?.titleLineBreakMode = .byTruncatingTail
        configuration?.imageColorTransformer = .init { _ in Theme.accentText }
        switch style {
        case .bar:
            configuration?.baseForegroundColor = Theme.text
            setFill(Theme.functionKey, pressed: Theme.functionKeyPressed)
        case .sheet:
            configuration?.baseForegroundColor = Theme.accentText
            setFill(Theme.accentSoft, pressed: Theme.control)
        }
        accessibilityIdentifier = "mode"
        accessibilityLabel = String(localized: "Mode")
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ newMode: DictationMode) {
        guard newMode != mode else { return }
        let isChange = mode != nil && window != nil && !UIAccessibility.isReduceMotionEnabled
        mode = newMode
        let change = { [self] in
            setTitle(newMode.title, size: 13, max: 18)
            configuration?.image = .symbol(newMode.symbol, size: 12, weight: .medium)
        }
        if isChange {
            UIView.transition(
                with: self, duration: 0.12, options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: change)
        } else {
            change()
        }
        accessibilityValue = newMode.title
        accessibilityHint = newMode.switchHint
    }
}

extension DictationMode {
    fileprivate var title: String {
        switch self {
        case .prompt: String(localized: "Prompt")
        case .dictation: String(localized: "Dictation")
        }
    }
    fileprivate var symbol: String {
        switch self {
        case .prompt: "sparkles"
        case .dictation: "text.quote"
        }
    }
    fileprivate var switchHint: String {
        switch self {
        case .prompt: String(localized: "Switches to Dictation, which keeps your wording")
        case .dictation: String(localized: "Switches to Prompt, which is made for AI prompts")
        }
    }
}
