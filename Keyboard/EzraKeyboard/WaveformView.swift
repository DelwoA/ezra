import UIKit

/// The loudness of the last second, newest in the middle: 32 bars in one shape layer.
///
/// It moves only when `add` is called, which happens only for new audio. In between, the bars glide to their
/// new height, and once they are there nothing runs.
final class WaveformView: UIView {
    /// On each side of the middle.
    private static let sideBars = 16
    /// Without words. Next to them it is smaller, and the bars are as much closer together.
    static let width: CGFloat = 288
    /// How much of the way a bar goes in one frame at 60 frames a second.
    private static let glide = 0.28

    /// Newest first.
    private var levels = [CGFloat](repeating: 0, count: sideBars)
    /// What is drawn, on its way to `levels`.
    private var drawn = [CGFloat](repeating: 0, count: sideBars)
    private var link: CADisplayLink?

    /// While nothing is recorded.
    var isDim = false {
        didSet { layer.opacity = isDim ? 0.3 : 1 }
    }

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
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Made only when VoiceOver asks, and not ten times a second.
    override var accessibilityValue: String? {
        get { Double(levels[0]).formatted(.percent.precision(.fractionLength(0))) }
        set {}
    }

    func add(_ level: Float) {
        levels.removeLast()
        levels.insert(CGFloat(level), at: 0)
        move()
    }

    /// Nothing is being recorded.
    func rest() {
        guard levels.contains(where: { $0 > 0 }) else { return }
        levels = [CGFloat](repeating: 0, count: levels.count)
        move()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        redraw()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stop() }
    }

    // MARK: Moving

    /// A display link keeps its target alive, and this one lets go of the view.
    private final class LinkTarget {
        weak var view: WaveformView?
        init(_ view: WaveformView) { self.view = view }
        @objc func step(_ link: CADisplayLink) {
            guard let view else { return link.invalidate() }
            view.step(link.targetTimestamp - link.timestamp)
        }
    }

    private func move() {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else {
            drawn = levels
            return redraw()
        }
        guard link == nil else { return }
        let link = CADisplayLink(target: LinkTarget(self), selector: #selector(LinkTarget.step))
        link.preferredFrameRateRange = .init(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    private func step(_ time: CFTimeInterval) {
        let part = 1 - pow(1 - Self.glide, time * 60)
        var isMoving = false
        for index in drawn.indices {
            let rest = levels[index] - drawn[index]
            if abs(rest) < 0.004 {
                drawn[index] = levels[index]
            } else {
                drawn[index] += rest * part
                isMoving = true
            }
        }
        if !isMoving { stop() }
        redraw()
    }

    // MARK: Drawing

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.lineWidth = 2 + distance / 6
        shape.strokeColor = color.cgColor
        shape.path = (UIAccessibility.isReduceMotionEnabled ? levelBar : bars).cgPath
        CATransaction.commit()
    }

    /// From one bar to the next.
    private var distance: CGFloat { bounds.width / CGFloat(2 * Self.sideBars) }

    /// Warmer while the user speaks up.
    private var color: UIColor {
        let calm = Theme.accent.resolvedColor(with: traitCollection)
        let loudness = (drawn[0] - 0.6) / 0.4
        guard loudness > 0 else { return calm }
        return calm.mixed(with: Theme.accentGlow.resolvedColor(with: traitCollection), by: min(loudness, 1))
    }

    private var bars: UIBezierPath {
        let path = UIBezierPath()
        for index in 0..<Self.sideBars {
            // Lower towards the edges, so that older sound fades out.
            let height = drawn[index] * (1 - 0.7 * CGFloat(index) / CGFloat(Self.sideBars - 1))
            let half = max(0.1, height * (bounds.height - shape.lineWidth) / 2)
            for side in [-1, 1] as [CGFloat] {
                let x = bounds.midX + side * (CGFloat(index) + 0.5) * distance
                path.move(to: CGPoint(x: x, y: bounds.midY - half))
                path.addLine(to: CGPoint(x: x, y: bounds.midY + half))
            }
        }
        return path
    }

    /// One bar that shows the level, instead of bars that travel.
    private var levelBar: UIBezierPath {
        let path = UIBezierPath()
        let half = max(0.1, (bounds.width / 2 - 2) * levels[0])
        path.move(to: CGPoint(x: bounds.midX - half, y: bounds.midY))
        path.addLine(to: CGPoint(x: bounds.midX + half, y: bounds.midY))
        return path
    }
}

extension UIColor {
    fileprivate func mixed(with other: UIColor, by part: CGFloat) -> UIColor {
        var (r1, g1, b1, r2, g2, b2) = (CGFloat(), CGFloat(), CGFloat(), CGFloat(), CGFloat(), CGFloat())
        getRed(&r1, green: &g1, blue: &b1, alpha: nil)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: nil)
        return UIColor(
            red: r1 + (r2 - r1) * part, green: g1 + (g2 - g1) * part, blue: b1 + (b2 - b1) * part, alpha: 1)
    }
}
