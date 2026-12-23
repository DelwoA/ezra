import EzraIPC
import SwiftUI
import UIKit

/// Shows the handoff in a window of its own. A cover would wait behind a sheet that is open, such as the glossary
/// editor, and closing that sheet would lose what the user typed there.
final class HandoffWindow {
    private var window: UIWindow?

    func open(_ appearance: KeyboardOptions.Appearance, @ViewBuilder content: () -> some View) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard window == nil, let scene = scenes.first else { return }
        // The keyboard has a window too, and it would stay in front.
        for window in scene.windows { window.endEditing(true) }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.overrideUserInterfaceStyle = UIUserInterfaceStyle(appearance.colorScheme)
        window.accessibilityViewIsModal = true
        window.rootViewController = UIHostingController(rootView: content())
        window.isHidden = false
        self.window = window
    }

    func close() {
        window?.isHidden = true
        window = nil
    }
}
