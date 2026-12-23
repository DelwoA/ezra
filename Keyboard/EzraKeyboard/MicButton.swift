import UIKit

/// The orange microphone. One view that draws a circle, a symbol, and a ring with a green dot while the
/// microphone is on already.
final class MicButton: UIControl {
    /// False if there can be no dictation, and a tap only says why.
    var isPossible = true { didSet { if isPossible != oldValue { setNeedsDisplay() } } }
    /// A dictation starts at once, without opening the app.
    var isLive = false { didSet { if isLive != oldValue { setNeedsDisplay() } } }
    var diameter: CGFloat = 36 { didSet { if diameter != oldValue { setNeedsDisplay() } } }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            setNeedsDisplay()
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            UIView.animate(
                withDuration: 0.09, delay: 0,
                options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
            ) {
                self.transform = self.isHighlighted ? .init(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "mic-button"
        accessibilityLabel = String(localized: "Dictate")
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MicButton, _) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ rect: CGRect) {
        let circle = CGRect(
            x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        if isPossible {
            (isHighlighted ? Theme.accentPressed : Theme.accent).setFill()
        } else {
            (isHighlighted ? Theme.functionKeyPressed : Theme.control).setFill()
        }
        UIBezierPath(ovalIn: circle).fill()

        let symbol = UIImage.symbol(isPossible ? "mic.fill" : "mic.slash", size: 16, weight: .semibold)
        if let image = symbol?.withTintColor(
            isPossible ? Theme.onAccent : Theme.mutedText, renderingMode: .alwaysOriginal)
        {
            image.draw(
                at: CGPoint(x: bounds.midX - image.size.width / 2, y: bounds.midY - image.size.height / 2))
        }

        guard isPossible, isLive else { return }
        let ring = UIBezierPath(ovalIn: circle.insetBy(dx: -2, dy: -2))
        ring.lineWidth = 2
        Theme.accent.withAlphaComponent(0.35).setStroke()
        ring.stroke()
        // On the edge of the circle, at the top right.
        let offset = diameter / 2 * 0.7
        let center = CGPoint(x: bounds.midX + offset, y: bounds.midY - offset)
        for (radius, color) in [(4.5, Theme.background), (3, Theme.success)] as [(CGFloat, UIColor)] {
            color.setFill()
            UIBezierPath(
                arcCenter: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true
            ).fill()
        }
    }
}
