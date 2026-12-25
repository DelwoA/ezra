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

    /// Flat keys. Letters, shift, delete and the others have one colour.
    static let flatKey = Fill(UIColor(Palette.flatKey))
    static let flatKeyPressed = Fill(UIColor(Palette.flatKeyPressed))
    static let flatFunctionKeyPressed = Fill(UIColor(Palette.flatFunctionKeyPressed))
    static let flatKeyDisabled = Fill(UIColor(Palette.flatKeyDisabled))
    static let flatKeyResting = Fill(UIColor(Palette.flatKeyResting))
    static let flatPopup = Fill(UIColor(Palette.flatPopup))
    static let flatText = UIColor(Palette.flatText)
    /// ABC and delete below the emoji: quieter than the symbols between them, as on Apple's keyboard.
    static let flatSign = UIColor(Palette.flatText, opacity: 0.83, inLight: 0.83)
    static let flatTextDisabled = UIColor(Palette.flatText, opacity: 0.09, inLight: 0.09)
    /// In light there is nothing on the keys then. As a colour like that of the key, it would leave its edges.
    static let flatTextResting = UIColor(Palette.flatTextResting, opacity: 1, inLight: 0)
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
    /// Behind the symbol of the emoji group on screen.
    static let groupMark = UIColor(Palette.ink, opacity: 0.13, inLight: 0.13)
    /// The cross at the end of a search field.
    static let fieldCross = UIColor(Palette.ink, opacity: 0.26, inLight: 0.36)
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

    /// Behind the small text at the bottom of a copied picture, which can have any colour.
    static let pictureShade = UIColor(Palette.shadow, opacity: 0.72, inLight: 0.72)
    static let onPicture = UIColor(Palette.edgeLight)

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

/// How something stands on a key.
struct KeyPrint: Equatable {
    let size: CGFloat
    /// With the largest text size.
    let max: CGFloat
    /// How far it is below the middle of the key. For letters, digits and signs that is the line they stand on.
    let drop: CGFloat
    /// Signs then have the height of capitals.
    var hasCapitalForms = false
}

/// What stands on the keys. The numbers are those of Apple's keyboard, as measured on an iPhone 12 Pro Max with iOS 27.3,
/// upright and on its side.
struct KeyPrints: Equatable {
    let smallLetter: KeyPrint
    /// Capitals, digits and most signs.
    let other: KeyPrint
    /// 123 and ABC beside the space bar.
    let layer: KeyPrint
    let dotCom: KeyPrint
    /// In the third row.
    let toSymbols: KeyPrint
    let backToNumbers: KeyPrint
    let symbol: KeyPrint
    let returnArrow: KeyPrint
    /// The other symbols of Return, such as the magnifier.
    let returnSymbol: KeyPrint
    let face: KeyPrint

    /// ABC and delete below the emoji, which are signs without a shape beside the symbols of the groups.
    static let abcBelowEmoji = KeyPrint(size: 15, max: 19, drop: 5.4)
    static let deleteBelowEmoji = KeyPrint(size: 20.6, max: 24, drop: 0)

    /// The pad with the digits, which is only there upright. Its letters are small and far apart.
    static let padDigit = KeyPrint(size: 22, max: 26, drop: 2.7)
    static let padLetters = KeyPrint(size: 9, max: 10.5, drop: 17.9)
    static let padLetterSpace: CGFloat = 2
    static let padSign = KeyPrint(size: 25, max: 30, drop: 5.4)
    static let padDelete = KeyPrint(size: 22.7, max: 27, drop: -0.2)

    static let upright = KeyPrints(
        smallLetter: .init(size: 25, max: 30, drop: 8.2), other: .init(size: 22, max: 27, drop: 8.2),
        layer: .init(size: 18, max: 22, drop: 5.5), dotCom: .init(size: 19, max: 23, drop: 3.2),
        toSymbols: .init(size: 13.4, max: 16, drop: 5.2, hasCapitalForms: true),
        backToNumbers: .init(size: 15, max: 18, drop: 5.9),
        symbol: .init(size: 19, max: 24, drop: 0.3), returnArrow: .init(size: 19, max: 24, drop: -1.25),
        returnSymbol: .init(size: 19, max: 24, drop: -2.1), face: .init(size: 19, max: 24, drop: -1))
    static let onItsSide = KeyPrints(
        smallLetter: .init(size: 22, max: 26, drop: 7), other: .init(size: 19, max: 23, drop: 7),
        layer: .init(size: 16, max: 20, drop: 5.3), dotCom: .init(size: 17, max: 21, drop: 3),
        toSymbols: .init(size: 13.4, max: 16, drop: 4.6, hasCapitalForms: true),
        backToNumbers: .init(size: 15, max: 18, drop: 5.6),
        symbol: .init(size: 18, max: 22, drop: -0.5), returnArrow: .init(size: 18, max: 22, drop: -1.4),
        returnSymbol: .init(size: 18, max: 22, drop: -2.1), face: .init(size: 18, max: 22, drop: -1))

    /// Signs that are larger or smaller than the digits, or stand higher or lower: size and drop beside digits of 22
    /// points.
    private static let signs: [Character: (size: CGFloat, drop: CGFloat)] = {
        let groups: [(String, CGFloat, CGFloat)] = [
            ("-+()[]{}<>", 22, 6.8), ("/\\|", 20, 6.1), (".,:", 25, 9.5), (";", 22, 8.5), ("@", 22, 7.6),
            ("#", 25, 9.2), ("%", 21, 7.7), ("^", 18, 6.2), ("*", 20, 6.2), ("=", 19, 5.7), ("_", 22, 9.6),
            ("~", 25, 7.9), ("•", 37, 11.3),
        ]
        return groups.reduce(into: [:]) { signs, group in
            for sign in group.0 { signs[sign] = (group.1, group.2) }
        }
    }()

    /// How a capital, a digit or a sign stands on its key.
    func other(_ title: String) -> KeyPrint {
        guard title.count == 1, let first = title.first, let sign = Self.signs[first] else { return other }
        let scale = other.size / Self.upright.other.size
        return KeyPrint(
            size: sign.size * scale, max: other.max * sign.size / Self.upright.other.size,
            drop: sign.drop * scale)
    }
}

/// The sizes that depend on the phone and on how it is held, and the surface of the keys, which the user chooses.
struct KeyboardMetrics: Equatable {
    let height: CGFloat
    let topBar: CGFloat
    let rowGap: CGFloat
    /// Left and right of the keys, besides half a gap.
    let margin: CGFloat
    /// How far the keys are above the middle of what a finger can hit.
    var lift: CGFloat = 0
    let cornerRadius: CGFloat
    /// One item in the bar of a held key. Narrower where the items would not all fit.
    let rowItem: CGSize
    /// The same for an ending such as ".com".
    var rowWord: CGSize { CGSize(width: 60, height: rowItem.height) }
    /// Between that bar and the left or right edge of the keyboard. With the phone on its side, iOS's grey goes on
    /// beyond the edge, and the shadow of the bar has to end before it.
    let rowMargin: CGFloat
    let waveform: CGFloat
    let prints: KeyPrints
    /// The keys in two halves, one for each thumb.
    var isSplit = false
    /// Graphite: keys that are lit from above, on a deeper grey. Otherwise they are flat.
    var hasDepth = false

    var isUpright: Bool { prints == .upright }

    /// - Parameter width: of the screen, with the phone upright.
    static func upright(width: CGFloat) -> KeyboardMetrics { width < 414 ? .uprightSmall : .upright }

    static let upright = KeyboardMetrics(
        height: 272, topBar: 48, rowGap: 11, margin: 3.7, lift: 1.5, cornerRadius: 8.5,
        rowItem: CGSize(width: 42, height: 48), rowMargin: 5, waveform: 72, prints: .upright)
    /// Apple's rows are 2 points lower on iPhones that are narrower than 414 points.
    private static let uprightSmall = KeyboardMetrics(
        height: 264, topBar: 48, rowGap: 11, margin: 3.7, lift: 1.5, cornerRadius: 8.5,
        rowItem: CGSize(width: 42, height: 48), rowMargin: 5, waveform: 72, prints: .upright)
    static let onItsSide = KeyboardMetrics(
        height: 206, topBar: 44, rowGap: 8, margin: 3, cornerRadius: 8,
        rowItem: CGSize(width: 42, height: 44), rowMargin: 20, waveform: 52, prints: .onItsSide)
    static let split = KeyboardMetrics(
        height: 206, topBar: 44, rowGap: 7, margin: 2, cornerRadius: 8,
        rowItem: CGSize(width: 42, height: 44), rowMargin: 20, waveform: 52, prints: .onItsSide, isSplit: true
    )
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

    /// Signs such as the plus are then in the middle of the capitals and not of the small letters.
    var withCapitalForms: UIFont {
        let feature: [UIFontDescriptor.FeatureKey: Int] = [
            .type: kCaseSensitiveLayoutType, .selector: kCaseSensitiveLayoutOnSelector,
        ]
        return UIFont(descriptor: fontDescriptor.addingAttributes([.featureSettings: [feature]]), size: 0)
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
        for effect in [topEdgeEffect, bottomEdgeEffect, leftEdgeEffect, rightEdgeEffect] {
            effect.isHidden = true
        }
    }
}

extension UIBezierPath {
    /// The laughing face on the emoji key. iOS has no symbol for it that an app may use.
    ///
    /// - Parameter isSolid: a disc with holes, and otherwise a ring. To be filled by the even-odd rule.
    static func face(center: CGPoint, diameter: CGFloat, isSolid: Bool) -> UIBezierPath {
        func oval(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> UIBezierPath {
            UIBezierPath(ovalIn: CGRect(x: x - width, y: y - height, width: 2 * width, height: 2 * height))
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        // In a circle with a radius of 1.
        let path = oval(0, 0, 1, 1)
        if !isSolid { path.append(oval(0, 0, 0.83, 0.83)) }
        for x in [-0.3, 0.3] { path.append(oval(x, -0.23, 0.12, 0.14)) }
        let mouth = UIBezierPath()
        mouth.move(to: point(-0.65, 0.07))
        mouth.addQuadCurve(to: point(0.65, 0.07), controlPoint: point(0, 0.24))
        mouth.addCurve(to: point(0, 0.69), controlPoint1: point(0.65, 0.42), controlPoint2: point(0.36, 0.69))
        mouth.addCurve(
            to: point(-0.65, 0.07), controlPoint1: point(-0.36, 0.69), controlPoint2: point(-0.65, 0.42))
        mouth.close()
        let teeth = UIBezierPath()
        teeth.move(to: point(-0.55, 0.19))
        teeth.addQuadCurve(to: point(0.55, 0.19), controlPoint: point(0, 0.32))
        teeth.addLine(to: point(0.46, 0.33))
        teeth.addQuadCurve(to: point(-0.46, 0.33), controlPoint: point(0, 0.44))
        teeth.close()
        for part in [mouth, teeth] { path.append(part) }
        path.apply(
            CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: diameter / 2, y: diameter / 2))
        path.usesEvenOddFillRule = true
        return path
    }
}

extension UIImage {
    static func symbol(_ name: String, size: CGFloat, weight: SymbolWeight) -> UIImage? {
        UIImage(systemName: name, withConfiguration: SymbolConfiguration(pointSize: size, weight: weight))
    }
}
