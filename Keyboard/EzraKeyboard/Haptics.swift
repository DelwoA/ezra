import EzraIPC
import UIKit

/// The feedback for each event. No state depends on it alone.
final class Haptics {
    enum Event {
        case keyPress
        /// The space bar became a trackpad, a word was deleted, or lifting the finger now cancels.
        case threshold
        case cursorStep
        case modeChange
        case recordingStart
        case recordingStop
        case inserted
        case undone
        case cancelled
        case failed
    }

    /// From the app's settings.
    var isEnabled = true
    var strength = KeyboardOptions.HapticStrength.standard

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let selection = UISelectionFeedbackGenerator()
    private let notification = UINotificationFeedbackGenerator()

    /// Call when the keyboard appears, so that the first event is not late.
    func prepare() {
        guard isEnabled else { return }
        light.prepare()
        medium.prepare()
    }

    func play(_ event: Event) {
        guard isEnabled else { return }
        switch event {
        case .keyPress:
            light.impactOccurred(intensity: keyIntensity)
            light.prepare()
        case .threshold, .cancelled:
            light.impactOccurred()
            light.prepare()
        case .modeChange, .cursorStep:
            selection.selectionChanged()
            selection.prepare()
        case .recordingStart:
            medium.impactOccurred()
            rigid.prepare()
        case .recordingStop:
            rigid.impactOccurred()
            notification.prepare()
        case .inserted:
            notification.notificationOccurred(.success)
            medium.prepare()
        case .undone:
            soft.impactOccurred()
        case .failed:
            notification.notificationOccurred(.error)
            medium.prepare()
        }
    }

    /// Only the keys, which are felt hundreds of times a day.
    private var keyIntensity: CGFloat {
        switch strength {
        case .subtle: 0.4
        case .standard: 0.65
        case .crisp: 1
        }
    }
}
