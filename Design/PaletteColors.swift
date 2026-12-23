import UIKit

extension UIColor {
    /// Follows light and dark mode. For the app and the keyboard.
    convenience init(_ shade: Palette.Shade, opacity: Double = 1) {
        self.init { traits in
            let value = traits.userInterfaceStyle == .light ? shade.light : shade.dark
            let (red, green, blue) = Palette.Shade.components(of: value)
            return UIColor(red: red, green: green, blue: blue, alpha: opacity)
        }
    }
}
