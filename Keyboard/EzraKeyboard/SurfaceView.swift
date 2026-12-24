import UIKit

/// The one deep grey behind everything. In the middle it covers what iOS draws around a keyboard, because that is glass:
/// the page of the app in front would shine through between the keys and behind the words. At the edges it has iOS's own
/// grey and ends at nothing, so there is no edge between the two. This works only in the colours that iOS draws in, light
/// or dark, which are those of the app in front. So the keyboard has no choice of its own.
///
/// The GPU draws the gradient, so this needs no memory for a picture.
final class SurfaceView: UIView {
    /// - `at`: points of the upright keyboard, or the share of the way from the middle to an edge.
    /// - `depth`: from iOS's grey, 0, to the keyboard's own, 1.
    /// - `cover`: how much of what lies behind is gone.
    private typealias Stop = (at: Double, depth: Double, cover: Double)

    private static let upright: [Stop] = [
        (0, 0, 0), (6, 0.05, 0.5), (14, 0.15, 1), (26, 0.43, 1), (50, 0.83, 1), (153, 1, 1), (200, 0.58, 1),
        (216, 0.33, 1), (232, 0.15, 1), (248, 0.07, 1), (264, 0, 0),
    ]
    /// With the phone on its side, iOS's grey is on the left and the right too.
    private static let onItsSide: [Stop] = [
        (0, 1, 1), (0.5, 0.92, 1), (0.75, 0.5, 0.95), (0.9, 0.13, 0.6), (1, 0, 0),
    ]
    /// The upper corners of iOS's grey are round on an iPhone 12 Pro Max, by 26 points. Outside them is the app in front.
    private static let corner: CGFloat = 27

    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }
    private var metrics = KeyboardMetrics.upright

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.corner
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        layer.masksToBounds = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SurfaceView, _) in view.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        update()
    }

    private func update() {
        let isUpright = metrics == .upright
        let stops = isUpright ? Self.upright : Self.onItsSide
        let edge = Theme.strip.resolvedColor(with: traitCollection)
        let middle = Theme.graphite.resolvedColor(with: traitCollection)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.type = isUpright ? .axial : .radial
        gradient.startPoint = isUpright ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = isUpright ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 1)
        gradient.locations = stops.map { NSNumber(value: isUpright ? $0.at / metrics.height : $0.at) }
        gradient.colors = stops.map {
            edge.mixed(with: middle, share: $0.depth).withAlphaComponent($0.cover).cgColor
        }
        CATransaction.commit()
    }
}

extension UIColor {
    /// Both must be colours that no longer change.
    fileprivate func mixed(with other: UIColor, share: CGFloat) -> UIColor {
        var mine: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        var its: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        getRed(&mine.0, green: &mine.1, blue: &mine.2, alpha: nil)
        other.getRed(&its.0, green: &its.1, blue: &its.2, alpha: nil)
        return UIColor(
            red: mine.0 + (its.0 - mine.0) * share, green: mine.1 + (its.1 - mine.1) * share,
            blue: mine.2 + (its.2 - mine.2) * share, alpha: 1)
    }
}

/// The light behind the waveform while the microphone listens. It ends at nothing before the edges.
final class GlowView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        alpha = 0
        gradient.type = .radial
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        gradient.locations = [0, 0.36, 0.7, 1]
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: GlowView, _) in view.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func update() {
        let color = Theme.accentGlow.resolvedColor(with: traitCollection)
        gradient.colors = [0.24, 0.12, 0.036, 0].map { color.withAlphaComponent($0).cgColor }
    }
}
