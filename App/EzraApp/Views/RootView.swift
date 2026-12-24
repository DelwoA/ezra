import EzraIPC
import SwiftUI

struct RootView: View {
    enum Page: Hashable { case setup, models, customize }

    let services: AppServices
    @State private var page = Page.setup
    @State private var showsGlossary = false
    @State private var handoffWindow = HandoffWindow()
    @Environment(\.scenePhase) private var scenePhase

    private var isHandingOff: Bool { services.keyboard.handoff != nil }

    var body: some View {
        TabView(selection: $page) {
            Tab("Setup", systemImage: "checkmark.shield", value: .setup) {
                SetupView(services: services) { page = .models }
            }
            Tab("Models", systemImage: "square.stack.3d.up", value: .models) {
                ModelsView(library: services.library, settings: services.settings)
            }
            Tab("Customize", systemImage: "slider.horizontal.3", value: .customize) {
                CustomizeView(services: services, showsGlossary: $showsGlossary)
            }
        }
        .accessibilityHidden(isHandingOff)
        .tint(EzraTheme.accent)
        .foregroundStyle(EzraTheme.text)
        .preferredColorScheme(services.settings.appearance.colorScheme)
        .onChange(of: isHandingOff, initial: true) { _, isHandingOff in
            guard isHandingOff else { return handoffWindow.close() }
            handoffWindow.open(services.settings.appearance) {
                HandoffOverlayView(services: services) {
                    services.keyboard.closeHandoff()
                    page = .models
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // `inactive` is brief, for example while Control Center is open. Recording goes on.
            if phase == .active {
                services.readSavedDataIfNeeded()
                // The model first: a request from the keyboard needs to know whether there is one.
                services.library.open()
                services.languageModelTester?.open()
                services.dictation.setActive(true)
                services.publishStatus()
                services.keyboard.setActive(true)
            } else if phase == .background {
                services.languageModelTester?.stop(.leftScreen)
                services.keyboard.setActive(false)
                services.dictation.setActive(false)
            }
        }
        .onOpenURL { url in
            if let page = HandoffLink.page(in: url, scheme: services.identity.urlScheme) {
                show(page)
            } else {
                services.keyboard.open(url)
            }
        }
        .onChange(of: services.languageModelTester?.obstacle) {
            services.languageModelTester?.makeWayForDictation()
        }
        .onChange(of: services.library.hasUsableModel) { services.publishStatus() }
        .onChange(of: services.settings.keyboardOptions) { services.publishStatus() }
        .onChange(of: services.settings.sessionTimeout) { _, timeout in
            services.session.timeout = timeout.duration
        }
    }

    /// A shortcut from the keyboard.
    private func show(_ linked: AppPage) {
        switch linked {
        case .setup: page = .setup
        case .models: page = .models
        case .customize, .glossary:
            showsGlossary = linked == .glossary
            page = .customize
        }
    }
}
