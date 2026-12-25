import EzraIPC
import EzraSetup
import SwiftUI

/// Whether everything works, a field to try it, and nothing else. If something is missing, one row fixes it.
struct HomeView: View {
    let services: AppServices
    let showMemory: () -> Void
    let showModels: () -> Void
    @State private var text = ""
    @State private var isStalled = false
    @FocusState private var isFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.openURL) private var openURL

    /// In landscape the title and the keyboard leave less than 100 points, enough for a small field alone.
    private var showsOnlyField: Bool { isFocused && verticalSizeClass == .compact }
    private var facts: SetupFacts { services.setup }
    private var name: String { services.identity.displayName }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                ScrollView { content }
                    // iOS scrolls to a field only for the keyboard that appears first. Here the user switches to
                    // another one, and a keyboard also grows after it appears, once it has loaded.
                    .onScrollGeometryChange(for: CGFloat.self, of: \.contentInsets.bottom) { _, _ in
                        guard isFocused else { return }
                        withAnimation { scroller.scrollTo("field", anchor: .bottom) }
                    }
            }
            // The keyboard covers the tab bar, and needs the room.
            .endsAboveTabBar(!isFocused)
            .background(EzraTheme.page)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(name)
        }
        .watchDownload(services.modelStage, isStalled: $isStalled)
        .opensKeyboard($isFocused, for: services.onboarding)
        .onChange(of: facts.gap == nil) { _, isReady in
            guard isReady else { return }
            AccessibilityNotification.Announcement(String(localized: "Ready to dictate")).post()
        }
    }

    private var content: some View {
        // The field keeps its place in this stack, or it would lose the keyboard when the phone turns.
        VStack(alignment: .leading, spacing: 0) {
            if !showsOnlyField {
                state.padding(.top, 12).padding(.bottom, 22)
                fix.padding(.bottom, 16)
                SavedSoundCard(services: services).padding(.bottom, 16)
                SavedSoundNotice(services: services).padding(.bottom, 16)
                MemoryNotice(services: services, showMemory: showMemory).padding(.bottom, 16)
            }
            field.id("field")
            if !showsOnlyField {
                ticks.padding(.top, 20).padding(.horizontal, 4)
                if facts.gap == nil, !EzraFeatureFlags.dictatesInKeyboard {
                    Text("In another app, the first tap may open \(name). Swipe back and speak.")
                        .font(.subheadline)
                        .foregroundStyle(EzraTheme.muted)
                        .padding(.top, 22)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, showsOnlyField ? 6 : 16)
        .animation(.easeOut(duration: 0.3), value: facts.gap)
    }

    // MARK: The state

    private var state: some View {
        HStack(spacing: 14) {
            Tick(isOn: facts.gap == nil)
            stateText.font(.system(.body)).fontWeight(.medium)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home-state")
    }

    private var stateText: Text {
        guard facts.gap != nil else {
            return Text("Ready. \(quiet("Tap the orange mic on your keyboard."))")
        }
        guard facts.gap == .waitingForModel else {
            return missing == 1
                ? Text("Not ready to dictate. \(quiet("One thing is missing."))")
                : Text("Not ready to dictate. \(quiet("A few things are missing."))")
        }
        return switch services.modelStage {
        case .downloading(let fraction) where isStalled:
            Text(
                "Waiting for the internet, \(percent(fraction)). \(quiet("The download goes on by itself."))")
        case .downloading(let fraction):
            Text("Getting ready, \(percent(fraction)). \(quiet("You can leave the app."))")
        case .preparing(isAfterUpdate: true):
            Text(
                "Getting ready again after an update. \(quiet("Keep \(name) open for a minute or two."))")
        case .preparing, .missing, .ready:
            Text("Getting ready, almost done. \(quiet("Keep \(name) open."))")
        }
    }

    private func quiet(_ text: LocalizedStringKey) -> Text {
        Text(text).fontWeight(.regular).foregroundStyle(EzraTheme.secondary)
    }
    private func percent(_ fraction: Double) -> Text {
        Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
    }

    // MARK: What is missing

    @ViewBuilder private var fix: some View {
        switch facts.gap {
        case .microphone where facts.microphone == .notAsked:
            row("Microphone is off") {
                Button("Continue") { Task { await services.requestMicrophone() } }
            }
        case .microphone: row("Microphone is off", goal: .microphone)
        case .keyboard: row("Keyboard is off", goal: .keyboard)
        case .fullAccess: row("Full Access is off", goal: .fullAccess)
        case .model:
            if case .missing(.stopped) = services.modelStage {
                row("The download stopped") { Button("Resume") { services.getModel() } }
            } else {
                row("No speech model") { Button("Choose model", action: showModels) }
            }
        case .unopenedKeyboard: row("Open the keyboard once") { Button("Open") { isFocused = true } }
        case .waitingForModel, nil: EmptyView()
        }
    }

    private func row(_ problem: LocalizedStringKey, goal: SettingsGuide.Goal) -> some View {
        row(problem, detail: services.guide(to: goal).inShort) {
            Button("Open Settings") { services.openSettings(for: goal, with: openURL) }
        }
    }

    private func row(
        _ problem: LocalizedStringKey, detail: String? = nil, @ViewBuilder button: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            AdaptiveRow {
                HStack(spacing: 12) {
                    Circle().fill(Tone.warning.color).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text(problem).font(.callout)
                }
                Spacer(minLength: 8)
                button().buttonStyle(RowButtonStyle()).accessibilityIdentifier("home-fix")
            }
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(EzraTheme.muted).padding(.bottom, 8)
            }
        }
        .padding(.leading, 16)
        .padding([.trailing, .vertical], 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(EzraTheme.card, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }

    private struct RowButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.callout.weight(.semibold))
                .foregroundStyle(configuration.isPressed ? EzraTheme.accentPressed : EzraTheme.accent)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
    }

    // MARK: Trying it

    private var field: some View {
        TestField(
            services: services, prompt: Text("Try it here"), isSmall: showsOnlyField, minHeight: 120,
            text: $text,
            isFocused: $isFocused
        )
        .overlay(alignment: .bottomTrailing) {
            if !text.isEmpty, !showsOnlyField {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(EzraTheme.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .accessibilityIdentifier("sample-clear")
            }
        }
    }

    // MARK: The four ticks

    private var steps: [(id: String, name: LocalizedStringKey, isOn: Bool)] {
        [
            ("model", "Model", facts.model == .ready),
            ("microphone", "Mic", facts.microphone == .allowed),
            ("keyboard", "Keyboard", facts.keyboard.isAdded),
            ("full-access", "Full Access", facts.keyboard.fullAccess == .on),
        ]
    }
    private var missing: Int { steps.count { !$0.isOn } }

    private var ticks: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(steps, id: \.id) { step in
                    tick(step)
                    if step.id != steps.last?.id { Spacer(minLength: 8) }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(steps, id: \.id) { tick($0) }
            }
        }
    }

    private func tick(_ step: (id: String, name: LocalizedStringKey, isOn: Bool)) -> some View {
        HStack(spacing: 6) {
            Tick(isOn: step.isOn, size: 18)
            Text(step.name).font(.footnote).foregroundStyle(EzraTheme.muted).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(step.isOn ? "Done" : "Missing")
        .accessibilityIdentifier("tick-\(step.id)")
    }
}
