import EzraIPC
import SwiftUI

struct RootView: View {
    enum Page: Hashable { case home, models, memory, customize }

    let services: AppServices
    @State private var page = Page.home
    /// The page that Customize has opened from its list.
    @State private var customizePage: CustomizeView.Page?
    @State private var handoffWindow = HandoffWindow()
    @Environment(\.scenePhase) private var scenePhase

    private var isHandingOff: Bool { services.keyboard.handoff != nil }

    var body: some View {
        ZStack {
            if let flow = services.onboarding.flow {
                if flow.page != nil {
                    OnboardingView(services: services)
                } else {
                    tabs.transition(.opacity)
                }
            } else {
                // For the moment until the app knows whether this is the first launch.
                EzraTheme.page.ignoresSafeArea()
            }
        }
        .animation(.easeOut(duration: 0.3), value: services.onboarding.flow?.page == nil)
        .accessibilityHidden(isHandingOff)
        .tint(EzraTheme.accent)
        .foregroundStyle(EzraTheme.text)
        .preferredColorScheme(services.settings.appearance.colorScheme)
        .onChange(of: isHandingOff, initial: true) { _, isHandingOff in
            guard isHandingOff else { return handoffWindow.close() }
            handoffWindow.open(services.settings.appearance) {
                HandoffOverlayView(services: services) {
                    services.keyboard.closeHandoff()
                    show(.models)
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // `inactive` is brief, for example while Control Center is open. Recording goes on.
            if phase == .active {
                services.readSavedDataIfNeeded()
                // The model first: a request from the keyboard needs to know whether there is one.
                services.library.open()
                services.dictation.setActive(true)
                services.publishStatusAndErase()
                services.keyboard.setActive(true)
                services.followSetup()
            } else if phase == .background {
                services.keyboard.setActive(false)
                services.dictation.setActive(false)
                services.library.leave()
            }
        }
        .onOpenURL { url in
            if let page = HandoffLink.page(in: url, scheme: services.identity.urlScheme) {
                show(page)
            } else {
                services.keyboard.open(url)
            }
        }
        .onChange(of: services.onboarding.flow?.page == nil) { _, isThrough in
            // Started from Customize, it still ends on the home page, which has the button for what is missing.
            if !isThrough { page = .home }
        }
        .onChange(of: services.library.hasUsableModel) { services.keyboard.recoverSavedSound() }
        .onChange(of: services.library.engineState) { services.publishStatus() }
        .onChange(of: services.settings.keyboardOptions) { services.publishStatus() }
        .onChange(of: [services.settings.removesFillers, services.settings.showsLiveWords]) {
            services.publishStatus()
        }
        .onChange(of: services.settings.sessionTimeout) { _, timeout in
            services.session.timeout = timeout.duration
        }
    }

    private var tabs: some View {
        TabView(selection: $page) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(services: services, showMemory: { page = .memory }) { page = .models }
                    .tint(EzraTheme.accent)
            }
            Tab("Models", systemImage: "square.stack.3d.up", value: .models) {
                ModelsView(library: services.library, settings: services.settings).tint(EzraTheme.accent)
            }
            Tab("Memory", systemImage: "bookmark", value: .memory) {
                MemoryView(services: services).tint(EzraTheme.accent)
            }
            Tab("Customize", systemImage: "slider.horizontal.3", value: .customize) {
                CustomizeView(services: services, openPage: $customizePage) { page = .models }
                    .tint(EzraTheme.accent)
            }
        }
        // Of the tab bar. The pages have their own.
        .tint(EzraTheme.text)
    }

    /// A shortcut from the keyboard, or the way out of the handoff. During the introduction there are no tabs, but it
    /// has a page for the model. It ends on the home page, so the tab stays as it is. Whoever only looks at the
    /// introduction again gets the page they asked for.
    private func show(_ linked: AppPage) {
        services.onboarding.endSecondLook()
        guard services.onboarding.flow?.page == nil else {
            if linked == .models { services.onboarding.open(.model) }
            return
        }
        switch linked {
        case .setup: page = .home
        case .models: page = .models
        case .customize: showCustomize(nil)
        case .glossary: showCustomize(.glossary)
        case .clipboard: showCustomize(.clipboard)
        }
    }

    private func showCustomize(_ opened: CustomizeView.Page?) {
        customizePage = opened
        page = .customize
    }
}
