import EzraIPC
import UIKit

/// What the clipboard says where there are no cards: why, and what the user can do.
final class ClipboardMessage: UIView {
    enum Kind: Equatable {
        case nothingYet
        /// The user has not switched the history on.
        case off
        /// Without it, iOS gives the keyboard neither the clipboard nor the folder with the copies.
        case noFullAccess
        /// For example while the iPhone is locked.
        case unreadable
    }

    var onTouchDown: (() -> Void)?
    /// The user wants to switch the history on.
    var onTurnOn: (() -> Void)?

    private let symbol = UIImageView(image: .symbol("clipboard", size: 24, weight: .regular))

    /// - Parameters:
    ///   - lifetime: how long copies stay once the history is on.
    ///   - canOpenApp: whether the keyboard can bring the user to the switch. Otherwise the text says where it is.
    init(_ kind: Kind, appName: String, lifetime: ClipboardOptions.Lifetime, canOpenApp: Bool) {
        super.init(frame: .zero)
        let title = UILabel()
        title.text = kind.title
        title.font = .label(.systemFont(ofSize: 15.5, weight: .semibold), max: 24)
        title.textColor = Theme.text
        title.accessibilityTraits = .header
        let detail = UILabel()
        detail.text = kind.detail(appName: appName, lifetime: lifetime, canOpenApp: canOpenApp)
        detail.font = .label(.systemFont(ofSize: 13.5), max: 22)
        detail.textColor = Theme.secondaryText
        for label in [title, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textAlignment = .center
        }
        symbol.tintColor = Theme.mutedText
        symbol.contentMode = .center

        let stack = UIStackView(arrangedSubviews: [symbol, title, detail])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.setCustomSpacing(8, after: symbol)
        if kind == .off, canOpenApp {
            stack.setCustomSpacing(6, after: detail)
            stack.addArrangedSubview(makeButton(appName: appName))
        }

        // With large text, or with the phone on its side, it may not fit.
        let scroll = UIScrollView()
        scroll.hideEdgeEffects()
        for view in [scroll, stack] { view.translatesAutoresizingMaskIntoConstraints = false }
        scroll.addSubview(stack)
        addSubview(scroll)
        let content = scroll.contentLayoutGuide
        // As high as the place for it, unless the words need more.
        let height = content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            height,
            content.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: stack.heightAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -40),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
    }

    required init?(coder: NSCoder) { nil }

    /// The picture is the first thing to go where there is little room.
    func use(_ metrics: KeyboardMetrics) {
        symbol.isHidden =
            metrics != .upright || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    private func makeButton(appName: String) -> UIButton {
        let button = UIButton(configuration: .plain())
        button.setTitle(String(localized: "Turn on in \(appName)"), size: 14.5, max: 20, weight: .semibold)
        button.configuration?.baseForegroundColor = Theme.accentText
        button.configuration?.contentInsets = .init(top: 0, leading: 16, bottom: 0, trailing: 16)
        button.setShape(cornerRadius: 11, inset: 3)
        button.setFill(Theme.accentSoft, pressed: Theme.toolPressed)
        button.accessibilityIdentifier = "clipboard-turn-on"
        button.accessibilityHint = String(localized: "Opens the app")
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        button.onTouchDown { [weak self] in self?.onTouchDown?() }
        button.addAction(UIAction { [weak self] _ in self?.onTurnOn?() }, for: .touchUpInside)
        return button
    }
}

extension ClipboardMessage.Kind {
    fileprivate var title: String {
        switch self {
        case .nothingYet: String(localized: "Nothing here yet.")
        case .off: String(localized: "Clipboard history is off.")
        case .noFullAccess: String(localized: "The clipboard needs Full Access.")
        case .unreadable: String(localized: "The history cannot be read now.")
        }
    }

    fileprivate func detail(
        appName: String, lifetime: ClipboardOptions.Lifetime, canOpenApp: Bool
    ) -> String {
        switch self {
        case .nothingYet:
            String(localized: "Copy something while this keyboard is open, or just before you open it.")
        case .off where canOpenApp:
            String(
                localized:
                    "Turn it on in \(appName), and this keyboard keeps what you copy for \(lifetime.words), on this iPhone only."
            )
        case .off:
            String(
                localized:
                    "Turn it on in \(appName) under Customize, Clipboard. This keyboard then keeps what you copy for \(lifetime.words), on this iPhone only."
            )
        case .noFullAccess:
            String(localized: "In Settings: Apps, \(appName), Keyboards, Allow Full Access.")
        case .unreadable:
            String(localized: "Unlock the iPhone. If that does not help, clear it in \(appName).")
        }
    }
}

extension ClipboardOptions.Lifetime {
    var words: String {
        switch self {
        case .hour: String(localized: "1 hour")
        case .day: String(localized: "24 hours")
        case .week: String(localized: "7 days")
        }
    }
}
