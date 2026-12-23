import SwiftUI

struct RootView: View {
    enum Page: Hashable { case keyboard, models, settings }

    let services: AppServices
    @State private var page = Page.keyboard
    @Environment(\.scenePhase) private var scenePhase

    private var isHandingOff: Bool { services.keyboard.handoff != nil }

    var body: some View {
        TabView(selection: $page) {
            Tab("Keyboard", systemImage: "keyboard", value: .keyboard) {
                KeyboardView(services: services) { page = .models }
            }
            Tab("Models", systemImage: "square.stack.3d.up", value: .models) {
                ModelsView(library: services.library, settings: services.settings)
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(services: services)
            }
        }
        .accessibilityHidden(isHandingOff)
        .overlay {
            // Not a sheet, because the user should see at once that they can go back.
            if isHandingOff {
                HandoffView(services: services) {
                    services.keyboard.closeHandoff()
                    page = .models
                }
            }
        }
        .tint(EzraTheme.accent)
        .foregroundStyle(EzraTheme.text)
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
        .onOpenURL { services.keyboard.open($0) }
        .onChange(of: services.library.hasUsableModel) { services.publishStatus() }
        .onChange(of: services.settings.hapticsEnabled) { services.publishStatus() }
        .onChange(of: services.settings.defaultMode) { services.publishStatus() }
        .onChange(of: services.settings.sessionTimeout) { _, timeout in
            services.session.timeout = timeout.duration
        }
    }
}
