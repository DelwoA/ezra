import UIKit

/// The loudness of the last second or two, newest in the middle. One shape layer and a few numbers.
///
/// It moves only when `add` is called, which happens only for new audio.
final class WaveformView: UIView {
    /// On each side of the middle bar.
    private static let sideBars = 14
    /// As long as the time between two levels, so that one movement runs into the next.
    private static let step: CFTimeInterval = 0.12

    /// Newest first.
    private var levels = [CGFloat](repeating: 0, count: sideBars + 1)

    override class var layerClass: AnyClass { CAShapeLayer.self }
    private var shape: CAShapeLayer { layer as! CAShapeLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Microphone level")
        accessibilityTraits = [.image, .updatesFrequently]
        accessibilityIdentifier = "waveform"
        shape.lineCap = .round
        shape.lineWidth = 4
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Made only when VoiceOver asks, and not ten times a second.
    override var accessibilityValue: String? {
        get { Double(levels.first ?? 0).formatted(.percent.precision(.fractionLength(0))) }
        set {}
    }

    func add(_ level: Float) {
        levels.removeLast()
        levels.insert(CGFloat(level), at: 0)
        redraw(isAnimated: true)
    }

    /// Nothing is being recorded.
    func rest() {
        guard levels.contains(where: { $0 > 0 }) else { return }
        levels = [CGFloat](repeating: 0, count: levels.count)
        redraw(isAnimated: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw(isAnimated: false)
    }

    private func redraw(isAnimated: Bool) {
        let reducesMotion = UIAccessibility.isReduceMotionEnabled
        let path = (reducesMotion ? levelBar : bars).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.strokeColor = Theme.accent.resolvedColor(with: traitCollection).cgColor
        // Every path has the same number of points, so Core Animation can move one into the next by itself.
        if isAnimated, !reducesMotion, let current = shape.presentation()?.path ?? shape.path {
            let movement = CABasicAnimation(keyPath: "path")
            movement.fromValue = current
            movement.duration = Self.step
            shape.add(movement, forKey: "path")
        }
        shape.path = path
        CATransaction.commit()
    }

    private var bars: UIBezierPath {
        let path = UIBezierPath()
        let distance = bounds.width / CGFloat(2 * Self.sideBars + 1)
        for index in -Self.sideBars...Self.sideBars {
            // Lower towards the edges, so that older sound fades out.
            let height = levels[abs(index)] * (1 - 0.75 * CGFloat(abs(index)) / CGFloat(Self.sideBars))
            let half = max(0.5, height * (bounds.height / 2 - 2))
            let x = bounds.midX + CGFloat(index) * distance
            path.move(to: CGPoint(x: x, y: bounds.midY - half))
            path.addLine(to: CGPoint(x: x, y: bounds.midY + half))
        }
        return path
    }

    /// One bar that shows the level, instead of bars that travel.
    private var levelBar: UIBezierPath {
        let path = UIBezierPath()
        let half = max(1, (bounds.width / 2 - 2) * (levels.first ?? 0))
        path.move(to: CGPoint(x: bounds.midX - half, y: bounds.midY))
        path.addLine(to: CGPoint(x: bounds.midX + half, y: bounds.midY))
        return path
    }
}
