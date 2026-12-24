import UIKit

extension UIColor {
    /// Follows light and dark mode. For the app and the keyboard.
    convenience init(_ shade: Palette.Shade) {
        self.init(shade, opacity: 1, inLight: 1)
    }

    /// The colour behind text and symbols of the same colour.
    convenience init(soft shade: Palette.Shade) {
        self.init(shade, opacity: Palette.softOpacity, inLight: Palette.softOpacityInLight)
    }

    /// The only place that makes a colour which follows light and dark mode. scripts/check-colors.sh looks for others.
    convenience init(_ shade: Palette.Shade, opacity: Double, inLight lightOpacity: Double) {
        // SwiftUI asks for the colour on its own thread while it draws an animation. Without `@Sendable`, this
        // would belong to the main actor and end the app there.
        self.init { @Sendable traits in
            let isLight = traits.userInterfaceStyle == .light
            let (red, green, blue) = Palette.Shade.components(of: isLight ? shade.light : shade.dark)
            return UIColor(red: red, green: green, blue: blue, alpha: isLight ? lightOpacity : opacity)
        }
    }
}
