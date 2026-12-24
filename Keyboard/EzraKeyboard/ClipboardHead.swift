import EzraFormatting
import EzraIPC
import UIKit

/// The top of the clipboard: its name, a button that deletes everything that is not pinned, and the "…" with the
/// settings, the glossary and the keyboard test behind it. What a button opens or asks takes the place of the name.
final class ClipboardHead: UIView {
    /// A finger landed on one of the buttons.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onShortcut: ((KeyboardShortcut) -> Void)?
    var onEraseAll: (() -> Void)?

    struct Count: Equatable {
        let all: Int
        let pinned: Int
    }

    private enum Mode {
        case title
        case asksToErase
        case shortcuts
    }

    /// Where VoiceOver starts.
    let title = UILabel()
    private let appName: String
    private let offered: [KeyboardShortcut]
    private let erase = ToolButton(
        "trash", label: String(localized: "Delete all"), identifier: "clipboard-erase")
    private let more: ToolButton
    /// What stands there now, from the left to the right.
    private let row = UIStackView()
    private var mode = Mode.title
    private var height: CGFloat = 0
    /// Nil where there is no history to show.
    private var count: Count?

    private static let chipHeight: CGFloat = 34
    private static let chipRadius: CGFloat = 10

    /// - Parameter offered: what the "…" opens. Without anything, there is none.
    init(appName: String, offered: [KeyboardShortcut]) {
        self.appName = appName
        self.offered = offered
        more = ToolButton(
            "ellipsis",
            label: offered.contains(.keyboardTest)
                ? String(localized: "Shortcuts") : String(localized: "Settings and glossary"),
            identifier: "shortcuts")
        super.init(frame: .zero)
        // One row. Longer text would push a button out.
        maximumContentSizeCategory = .extraExtraLarge

        title.font = .label(.systemFont(ofSize: 16, weight: .semibold), max: 20)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.text
        // The longer question needs a little more than the narrowest phones have.
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        title.accessibilityTraits = .header
        title.accessibilityIdentifier = "clipboard-title"
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)
        erase.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        erase.addAction(UIAction { [weak self] _ in self?.change(to: .asksToErase) }, for: .touchUpInside)
        more.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        more.addAction(UIAction { [weak self] _ in self?.change(to: .shortcuts) }, for: .touchUpInside)

        row.alignment = .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ClipboardLayout.margin),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        fill()
    }

    required init?(coder: NSCoder) { nil }

    func use(height: CGFloat) {
        guard height != self.height else { return }
        self.height = height
        fill()
    }

    /// - Parameter count: of the copies. Nil where there is no history to show.
    func show(_ count: Count?) {
        guard count != self.count else { return }
        let couldErase = canErase
        self.count = count
        updateTitle()
        // Nothing is left to ask about.
        if mode == .asksToErase, !canErase { return change(to: .title) }
        if mode == .title, canErase != couldErase { fill() }
    }

    private var canErase: Bool { count.map { $0.all > $0.pinned } ?? false }

    private func change(to mode: Mode) {
        self.mode = mode
        fill()
        for view in row.arrangedSubviews { Motion.appear(view) }
        let first = mode == .shortcuts ? row.arrangedSubviews.first : title
        UIAccessibility.post(notification: .layoutChanged, argument: first)
    }

    private func updateTitle() {
        guard mode != .asksToErase else {
            title.text =
                count?.pinned ?? 0 > 0
                ? String(localized: "Delete all but pinned?") : String(localized: "Delete all?")
            title.accessibilityLabel = nil
            return
        }
        title.text = String(localized: "Clipboard")
        title.accessibilityLabel = count.map {
            $0.all == 1
                ? String(localized: "Clipboard, 1 item") : String(localized: "Clipboard, \($0.all) items")
        }
    }

    private func fill() {
        updateTitle()
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        let views: [UIView] =
            switch mode {
            case .title:
                [title] + (canErase ? [erase] : []) + (offered.isEmpty ? [] : [more])
            case .asksToErase:
                [
                    title,
                    makeAnswer(
                        String(localized: "Delete"), color: Theme.destructive,
                        identifier: "clipboard-erase-confirm"
                    ) { [weak self] in self?.onEraseAll?() },
                    makeAnswer(
                        String(localized: "Keep"), color: Theme.text, identifier: "clipboard-erase-keep"
                    ) {},
                ]
            case .shortcuts: offered.map(makeButton) + [makeSpace(), makeClose()]
            }
        for view in views {
            row.addArrangedSubview(view)
            (view as? ToolButton)?.use(height: height)
        }
        row.spacing = mode == .title ? 0 : 5
        // The name is above the text of the cards.
        row.isLayoutMarginsRelativeArrangement = mode != .shortcuts
        row.directionalLayoutMargins = .init(top: 0, leading: 9, bottom: 0, trailing: 0)
    }

    // MARK: Buttons

    /// Each of them ends what is open.
    private func connect(_ button: UIButton, action: @escaping () -> Void) {
        button.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        button.addAction(
            UIAction { [weak self] _ in
                self?.change(to: .title)
                action()
            }, for: .touchUpInside)
    }

    private func makeClose() -> UIView {
        let close = ToolButton("xmark", label: String(localized: "Close"), identifier: "shortcuts-close")
        connect(close) {}
        return close
    }

    private func makeSpace() -> UIView {
        let space = UIView()
        space.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        space.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        return space
    }

    private func makeAnswer(
        _ title: String, color: UIColor, identifier: String, action: @escaping () -> Void
    ) -> UIView {
        let button = makeChip()
        button.setTitle(title, size: 14, max: 16, weight: .semibold)
        button.configuration?.baseForegroundColor = color
        button.accessibilityIdentifier = identifier
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        connect(button, action: action)
        return button
    }

    private func makeButton(for shortcut: KeyboardShortcut) -> UIView {
        let (title, symbol, name) =
            switch shortcut {
            case .page(.glossary): (String(localized: "Glossary"), "text.book.closed", "glossary")
            case .page(let page):
                (String(localized: "\(appName) settings"), "slider.horizontal.3", page.rawValue)
            case .keyboardTest: (String(localized: "Test"), "stethoscope", "test")
            }
        let button = makeChip()
        button.configuration?.image = .symbol(symbol, size: 13, weight: .medium)
        button.configuration?.baseForegroundColor = Theme.text
        button.configuration?.imagePadding = 6
        // On the narrowest phone, three titles would leave less than a finger for each button.
        if !offered.contains(.keyboardTest) || shortcut == .keyboardTest {
            button.setTitle(title, size: 14, max: 16)
        } else {
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
        }
        button.accessibilityLabel = title
        button.accessibilityIdentifier = "shortcut-\(name)"
        button.setContentHuggingPriority(.required, for: .horizontal)
        // Where both titles do not fit, the longer one gives way. Otherwise the other could lose its whole word.
        if shortcut == .page(.customize) {
            button.setContentCompressionResistancePriority(.defaultHigh - 1, for: .horizontal)
        }
        connect(button) { [weak self] in self?.onShortcut?(shortcut) }
        return button
    }

    private func makeChip() -> UIButton {
        let button = UIButton(configuration: .plain())
        button.configuration?.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 11)
        // On the narrowest phones a title ends in "…" instead of breaking inside a word.
        button.configuration?.titleLineBreakMode = .byTruncatingTail
        button.setShape(cornerRadius: Self.chipRadius, inset: (height - Self.chipHeight) / 2)
        button.setFill(Theme.tool, pressed: Theme.toolPressed)
        return button
    }
}
