import EzraIPC
import UIKit

/// Opens the app. This is the only place in the keyboard that may open anything, and it takes nothing but a
/// `HandoffLink`, which cannot be made while the handoff is switched off.
enum HostLauncher {
    /// Returns false if iOS refused.
    ///
    /// Apple documents `extensionContext.open` for other kinds of extension and does not say whether it works
    /// for keyboards, so the public `UIApplication.open` in the responder chain comes second.
    static func open(_ link: HandoffLink, from controller: UIInputViewController) async -> Bool {
        if let context = controller.extensionContext, await context.open(link.url) { return true }
        var responder: UIResponder? = controller
        while let current = responder {
            if let application = current as? UIApplication {
                return await application.open(link.url)
            }
            responder = current.next
        }
        return false
    }
}
