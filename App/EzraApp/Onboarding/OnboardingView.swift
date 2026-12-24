import EzraSetup
import SwiftUI

/// The first launch, page by page. `SetupFlow` decides which page comes next, and `PageWriter` what it says.
struct OnboardingView: View {
    let services: AppServices
    @State private var isStalled = false
    /// The flow is already without a page while the last one fades out.
    @State private var lastPage = SetupPage.done
    @FocusState private var isTrying: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var hasSwitchControl
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.openURL) private var openURL

    private var onboarding: Onboarding { services.onboarding }
    private var writer: PageWriter {
        PageWriter(services: services, isStalled: isStalled, openURL: openURL)
    }

    /// The page that waits a moment and then goes on by itself.
    private struct Pause: Equatable {
        let page: SetupPage
        let duration: Duration
    }

    private var pause: Pause? {
        // Whoever listens or scans needs their own time.
        guard !hasVoiceOver, !hasSwitchControl, let flow = onboarding.flow, let page = flow.page,
            let duration = flow.pause(services.setup, hasDictated: onboarding.hasDictated)
        else { return nil }
        return Pause(page: page, duration: duration)
    }

    var body: some View {
        let page = onboarding.flow?.page ?? lastPage
        VStack(spacing: 0) {
            // In landscape the keyboard leaves room for the test field alone.
            if !(isTrying && verticalSizeClass == .compact) {
                OnboardingBar(services: services, page: page, isStalled: isStalled)
            }
            ZStack {
                Group {
                    if page == .tryIt {
                        TryPage(services: services, writer: writer, isFocused: $isTrying)
                    } else {
                        StandardPage(
                            content: writer.content(of: page, stage: .tapField),
                            appName: services.identity.displayName)
                    }
                }
                .id(page)
                .transition(transition)
            }
        }
        .background(EzraTheme.page)
        .animation(
            reducesMotion ? .easeOut(duration: 0.2) : .timingCurve(0.22, 0.9, 0.3, 1, duration: 0.34),
            value: page
        )
        .watchDownload(services.modelStage, isStalled: $isStalled)
        .onChange(of: onboarding.flow?.page, initial: true) { _, page in
            if let page { lastPage = page }
        }
        .task(id: pause) {
            guard let pause else { return }
            try? await Task.sleep(for: pause.duration)
            guard !Task.isCancelled else { return }
            onboarding.goOn(services.setup)
        }
    }

    private var transition: AnyTransition {
        guard !reducesMotion else { return .opacity }
        let isGoingBack = onboarding.flow?.isGoingBack == true
        return .asymmetric(
            insertion: .offset(x: isGoingBack ? -72 : 72).combined(with: .opacity), removal: .opacity)
    }
}

extension View {
    /// Finds out whether a download still moves. Without a connection iOS waits, and reports no error.
    func watchDownload(_ stage: ModelStage, isStalled: Binding<Bool>) -> some View {
        task(id: stage) {
            isStalled.wrappedValue = false
            guard case .downloading = stage else { return }
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            isStalled.wrappedValue = true
        }
    }
}

// MARK: The bar on top

/// Back, how far the user has come, and the download that runs meanwhile.
private struct OnboardingBar: View {
    let services: AppServices
    let page: SetupPage
    let isStalled: Bool

    private var step: Int? { SetupPage.steps.firstIndex(of: page) }

    var body: some View {
        ZStack {
            if let step { dots(step) }
            HStack {
                if step != nil {
                    Button {
                        services.onboarding.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(EzraTheme.muted)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("page-back")
                }
                Spacer()
                ModelPill(
                    stage: services.modelStage, isStalled: isStalled,
                    open: page == .model ? nil : { services.onboarding.open(.model) }
                )
                .padding(.trailing, 6)
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 16)
    }

    private func dots(_ step: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(SetupPage.steps.indices, id: \.self) { index in
                Capsule()
                    .fill(index == step ? EzraTheme.text : index < step ? EzraTheme.muted : EzraTheme.track)
                    .frame(width: index == step ? 24 : 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step + 1) of \(SetupPage.steps.count)")
        .accessibilityIdentifier("page-step")
    }
}

/// The speech model at a glance. If it stopped, a tap leads to the page that can help.
private struct ModelPill: View {
    let stage: ModelStage
    let isStalled: Bool
    /// Nil on the page that it leads to.
    let open: (() -> Void)?

    var body: some View {
        switch stage {
        case .missing(nil): EmptyView()
        // Known before anything was started, so nothing has stopped.
        case .missing(.needsSpace): pill("No space", leadsOn: true) { warning }
        case .missing: pill("Stopped", leadsOn: true) { warning }
        case .downloading(let fraction):
            let percent = Text(fraction, format: .percent.precision(.fractionLength(0)))
            pill(isStalled ? Text("Waiting") : percent, leadsOn: isStalled) { ring(fraction) }
        case .preparing: pill("Preparing") { ProgressView().controlSize(.mini) }
        case .ready: pill("Model") { Tick(isOn: true, size: 18) }
        }
    }

    private var warning: some View {
        Image(systemName: "exclamationmark.circle").foregroundStyle(Tone.warning.color)
    }

    private func pill(
        _ text: LocalizedStringKey, leadsOn: Bool = false, @ViewBuilder symbol: () -> some View
    ) -> some View { pill(Text(text), leadsOn: leadsOn, symbol: symbol) }

    private func pill(_ text: Text, leadsOn: Bool, @ViewBuilder symbol: () -> some View) -> some View {
        let pill = HStack(spacing: 7) {
            symbol().frame(width: 18, height: 18)
            text.monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(EzraTheme.secondary)
        .padding(.leading, 8)
        .padding(.trailing, 11)
        .frame(minHeight: 30)
        .background(EzraTheme.card, in: .capsule)
        .frame(minHeight: 44)
        .contentShape(.rect)
        return Group {
            if leadsOn, let open {
                Button(action: open) { pill }.buttonStyle(.plain)
            } else {
                pill.accessibilityElement(children: .ignore)
            }
        }
        // It shares one line with the dots.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("Speech model")
        .accessibilityValue(text)
        .accessibilityIdentifier("model-pill")
    }

    private func ring(_ fraction: Double) -> some View {
        ZStack {
            Circle().stroke(EzraTheme.track, lineWidth: 3)
            Circle()
                .trim(to: fraction)
                .stroke(EzraTheme.secondary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.3), value: fraction)
        }
        .padding(2)
    }
}

// MARK: Pages

/// A picture, words below it, and the buttons at the bottom.
private struct StandardPage: View {
    let content: PageContent
    let appName: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// No room for decoration. The buttons then follow the words instead of covering them.
    private var isCramped: Bool { typeSize.isAccessibilitySize || verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: isCramped ? 24 : 0) {
                        if let art = content.art, !isCramped || art.isUseful {
                            PageArt(art: art, appName: appName)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        PageWords(content: content).frame(minHeight: isCramped ? 0 : 94, alignment: .top)
                        if isCramped { PageButtons(content: content) }
                    }
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 28)
                    .padding(.vertical, isCramped ? 16 : 0)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if !isCramped {
                PageButtons(content: content)
                    .frame(minHeight: 118, alignment: .top)
                    .padding(.top, 26)
                    .padding(.horizontal, 28)
            }
        }
    }
}

extension PageContent.Art {
    /// It says something that the words do not.
    fileprivate var isUseful: Bool {
        switch self {
        case .taps, .keyboardState: true
        case .voice, .microphone, .download, .keyboard, .tick, .allSet: false
        }
    }
}

private struct PageArt: View {
    let art: PageContent.Art
    let appName: String

    var body: some View {
        switch art {
        case .voice: Disc(isAlive: true) { VoiceBars() }.accessibilityHidden(true)
        case .microphone: disc("mic", isAlive: true)
        case .download: disc("arrow.down.to.line")
        case .keyboard: disc("keyboard")
        case .tick: Tick(isOn: true, size: 128)
        case .allSet: AllSetTick().accessibilityHidden(true)
        case .taps(let guide): SettingsTaps(guide: guide, appName: appName)
        case .keyboardState(let evidence): KeyboardStateCard(evidence: evidence, appName: appName)
        }
    }

    private func disc(_ symbol: String, isAlive: Bool = false) -> some View {
        Disc(isAlive: isAlive) {
            Image(systemName: symbol).font(.system(size: 52, weight: .light)).foregroundStyle(EzraTheme.text)
        }
        .accessibilityHidden(true)
    }
}

/// What the app knows after the trip to Settings.
private struct KeyboardStateCard: View {
    let evidence: KeyboardEvidence
    let appName: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            row(Text("\(appName) keyboard"), Text("Added"), isOn: true)
            Divider().overlay(EzraTheme.hairline)
            row(Text("Allow Full Access"), fullAccess, isOn: evidence.fullAccess == .on)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
        .background(EzraTheme.card, in: .rect(cornerRadius: 20))
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 306)
    }

    private var fullAccess: Text {
        switch evidence.fullAccess {
        case .on: Text("On")
        case .off: Text("Off")
        case .unconfirmed: Text("Not confirmed yet")
        }
    }

    private func row(_ name: Text, _ state: Text, isOn: Bool) -> some View {
        HStack(spacing: 14) {
            Tick(isOn: isOn)
            VStack(alignment: .leading, spacing: 0) {
                name.font(.body.weight(.medium))
                state.font(.subheadline).foregroundStyle(EzraTheme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 66)
        .accessibilityElement(children: .combine)
    }
}

/// The title and what belongs to it. VoiceOver starts here on each page, and says what changes later.
struct PageWords: View {
    let content: PageContent
    @ScaledMetric(relativeTo: .title) private var titleSize = 30
    @AccessibilityFocusState private var isTitleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var title: String { String(localized: content.title) }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 12) {
                Text(title)
                    .font(.system(size: titleSize, weight: .bold))
                    .tracking(-0.6)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)
                    .accessibilityIdentifier("page-title")
                Text(content.body)
                    .foregroundStyle(EzraTheme.secondary)
                    .accessibilityIdentifier("page-body")
                if let more = content.more {
                    Text(more).font(.subheadline).foregroundStyle(EzraTheme.muted)
                }
                if let hint = content.hint {
                    Text(hint).font(.footnote).foregroundStyle(EzraTheme.muted)
                }
                if let warning = content.warning {
                    Text(warning).font(.subheadline).foregroundStyle(Tone.warning.color)
                }
            }
            .multilineTextAlignment(.center)
            // Lets long words wrap instead of ending in dots.
            .fixedSize(horizontal: false, vertical: true)
            .id(title)
            .transition(
                reducesMotion
                    ? .opacity
                    : .asymmetric(
                        insertion: .offset(y: 8).combined(with: .opacity), removal: .identity))
        }
        .frame(maxWidth: 326)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.3), value: title)
        .task {
            // VoiceOver ignores a move while the page is still coming in.
            try? await Task.sleep(for: .seconds(0.5))
            isTitleFocused = true
        }
        .onChange(of: title) {
            AccessibilityNotification.Announcement("\(title). \(String(localized: content.body))").post()
        }
    }
}

struct PageButtons: View {
    let content: PageContent

    var body: some View {
        VStack(spacing: 8) {
            if let main = content.main {
                Button {
                    main.run()
                } label: {
                    Text(main.title)
                }
                .buttonStyle(.wideAccent)
                .disabled(!main.isEnabled)
                .accessibilityIdentifier("page-main")
            }
            if let side = content.side {
                Button {
                    side.run()
                } label: {
                    Text(side.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(EzraTheme.muted)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("page-side")
            }
        }
    }
}
