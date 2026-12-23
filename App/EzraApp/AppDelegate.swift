import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Created here because iOS can launch the app in the background, without a window, to hand over
    /// finished downloads.
    let services = Result { try AppServices() }

    func applicationWillTerminate(_ application: UIApplication) {
        try? services.get().terminate()
    }

    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard let services = try? services.get() else { return completionHandler() }
        services.library.handleBackgroundEvents(completion: completionHandler)
    }
}
