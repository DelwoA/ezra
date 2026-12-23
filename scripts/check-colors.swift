import UIKit

/// Built and run by check-colors.sh.
@main
enum CheckColors {
    static func main() async {
        // The two ways to make a colour.
        for color in [UIColor(Palette.page), UIColor(soft: Palette.accent)] {
            let (dark, light) = await Task.detached {
                (
                    color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)),
                    color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
                )
            }.value
            precondition(dark != light, "a colour does not follow light and dark mode")
        }
        print("Colours: ok")
    }
}
