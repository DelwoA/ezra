import UIKit

/// The keyboard's colours and sizes. The values are in `Palette`.
enum Theme {
    /// A surface that is lit from above.
    struct Fill {
        let top: UIColor
        let bottom: UIColor

        init(top: Palette.Shade, bottom: Palette.Shade) {
            self.top = UIColor(top)
            self.bottom = UIColor(bottom)
        }

        init(_ color: UIColor) { (top, bottom) = (color, color) }

        /// Layers and drawing need colours that no longer change.
        func colors(for traits: UITraitCollection) -> [CGColor] {
            [top, bottom].map { $0.resolvedColor(with: traits).cgColor }
        }
    }

    /// What iOS draws around the keyboard.
    static let strip = UIColor(Palette.strip)
    /// The depth of the keyboard itself.
    static let graphite = UIColor(Palette.graphite)

    /// White keys on a light keyboard, as people know them.
    static let key = Fill(top: Palette.keyTop, bottom: Palette.keyBottom)
    static let keyPressed = UIColor(Palette.keyPressed)
    static let functionKey = Fill(top: Palette.functionKeyTop, bottom: Palette.functionKeyBottom)
    static let functionKeyPressed = UIColor(Palette.functionKeyPressed)
    static let popup = Fill(top: Palette.popupTop, bottom: Palette.popupBottom)
    /// The bar of a held key.
    static let menu = UIColor(Palette.popup)
    /// Shift while it makes a capital: the opposite of the keys around it.
    static let shiftOn = UIColor(.init(dark: Palette.text.dark, light: Palette.card.light))
    static let onShift = UIColor(.init(dark: Palette.panel.dark, light: Palette.text.light))

    /// The light on the top edge of a key. On white keys there is none to see.
    static let keyEdge = UIColor(Palette.edgeLight, opacity: 0.2, inLight: 0)
    static let functionKeyEdge = UIColor(Palette.edgeLight, opacity: 0.1, inLight: 0)
    static let accentEdge = UIColor(Palette.edgeLight, opacity: 0.38, inLight: 0.38)
    /// The hard line under a key, and the soft shadow around it.
    static let keyLine = UIColor(Palette.shadow, opacity: 0.6, inLight: 0.28)
    static let keyShadow = UIColor(Palette.shadow, opacity: 0.28, inLight: 0.1)
    static let popupShadow = UIColor(Palette.shadow, opacity: 0.32, inLight: 0.32)
    static let menuEdge = UIColor(Palette.edgeLight, opacity: 0.16, inLight: 0)
    static let menuShadow = UIColor(Palette.shadow, opacity: 0.36, inLight: 0.36)
    /// Fades away over a key that was let go.
    static let keyReleased = UIColor(Palette.ink, opacity: 0.12, inLight: 0.08)

    /// Buttons that are not the main one. The grey of the keyboard shows through.
    static let tool = UIColor(Palette.ink, opacity: 0.07, inLight: 0.07)
    static let toolPressed = UIColor(Palette.ink, opacity: 0.16, inLight: 0.16)
    static let toolEdge = UIColor(Palette.ink, opacity: 0.12, inLight: 0.12)
    /// The same on the sheet of a stopped dictation, where they are all there is to see. In light, they are nearly white.
    static let sheetTool = UIColor(Palette.edgeLight, opacity: 0.1, inLight: 0.6)
    static let sheetToolPressed = UIColor(Palette.ink, opacity: 0.2, inLight: 0.16)
    static let sheetEdge = UIColor(Palette.ink, opacity: 0.2, inLight: 0.2)
    /// The bright button is as bright as Shift while it is on.
    static let brightPressed = UIColor(.init(dark: Palette.keyPressed.light, light: Palette.keyPressed.light))
    static let brightShadow = UIColor(Palette.shadow, opacity: 0, inLight: 0.2)
    static let mainShadow = UIColor(
        .init(dark: Palette.accentGlow.dark, light: Palette.shadow.light), opacity: 0.4, inLight: 0.16)
    /// A bar whose sound is not a text yet.
    static let barEmpty = UIColor(Palette.ink, opacity: 0.22, inLight: 0.22)
    /// Between two words above the keys.
    static let wordLine = UIColor(Palette.ink, opacity: 0.14, inLight: 0.14)
    /// Under a word that corrects what was typed.
    static let correctionLine = UIColor(Palette.accent, opacity: 0.75, inLight: 0.75)
    /// Behind coloured text, which would be too weak on iOS's light grey.
    static let chip = UIColor(.init(dark: Palette.functionKeyTop.dark, light: Palette.card.light))

    static let text = UIColor(Palette.text)
    static let secondaryText = UIColor(Palette.secondary)
    /// The light grey of the app would be too weak on the darker keyboard.
    static let mutedText = UIColor(.init(dark: Palette.muted.dark, light: Palette.secondary.light))
    static let liveWordsSoft = UIColor(Palette.liveSoft)

    static let accent = UIColor(Palette.accent)
    static let accentPressed = UIColor(Palette.accentPressed)
    /// The microphone and the check mark.
    static let accentLit = Fill(top: Palette.accentHighlight, bottom: Palette.accent)
    static let accentSoft = UIColor(
        .init(dark: Palette.accent.dark, light: Palette.card.light), opacity: 0.17, inLight: 1)
    static let accentRing = UIColor(Palette.accent, opacity: 0.2, inLight: 0.2)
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
    /// The letter above a pressed key. Above the first row it still has to fit in the keyboard.
    let popupHeight: CGFloat
    /// One item in the bar of a held key. Narrower where the items would not all fit.
    let rowItem: CGSize
    /// Between that bar and the left or right edge of the keyboard. With the phone on its side, iOS's grey goes on
    /// beyond the edge, and the shadow of the bar has to end before it.
    let rowMargin: CGFloat
    let waveform: CGFloat
    /// The keys in two halves, one for each thumb.
    var isSplit = false

    static let upright = KeyboardMetrics(
        height: 264, topBar: 48, rowGap: 12, margin: 0, cornerRadius: 6, popupHeight: 52,
        rowItem: CGSize(width: 42, height: 48), rowMargin: 5, waveform: 72)
    static let onItsSide = KeyboardMetrics(
        height: 206, topBar: 44, rowGap: 8, margin: 3, cornerRadius: 5, popupHeight: 46,
        rowItem: CGSize(width: 42, height: 44), rowMargin: 20, waveform: 52)
    static let split = KeyboardMetrics(
        height: 206, topBar: 44, rowGap: 7, margin: 2, cornerRadius: 6, popupHeight: 46,
        rowItem: CGSize(width: 42, height: 44), rowMargin: 20, waveform: 52, isSplit: true)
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

extension UIBezierPath {
    /// The strip of light along the top edge of a rounded shape. As a path of its own, it needs no clipping.
    static func topEdge(of rect: CGRect, cornerRadius radius: CGFloat, thickness: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        let left = CGPoint(x: rect.minX + radius, y: rect.minY + radius)
        let right = CGPoint(x: rect.maxX - radius, y: rect.minY + radius)
        path.addArc(withCenter: left, radius: radius, startAngle: .pi, endAngle: 1.5 * .pi, clockwise: true)
        path.addArc(withCenter: right, radius: radius, startAngle: 1.5 * .pi, endAngle: 0, clockwise: true)
        // The same curve on the way back, a little lower.
        path.addArc(
            withCenter: CGPoint(x: right.x, y: right.y + thickness), radius: radius, startAngle: 0,
            endAngle: 1.5 * .pi, clockwise: false)
        path.addArc(
            withCenter: CGPoint(x: left.x, y: left.y + thickness), radius: radius, startAngle: 1.5 * .pi,
            endAngle: .pi, clockwise: false)
        path.close()
        return path
    }
}

extension UIButton {
    /// Gives the button one colour, and another while a finger is on it. It also gets a little smaller then.
    func setFill(_ color: UIColor, pressed: UIColor) {
        configurationUpdateHandler = { button in
            let isPressed = button.isHighlighted
            button.configuration?.background.backgroundColor = isPressed ? pressed : color
            Motion.press(button, isDown: isPressed)
        }
        setNeedsUpdateConfiguration()
    }

    /// The colour is smaller than what a finger can hit.
    func setShape(cornerRadius: CGFloat, inset: CGFloat, sideInset: CGFloat = 0) {
        configuration?.cornerStyle = .fixed
        configuration?.background.cornerRadius = cornerRadius
        configuration?.background.backgroundInsets = .init(
            top: inset, leading: sideInset, bottom: inset, trailing: sideInset)
    }

    func setTitle(_ title: String, size: CGFloat, max: CGFloat, weight: UIFont.Weight = .medium) {
        let font = UIFont.label(.systemFont(ofSize: size, weight: weight), max: max)
        configuration?.attributedTitle = AttributedString(title, attributes: .init([.font: font]))
    }
}

extension UIScrollView {
    /// iOS blurs what is near an edge, for the bars of an app. In a keyboard that is a whole row.
    func hideEdgeEffects() {
        guard #available(iOS 26, *) else { return }
        topEdgeEffect.isHidden = true
        bottomEdgeEffect.isHidden = true
    }
}

extension UIImage {
    static func symbol(_ name: String, size: CGFloat, weight: SymbolWeight) -> UIImage? {
        UIImage(systemName: name, withConfiguration: SymbolConfiguration(pointSize: size, weight: weight))
    }
}
