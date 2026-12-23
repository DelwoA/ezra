import UIKit

/// The keyboard's colours and sizes. The values are in `Palette`.
enum Theme {
    /// Behind the keys and the listening sheet. A plain colour, which costs no memory.
    static let background = UIColor(Palette.panel)
    /// White keys on a light keyboard, as people know them.
    static let key = UIColor(.init(dark: Palette.raised.dark, light: Palette.card.light))
    static let functionKey = UIColor(.init(dark: Palette.card.dark, light: Palette.tray.light))
    static let keyShadow = UIColor(white: 0, alpha: 0.28)
    /// Buttons that are not the main one.
    static let control = UIColor(.init(dark: Palette.raised.dark, light: Palette.card.light))

    static let text = UIColor(Palette.text)
    static let secondaryText = UIColor(Palette.secondary)
    static let mutedText = UIColor(Palette.muted)

    static let accent = UIColor(Palette.accent)
    static let accentPressed = UIColor(Palette.accentPressed)
    static let accentSoft = UIColor(Palette.accent, opacity: Palette.softOpacity)
    static let onAccent = UIColor(Palette.onAccent)

    static let cornerRadius: CGFloat = 6
    static let topBarHeight: CGFloat = 44
}

extension UIFont {
    /// Follows the text size the user chose, up to the size that still fits in the keyboard.
    static func keyboard(
        _ size: CGFloat, max: CGFloat, weight: Weight = .regular, for traits: UITraitCollection
    ) -> UIFont {
        // iOS makes its own text heavier with Bold Text on, but not text that a view draws itself.
        let weight = traits.legibilityWeight == .bold ? .semibold : weight
        return UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .systemFont(ofSize: size, weight: weight), maximumPointSize: max, compatibleWith: traits)
    }
}

extension UIButton {
    /// Fills the button with one colour, and with another while a finger is on it.
    func setFill(_ color: UIColor, pressed: UIColor) {
        configurationUpdateHandler = { button in
            button.configuration?.background.backgroundColor = button.isHighlighted ? pressed : color
            button.alpha = button.isEnabled ? 1 : 0.5
        }
        setNeedsUpdateConfiguration()
    }
}
