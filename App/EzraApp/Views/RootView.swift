import SwiftUI

struct RootView: View {
    enum Page: Hashable { case dictate, models, settings }

    let services: AppServices
    @State private var page = Page.dictate
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $page) {
            Tab("Dictate", systemImage: "mic", value: .dictate) {
                DictateView(services: services) { page = .models }
            }
            Tab("Models", systemImage: "square.stack.3d.up", value: .models) {
                ModelsView(library: services.library, settings: services.settings)
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(services: services)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // `inactive` is brief, for example while Control Center is open. Recording goes on.
            if phase == .active {
                services.readSavedDataIfNeeded()
                // The model first: a request from the keyboard needs to know whether there is one.
                services.library.open()
                services.dictation.setActive(true)
                services.publishStatus()
                services.keyboard.setActive(true)
            } else if phase == .background {
                services.keyboard.setActive(false)
                services.dictation.setActive(false)
            }
        }
        .onOpenURL { url in
            if services.keyboard.open(url) { page = .dictate }
        }
        .onChange(of: services.library.hasUsableModel) { services.publishStatus() }
        .onChange(of: services.settings.hapticsEnabled) { services.publishStatus() }
        .onChange(of: services.settings.sessionTimeout) { _, timeout in
            services.session.timeout = timeout.duration
        }
    }
}
