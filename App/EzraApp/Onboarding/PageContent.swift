import EzraIPC
import EzraInference
import EzraSetup
import SwiftUI

/// What one page of the introduction says and offers.
struct PageContent {
    enum Art {
        case voice
        case microphone
        case download
        case keyboard
        case tick
        case allSet
        case taps(SettingsGuide)
        case keyboardState(KeyboardEvidence)
    }

    struct Action {
        let title: LocalizedStringResource
        var isEnabled = true
        let run: () -> Void
    }

    var art: Art?
    let title: LocalizedStringResource
    let body: LocalizedStringResource
    var more: LocalizedStringResource?
    /// For the case that something turns out differently.
    var hint: LocalizedStringResource?
    /// Something stands in the way.
    var warning: LocalizedStringResource?
    var main: Action?
    /// The way out.
    var side: Action?
}

/// Writes the pages from the state of the app.
struct PageWriter {
    let services: AppServices
    /// Nothing has arrived for a while, which iOS does not report.
    let isStalled: Bool
    let openURL: OpenURLAction

    private var name: String { services.identity.displayName }
    private var facts: SetupFacts { services.setup }
    private var onboarding: Onboarding { services.onboarding }

    // MARK: Actions

    private func next(_ title: LocalizedStringResource = "Next") -> PageContent.Action {
        .init(title: title) { onboarding.goOn(facts) }
    }

    private func openSettings(
        for goal: SettingsGuide.Goal, _ title: LocalizedStringResource = "Open Settings"
    ) -> PageContent.Action {
        .init(title: title) { services.openSettings(for: goal, with: openURL) }
    }

    // MARK: Pages

    /// - Parameter stage: only the page with the test field needs it.
    func content(of page: SetupPage, stage: TryStage) -> PageContent {
        switch page {
        case .welcome: welcome
        case .model: model
        case .microphone: microphone
        case .keyboard: keyboard
        case .tryIt: tryIt(stage)
        case .done: done
        }
    }

    private var welcome: PageContent {
        PageContent(
            art: .voice, title: "Speak. \(name) types.",
            body: "In any app. Your voice never leaves this iPhone.",
            more: "Four short steps and you are ready.", main: next("Get started"))
    }

    // MARK: Speech model

    private var model: PageContent {
        switch services.modelStage {
        case .missing(let problem): missingModel(problem)
        case .downloading where isStalled:
            PageContent(
                art: .download, title: "Waiting for the internet",
                body: "The download goes on by itself once this iPhone is online.",
                main: next())
        case .downloading:
            PageContent(
                art: .download, title: "On its way",
                body: "Carry on. It finishes by itself, and you see it at the top.", main: next())
        case .preparing:
            PageContent(
                art: .download, title: "Almost ready",
                body: "This iPhone prepares the model once. Carry on, and keep \(name) open.", main: next())
        case .ready:
            PageContent(
                art: .tick, title: "Speech model ready", body: "\(name) works offline from now on.",
                main: next())
        }
    }

    private func missingModel(_ problem: ModelStage.Problem?) -> PageContent {
        let get = { services.getModel() }
        return switch problem {
        case nil:
            PageContent(
                art: .download, title: "Get the speech model", body: offer,
                more: "This needs the internet once. After it, \(name) works in airplane mode.",
                main: .init(title: "Download", run: get),
                // Someone who deleted the model and only looks around must get past this page.
                side: onboarding.flow?.isSecondLook == true ? next("Later") : nil)
        case .needsSpace(let bytes):
            PageContent(
                art: .download, title: "Get the speech model", body: offer,
                warning: "Free up \(bytes.formatted(.byteCount(style: .file))) on this iPhone first.",
                main: .init(title: "Download", isEnabled: false, run: get), side: next("Later"))
        case .stopped(let message):
            PageContent(
                art: .download, title: "The download stopped",
                body: message.map { "\($0)" } ?? "What has arrived is kept.",
                main: .init(title: "Resume", run: get), side: next("Later"))
        case .failed(let message):
            PageContent(
                art: .download, title: "The model did not open", body: "\(message)",
                main: .init(title: "Try again", run: get), side: next("Later"))
        case .closedTheApp(let hasSmallerModel):
            PageContent(
                art: .download, title: "One more try",
                body: "\(name) closed while this iPhone prepared the model. Keep it open this time.",
                more: hasSmallerModel ? "If it closes again, a smaller model needs less memory." : nil,
                main: .init(title: "Try again", run: get),
                side: hasSmallerModel
                    ? .init(title: "Get a smaller model") { services.getSmallerModel() } : next("Later"))
        }
    }

    private var offer: LocalizedStringResource {
        let size = (services.library.recommended?.downloadSize ?? 0).formatted(.byteCount(style: .file))
        return "\(size), the best fit for this iPhone. It downloads while you do the rest."
    }

    // MARK: Microphone

    private var microphone: PageContent {
        switch facts.microphone {
        case .notAsked:
            PageContent(
                art: .microphone, title: "Let \(name) hear you", body: "iOS asks for the microphone next.",
                more:
                    "The recording stays on this iPhone and is deleted once its text is ready. iOS shows an orange dot while the microphone is on.",
                main: .init(title: "Continue") { Task { await services.requestMicrophone() } })
        case .denied:
            PageContent(
                art: .taps(services.guide(to: .microphone)), title: "The microphone is off",
                body: "\(name) needs it to hear you. One switch in Settings turns it on.",
                more: "iOS asks only once, so the switch is in Settings now.",
                hint: "\(services.guide(to: .microphone).wayToApp)",
                main: openSettings(for: .microphone), side: next("Later"))
        case .allowed:
            PageContent(
                art: .tick, title: "Microphone on", body: "\(name) can hear you.", main: next())
        }
    }

    // MARK: Keyboard

    private var keyboard: PageContent {
        guard facts.keyboard.isAdded else { return missingKeyboard }
        let art = PageContent.Art.keyboardState(facts.keyboard)
        return switch facts.keyboard.fullAccess {
        case .on:
            PageContent(art: art, title: "Keyboard added", body: "Full Access is on too.", main: next())
        case .unconfirmed:
            PageContent(
                art: art, title: "Keyboard added",
                body: "Did you switch on Allow Full Access too? The next page checks it.",
                more: "\(name) sees that switch only once its keyboard has opened.", main: next(),
                side: openSettings(for: .fullAccess, "Open Settings again"))
        case .off:
            PageContent(
                art: art, title: "Full Access is off",
                body: "You can type, but not dictate. \(services.guide(to: .fullAccess).inShort)",
                main: openSettings(for: .fullAccess), side: next("Later"))
        }
    }

    private var missingKeyboard: PageContent {
        let guide = services.guide(to: .keyboard)
        if onboarding.cameBackWithoutKeyboard {
            return PageContent(
                art: .taps(guide), title: "Not switched on yet", body: "\(guide.inShort)",
                main: openSettings(for: .keyboard), side: next("Later"))
        }
        return PageContent(
            art: .taps(guide), title: "Switch on the keyboard",
            body: "One trip to Settings, two switches. When iOS warns you, tap Allow.",
            more:
                "Full Access lets the keyboard talk to this app. iOS warns about every keyboard. This one never goes online.",
            hint: "\(guide.wayToApp)", main: openSettings(for: .keyboard))
    }

    // MARK: Trying it

    private func tryIt(_ stage: TryStage) -> PageContent {
        let later = next("Do this later")
        return switch stage {
        case .tapField: PageContent(title: "Try it once", body: "Tap the field below.", side: later)
        case .chooseKeyboard:
            PageContent(
                title: "Hold the globe, choose \(name)", body: "It is at the bottom left.",
                more: "You do this once. iOS remembers your last keyboard.", side: later)
        case .fullAccessOff:
            PageContent(
                title: "Full Access is off",
                body: "You can type, but not dictate. \(services.guide(to: .fullAccess).inShort)",
                main: openSettings(for: .fullAccess), side: later)
        case .microphoneOff where facts.microphone == .notAsked:
            PageContent(
                title: "The microphone is off", body: "iOS asks for the microphone next.",
                main: .init(title: "Continue") { Task { await services.requestMicrophone() } }, side: later)
        case .microphoneOff:
            PageContent(
                title: "The microphone is off", body: "\(services.guide(to: .microphone).inShort)",
                main: openSettings(for: .microphone), side: later)
        case .modelNotReady where facts.model == .missing:
            PageContent(
                title: "No speech model yet", body: "The mic turns orange once it is here.",
                main: .init(title: "Get the speech model") { onboarding.open(.model) }, side: later)
        case .modelNotReady:
            PageContent(
                title: "Nearly ready", body: "The mic turns orange once the speech model is here.",
                side: later)
        case .speak: PageContent(title: "Tap the orange mic", body: "Then say anything.", side: later)
        case .listening: PageContent(title: "Listening", body: "Say anything, then tap the tick.")
        case .transcribing: PageContent(title: "One moment", body: "Your words are on their way.")
        case .worked:
            PageContent(title: "It works", body: "Your words, typed by \(name).", main: next())
        }
    }

    // MARK: The end

    private var done: PageContent {
        guard let gap = facts.gap else {
            guard !EzraFeatureFlags.dictatesInKeyboard else {
                return PageContent(
                    art: .allSet, title: "All set", body: "Tap the orange mic in any app, and speak.",
                    more: "\(name) can stay closed. The keyboard does everything itself.", main: next("Done"))
            }
            return PageContent(
                art: .allSet, title: "All set",
                body: "Tap the orange mic in any app. If \(name) opens first, swipe back and speak.",
                more: "After that the mic stays ready for a while, and \(name) stays in the background.",
                main: next("Done"))
        }
        let rest: LocalizedStringResource =
            switch gap {
            case .microphone: "The microphone is still off. The next page has a button for it."
            case .keyboard: "The keyboard is still off. The next page has a button for it."
            case .fullAccess: "Full Access is still off. The next page has a button for it."
            case .model: "The speech model is still missing. The next page has a button for it."
            case .waitingForModel where facts.model == .preparing:
                "The speech model is almost ready. Keep \(name) open for a minute or two."
            case .waitingForModel:
                "The speech model is still downloading. You can use your iPhone meanwhile."
            case .unopenedKeyboard: "Open the keyboard once to finish."
            }
        return PageContent(art: .keyboard, title: "Nearly there", body: rest, main: next("Done"))
    }
}
