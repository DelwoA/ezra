import UIKit

/// The keyboard's colours and sizes. The values are in `Palette`.
enum Theme {
    /// Behind the keys. A plain colour, which costs no memory.
    static let background = UIColor(.init(dark: Palette.page.dark, light: Palette.panel.light))
    /// Behind the listening sheet, a little lighter than the keys in the dark.
    static let sheet = UIColor(Palette.panel)
    static let hairline = UIColor(.init(dark: Palette.hairline.dark, light: Palette.tray.light))

    /// White keys on a light keyboard, as people know them.
    static let key = UIColor(.init(dark: Palette.raised.dark, light: Palette.card.light))
    static let keyPressed = UIColor(.init(dark: Palette.popup.dark, light: Palette.tray.light))
    static let functionKey = UIColor(Palette.tray)
    static let functionKeyPressed = UIColor(.init(dark: Palette.raised.dark, light: Palette.card.light))
    static let keyShadow = UIColor { UIColor(white: 0, alpha: $0.userInterfaceStyle == .light ? 0.22 : 0.42) }
    static let popup = UIColor(Palette.popup)
    /// Shift while it makes a capital: the opposite of the keys around it.
    static let shiftOn = UIColor(.init(dark: Palette.text.dark, light: Palette.card.light))
    static let onShift = UIColor(.init(dark: Palette.panel.dark, light: Palette.text.light))
    /// Buttons that are not the main one.
    static let control = UIColor(Palette.card)

    static let text = UIColor(Palette.text)
    static let secondaryText = UIColor(Palette.secondary)
    /// The light grey of the app would be too weak on the darker keyboard.
    static let mutedText = UIColor(.init(dark: Palette.muted.dark, light: Palette.secondary.light))

    static let accent = UIColor(Palette.accent)
    static let accentPressed = UIColor(Palette.accentPressed)
    static let accentSoft = UIColor(soft: Palette.accent)
    static let accentGlow = UIColor(Palette.accentGlow)
    /// Small text in the accent colour. Darker in the light set, so that it stays readable.
    static let accentText = UIColor(.init(dark: Palette.accent.dark, light: Palette.accentPressed.light))
    static let onAccent = UIColor(Palette.onAccent)

    static let success = UIColor(Palette.success)
    static let warning = UIColor(Palette.warning)
    static let destructive = UIColor(Palette.destructive)
}

/// The sizes that depend on how the phone is held.
struct KeyboardMetrics: Equatable {
    let height: CGFloat
    let topBar: CGFloat
    let rowGap: CGFloat
    /// Left and right of the keys, besides half a gap.
    let margin: CGFloat
    let cornerRadius: CGFloat
    let micButton: CGFloat
    let waveform: CGFloat

    static let upright = KeyboardMetrics(
        height: 264, topBar: 44, rowGap: 10, margin: 0, cornerRadius: 6, micButton: 36, waveform: 52)
    static let onItsSide = KeyboardMetrics(
        height: 206, topBar: 38, rowGap: 8, margin: 3, cornerRadius: 5, micButton: 32, waveform: 38)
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

    /// The same for labels, which follow a change by themselves.
    static func label(_ font: UIFont, max: CGFloat) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: font, maximumPointSize: max)
    }
}

extension UIButton {
    /// Fills the button with one colour, and with another while a finger is on it.
    func setFill(_ color: UIColor, pressed: UIColor) {
        configurationUpdateHandler = { button in
            button.configuration?.background.backgroundColor = button.isHighlighted ? pressed : color
        }
        setNeedsUpdateConfiguration()
    }

    /// The colour is smaller than what a finger can hit.
    func setCapsule(inset: CGFloat, stroke: UIColor? = nil) {
        configuration?.cornerStyle = .capsule
        configuration?.background.backgroundInsets = .init(top: inset, leading: 0, bottom: inset, trailing: 0)
        configuration?.background.strokeColor = stroke
        configuration?.background.strokeWidth = stroke == nil ? 0 : 1
    }

    func setTitle(_ title: String, size: CGFloat, max: CGFloat) {
        let font = UIFont.label(.systemFont(ofSize: size, weight: .medium), max: max)
        configuration?.attributedTitle = AttributedString(title, attributes: .init([.font: font]))
    }
}

extension UIImage {
    static func symbol(_ name: String, size: CGFloat, weight: SymbolWeight) -> UIImage? {
        UIImage(systemName: name, withConfiguration: SymbolConfiguration(pointSize: size, weight: weight))
    }
}
