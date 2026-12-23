import SwiftUI

@main
struct EzraApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            switch delegate.services {
            case .success(let services): RootView(services: services)
            case .failure(let error):
                // Only a broken build or a full disk gets here.
                ContentUnavailableView(
                    "The app cannot start", systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription))
            }
        }
    }
}
