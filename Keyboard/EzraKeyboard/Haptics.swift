import EzraFormatting
import EzraIPC
import UIKit

/// Plays what `KeyboardFeedback` decides, and the click of a key. No state depends on it alone.
final class Haptics {
    /// From the app's settings.
    var feedback = KeyboardFeedback()

    private let keyTaps = KeyTaps()
    // Made once for the whole life of the keyboard, because a new one is not ready.
    private let light: UIImpactFeedbackGenerator
    private let medium: UIImpactFeedbackGenerator
    private let heavy: UIImpactFeedbackGenerator
    private let rigid: UIImpactFeedbackGenerator
    private let soft: UIImpactFeedbackGenerator
    private let selection: UISelectionFeedbackGenerator
    private let notification: UINotificationFeedbackGenerator

    /// - Parameter view: the keyboard's root view, which outlives the keys and the sheet.
    init(view: UIView) {
        light = UIImpactFeedbackGenerator(style: .light, view: view)
        medium = UIImpactFeedbackGenerator(style: .medium, view: view)
        heavy = UIImpactFeedbackGenerator(style: .heavy, view: view)
        rigid = UIImpactFeedbackGenerator(style: .rigid, view: view)
        soft = UIImpactFeedbackGenerator(style: .soft, view: view)
        selection = UISelectionFeedbackGenerator(view: view)
        notification = UINotificationFeedbackGenerator(view: view)
    }

    /// Call when the keyboard appears, so that the first key is not late.
    func prepare() {
        keyTaps.start(with: feedback.taps)
        prepareGenerators(after: nil)
    }

    /// Call when the keyboard goes away.
    func rest() {
        keyTaps.stop()
    }

    /// A finger landed on a key or a button. Call it before anything else that the touch does.
    func press(_ event: KeyboardFeedback.Event) {
        play(event)
        // Silent unless the user has the keyboard sound on in iOS. That is a switch of its own, so this does not
        // follow the one for haptics.
        UIDevice.current.playInputClick()
    }

    /// Something happened that is not a finger landing.
    func play(_ event: KeyboardFeedback.Event) {
        switch feedback.haptic(for: event) {
        case .tap(let tap): keyTaps.play(tap)
        case .impact(let style, let intensity): impact(style).impactOccurred(intensity: intensity)
        case .selection: selection.selectionChanged()
        case .success: notification.notificationOccurred(.success)
        case .error: notification.notificationOccurred(.error)
        case nil: return
        }
        prepareGenerators(after: event)
    }

    private func prepareGenerators(after event: KeyboardFeedback.Event?) {
        for generator in feedback.generatorsToPrepare(after: event) {
            switch generator {
            case .impact(let style): impact(style).prepare()
            case .selection: selection.prepare()
            case .notification: notification.prepare()
            }
        }
    }

    private func impact(_ style: KeyboardFeedback.Style) -> UIImpactFeedbackGenerator {
        switch style {
        case .light: light
        case .medium: medium
        case .heavy: heavy
        case .rigid: rigid
        case .soft: soft
        }
    }
}

/// The keyboard's root view. iOS plays the click of a key only while a view that asks for it is on screen.
final class KeyboardRootView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}

extension KeyboardFeedback.Event {
    init(_ key: Key) {
        switch key {
        case .character: self = .letter
        case .space: self = .space
        case .delete: self = .delete
        case .shift, .enter, .layer, .globe: self = .functionKey
        }
    }

    /// - Parameter tick: counts from 1.
    init(repeatOfDelete tick: Int) {
        self = DeleteRepeat.isWord(tick: tick) ? .deleteWord : .deleteRepeat
    }
}

extension UIControl {
    /// Calls back when a finger lands, long before the button does its work.
    func onTouchDown(_ action: @escaping () -> Void) {
        addAction(UIAction { _ in action() }, for: .touchDown)
    }
}
