import UIKit

/// How things move. With Reduce Motion on, nothing moves or grows, and only a short fade is left.
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Goes a little too far and comes back, like something that was let go.
    static func spring(
        _ duration: TimeInterval, bounce: CGFloat = 0.35, _ changes: @escaping () -> Void
    ) {
        UIView.animate(
            springDuration: duration, bounce: bounce,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: changes)
    }

    /// Fast at first, and slower towards the end.
    static func ease(
        _ duration: TimeInterval, _ changes: @escaping () -> Void, completion: (() -> Void)? = nil
    ) {
        let animator = UIViewPropertyAnimator(
            duration: isReduced ? min(duration, 0.1) : duration, controlPoint1: CGPoint(x: 0.22, y: 0.8),
            controlPoint2: CGPoint(x: 0.3, y: 1), animations: changes)
        if let completion { animator.addCompletion { _ in completion() } }
        animator.startAnimation()
    }

    /// A button under a finger. Letting go has the bounce.
    static func press(_ view: UIView, isDown: Bool) {
        let transform = isDown ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
        guard !isReduced, view.transform != transform else { return }
        spring(0.22) { view.transform = transform }
    }

    /// Something new in a place that was empty a moment ago.
    static func appear(_ view: UIView) {
        view.alpha = 0.25
        if !isReduced { view.transform = CGAffineTransform(translationX: 0, y: 3) }
        ease(0.17) {
            view.alpha = 1
            view.transform = .identity
        }
    }
}
