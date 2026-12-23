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
                services.library.open()
                services.keyboard.refresh()
                services.dictation.setActive(true)
                services.publishStatus()
            } else if phase == .background {
                services.dictation.setActive(false)
            }
        }
        .onChange(of: services.library.readyModelID) { services.publishStatus() }
        .onChange(of: services.settings.hapticsEnabled) { services.publishStatus() }
    }
}
