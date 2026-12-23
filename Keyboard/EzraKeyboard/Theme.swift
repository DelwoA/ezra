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
