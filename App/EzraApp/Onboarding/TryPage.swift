import Combine
import EzraIPC
import EzraSetup
import SwiftUI

/// The last step: the user speaks into a field of the app. It also shows whether Full Access is on, which only a
/// keyboard on screen can tell.
struct TryPage: View {
    let services: AppServices
    let writer: PageWriter
    @FocusState.Binding var isFocused: Bool
    @State private var text = ""
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver

    private var onboarding: Onboarding { services.onboarding }
    private var facts: SetupFacts { services.setup }
    /// In landscape the keyboard leaves about 100 points.
    private var isSmall: Bool { isFocused && verticalSizeClass == .compact }

    private var stage: TryStage {
        let dictation: TryStage.Dictation =
            switch services.dictation.phase {
            case .recording: .recording
            case .transcribing: .transcribing
            case .idle, .finished, .failed, .modelMissing, .microphoneDenied: .idle
            }
        return TryStage(
            keyboard: isFocused ? onboarding.testKeyboard : .none, dictation: dictation,
            hasDictated: onboarding.hasDictated, facts: facts)
    }

    var body: some View {
        let content = writer.content(of: .tryIt, stage: stage)
        ScrollViewReader { scroller in
            ScrollView {
                // The field keeps its place in this stack, or it would lose the keyboard when the phone turns.
                VStack(spacing: isSmall ? 6 : 14) {
                    if isSmall {
                        Text(content.title).font(.headline).accessibilityIdentifier("page-title")
                    } else {
                        PageWords(content: content).frame(minHeight: 104, alignment: .top)
                    }
                    TestField(
                        services: services, prompt: isFocused ? Text(verbatim: "") : Text("Tap here"),
                        isSmall: isSmall, text: $text, isFocused: $isFocused)
                    if !isSmall {
                        landed
                        PageButtons(content: content).padding(.top, 10).id("buttons")
                    }
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 28)
                .padding(.vertical, isSmall ? 6 : 16)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: stage) {
                // On a small iPhone the keyboard would hide the way out. While there is something to do on this
                // page, the words that say it matter more.
                let hasWayOut = content.main != nil || content.side != nil
                if hasWayOut, ![.tapField, .chooseKeyboard, .speak].contains(stage) {
                    withAnimation { scroller.scrollTo("buttons", anchor: .bottom) }
                }
            }
        }
        .task {
            // With VoiceOver, the field would interrupt the instructions.
            guard !hasVoiceOver, !onboarding.hasDictated else { return }
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { isFocused = true }
        }
        .task(id: onboarding.hasDictated) {
            // The keyboard goes before the page does.
            guard onboarding.hasDictated else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { isFocused = false }
        }
        .opensKeyboard($isFocused, for: onboarding)
        .onChange(of: facts.keyboard.fullAccess) { _, fullAccess in
            guard fullAccess == .on else { return }
            AccessibilityNotification.Announcement(String(localized: "Full Access is on")).post()
        }
    }

    /// The ticks earned on this page. Without one there is no empty row, which on a small iPhone would push the
    /// button below the keyboard.
    @ViewBuilder private var landed: some View {
        let hasFullAccess = facts.keyboard.fullAccess == .on
        if hasFullAccess || onboarding.hasDictated {
            HStack(spacing: 22) {
                if hasFullAccess { tick("Full Access") }
                if onboarding.hasDictated { tick("First words") }
            }
            .frame(minHeight: 28)
        }
    }

    private func tick(_ name: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            Tick(isOn: true, size: 24)
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(EzraTheme.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue("Done")
    }
}

extension View {
    /// Back from Settings: once the keyboard is on screen, the app knows whether Full Access is on.
    func opensKeyboard(_ isFocused: FocusState<Bool>.Binding, for onboarding: Onboarding) -> some View {
        task(id: onboarding.wantsKeyboard) {
            guard onboarding.wantsKeyboard else { return }
            // After a new start of the app, the field needs a moment.
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            isFocused.wrappedValue = true
            onboarding.keyboardOpens()
        }
    }
}

/// A field to speak into. It notices which keyboard is below it, and when the words of a dictation arrive.
struct TestField: View {
    let services: AppServices
    let prompt: Text
    /// Two lines and nothing else.
    let isSmall: Bool
    var minHeight: CGFloat = 84
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool

    private static let keyboardChanges = Publishers.MergeMany(
        [
            UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidHideNotification,
            UITextInputMode.currentInputModeDidChangeNotification,
        ].map { NotificationCenter.default.publisher(for: $0) })

    /// `--field` next to `--demo` makes it a field for something else than text, for the tests of the keys.
    private static let keyboardType: UIKeyboardType = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--demo"), let index = arguments.firstIndex(of: "--field") else {
            return .default
        }
        return switch arguments.dropFirst(index + 1).first {
        case "address": .URL
        case "web-search": .webSearch
        case "mail": .emailAddress
        case "social": .twitter
        case "numbers": .numbersAndPunctuation
        case "digits": .numberPad
        case "decimal": .decimalPad
        case "ascii": .asciiCapable
        default: .default
        }
    }()

    var body: some View {
        TextField(
            "Test field", text: $text, prompt: prompt.foregroundStyle(EzraTheme.muted), axis: .vertical
        )
        .lineLimit(isSmall ? 1...2 : 1...10)
        .focused($isFocused)
        .keyboardType(Self.keyboardType)
        .font(.system(.body))
        .frame(minHeight: isSmall ? 0 : minHeight - 28, alignment: .top)
        .padding(.horizontal, 16)
        .padding(.vertical, isSmall ? 8 : 14)
        .background(EzraTheme.card, in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(isFocused ? EzraTheme.muted : EzraTheme.hairline, lineWidth: 1.5)
        }
        // The padding belongs to the field too.
        .onTapGesture { isFocused = true }
        .accessibilityIdentifier("sample")
        .onChange(of: text) { old, new in
            // A dictation arrives in one piece, and typing does not.
            guard new.count > old.count + 1 else { return }
            // Of what the keyboard does itself the app sees only the text.
            if EzraFeatureFlags.dictatesInKeyboard {
                services.onboarding.textArrived()
            } else if case .finished = services.dictation.phase {
                services.onboarding.textArrived()
            }
        }
        .onChange(of: isFocused) { services.onboarding.testKeyboardChanged() }
        .onReceive(Self.keyboardChanges) { _ in services.onboarding.testKeyboardChanged() }
    }
}
