import UIKit

/// The loudness of the last few seconds. One shape layer and 24 numbers.
///
/// It moves only when `add` is called, which happens only for new audio.
final class WaveformView: UIView {
    private static let count = 24

    private var levels = [CGFloat](repeating: 0, count: count)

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
        shape.lineWidth = 3
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Made only when VoiceOver asks, and not ten times a second.
    override var accessibilityValue: String? {
        get { Double(levels.last ?? 0).formatted(.percent.precision(.fractionLength(0))) }
        set {}
    }

    func add(_ level: Float) {
        levels.removeFirst()
        levels.append(CGFloat(level))
        redraw()
    }

    func reset() {
        levels = [CGFloat](repeating: 0, count: Self.count)
        redraw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw()
    }

    private func redraw() {
        let path = UIBezierPath()
        if UIAccessibility.isReduceMotionEnabled {
            // One bar that shows the level, instead of bars that travel.
            let width = max(3, bounds.width * (levels.last ?? 0))
            path.move(to: CGPoint(x: 1.5, y: bounds.midY))
            path.addLine(to: CGPoint(x: width, y: bounds.midY))
        } else {
            let step = bounds.width / CGFloat(Self.count)
            for (index, level) in levels.enumerated() {
                let x = (CGFloat(index) + 0.5) * step
                let half = max(0.5, level * (bounds.height / 2 - 2))
                path.move(to: CGPoint(x: x, y: bounds.midY - half))
                path.addLine(to: CGPoint(x: x, y: bounds.midY + half))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.strokeColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
        shape.path = path.cgPath
        CATransaction.commit()
    }
}
