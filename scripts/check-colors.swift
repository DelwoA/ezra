import UIKit

/// Built and run by check-colors.sh, which also writes `themeColors`: every colour in Theme.swift.
@main
enum CheckColors {
    static func main() async {
        // The ways to make a colour.
        for color in [
            UIColor(Palette.page), UIColor(soft: Palette.accent),
            UIColor(Palette.page, opacity: 0.5, inLight: 0.5),
        ] {
            let (dark, light) = await colors(of: color)
            precondition(dark != light, "a colour does not follow light and dark mode")
        }
        // Black does not follow, but it must not belong to the main thread either.
        for color in themeColors { _ = await colors(of: color) }
        print("Colours: ok (\(themeColors.count) in the keyboard's theme)")
    }

    /// Asks away from the main thread, as SwiftUI does.
    private static func colors(of color: UIColor) async -> (dark: UIColor, light: UIColor) {
        await Task.detached {
            (
                color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)),
                color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            )
        }.value
    }
}
