import UIKit

/// The feedback for each event. No state depends on it alone.
final class Haptics {
    enum Event {
        case keyPress
        case modeChange
        case recordingStart
        case recordingStop
        case inserted
        case cancelled
        case failed
    }

    /// From the app's settings.
    var isEnabled = true

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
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
        case .keyPress, .cancelled:
            light.impactOccurred()
            light.prepare()
        case .modeChange:
            selection.selectionChanged()
        case .recordingStart:
            medium.impactOccurred()
            rigid.prepare()
        case .recordingStop:
            rigid.impactOccurred()
            notification.prepare()
        case .inserted:
            notification.notificationOccurred(.success)
            medium.prepare()
        case .failed:
            notification.notificationOccurred(.error)
            medium.prepare()
        }
    }
}
