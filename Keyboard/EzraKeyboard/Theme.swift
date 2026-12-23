import UIKit

/// System colours, so that light, dark and high contrast work.
enum Theme {
    static let key = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.42, alpha: 1) : .white }
    static let functionKey = UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(white: 0.27, alpha: 1) : UIColor(white: 0.76, alpha: 1)
    }
    static let keyShadow = UIColor(white: 0, alpha: 0.28)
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
