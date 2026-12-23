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
                ContentUnavailableView {
                    Label {
                        Text("The app cannot start")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(EzraTheme.destructive)
                    }
                } description: {
                    Text(error.localizedDescription)
                }
                .background(EzraTheme.page)
                .preferredColorScheme(.dark)
            }
        }
    }
}
