import UIKit

/// How things move. With Reduce Motion on, nothing moves or grows, and only a short fade is left.
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Fast at first, and slower towards the end.
    static let easing = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.3, 1)

    /// Goes a little too far and comes back, like something that was let go.
    static func spring(
        _ duration: TimeInterval, bounce: CGFloat = 0.35, _ changes: @escaping () -> Void
    ) {
        UIView.animate(
            springDuration: duration, bounce: bounce,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: changes)
    }

    /// The same easing for views.
    @discardableResult
    static func ease(
        _ duration: TimeInterval, after delay: TimeInterval = 0, _ changes: @escaping () -> Void,
        completion: (() -> Void)? = nil
    ) -> UIViewPropertyAnimator {
        let animator = UIViewPropertyAnimator(
            duration: isReduced ? min(duration, 0.1) : duration, controlPoint1: CGPoint(x: 0.22, y: 0.8),
            controlPoint2: CGPoint(x: 0.3, y: 1), animations: changes)
        if let completion { animator.addCompletion { _ in completion() } }
        animator.startAnimation(afterDelay: isReduced ? 0 : delay)
        return animator
    }

    /// What was in front of the keys makes room for them.
    static func stepBack(_ view: UIView) -> UIViewPropertyAnimator {
        ease(0.15) {
            view.alpha = 0
            if !isReduced { view.transform = CGAffineTransform(translationX: 0, y: 6) }
        }
    }

    /// What takes the place of something else comes from a little below.
    @discardableResult
    static func comeUp(_ view: UIView) -> UIViewPropertyAnimator {
        view.alpha = 0
        if !isReduced { view.transform = CGAffineTransform(translationX: 0, y: 12) }
        return ease(0.26) {
            view.alpha = 1
            view.transform = .identity
        }
    }

    /// Slow at first, and faster towards the end: something that goes, and does not come back.
    static func leave(
        _ duration: TimeInterval, _ changes: @escaping () -> Void, completion: @escaping () -> Void
    ) {
        let animator = UIViewPropertyAnimator(
            duration: isReduced ? min(duration, 0.1) : duration, controlPoint1: CGPoint(x: 0.5, y: 0),
            controlPoint2: CGPoint(x: 0.9, y: 0.5), animations: changes)
        animator.addCompletion { _ in completion() }
        animator.startAnimation()
    }

    /// Words that are in the text field now go up, to where they are.
    static func rise(_ words: UIView, completion: @escaping () -> Void) {
        leave(0.21) {
            words.alpha = 0
            guard !isReduced else { return }
            words.transform = CGAffineTransform(translationX: 0, y: -70).scaledBy(x: 0.94, y: 0.94)
        } completion: {
            completion()
        }
    }

    /// The new picture of a layer fades over the old one. Call it before the layer changes. What looks the same in both
    /// does not move or flicker.
    static func crossfade(_ layer: CALayer, _ duration: TimeInterval) {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = isReduced ? min(duration, 0.1) : duration
        transition.timingFunction = easing
        // A second one takes the place of the first.
        layer.add(transition, forKey: kCATransition)
    }

    /// A button under a finger. Letting go has the bounce.
    static func press(_ view: UIView, isDown: Bool, scale: CGFloat = 0.92) {
        let transform = isDown ? CGAffineTransform(scaleX: scale, y: scale) : .identity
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

    /// Something new in a place that stays. Nothing moves, also without Reduce Motion.
    static func fadeIn(_ view: UIView) {
        view.alpha = 0.25
        ease(0.17) { view.alpha = 1 }
    }
}

extension CALayer {
    /// A ring that leaves the finger: holding has changed what the finger does. Gone right after.
    func showPulse(at point: CGPoint, for traits: UITraitCollection) {
        let ring = CALayer()
        ring.frame = CGRect(x: point.x - 27, y: point.y - 27, width: 54, height: 54)
        ring.cornerRadius = 27
        ring.borderWidth = 2.5
        ring.borderColor = Theme.accent.resolvedColor(with: traits).cgColor
        ring.opacity = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let growth = CABasicAnimation(keyPath: "transform.scale")
        growth.fromValue = 0.6
        growth.toValue = 1.7
        let animation = CAAnimationGroup()
        animation.animations = [fade, growth]
        animation.duration = 0.42
        animation.timingFunction = Motion.easing
        ring.add(animation, forKey: nil)
        addSublayer(ring)
        CATransaction.commit()
    }
}
