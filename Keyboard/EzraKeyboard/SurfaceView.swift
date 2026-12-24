import UIKit

/// The one deep grey behind everything. It lies over the grey that iOS draws around a keyboard and ends at
/// nothing, so there is no edge between the two. This works only in the colours that iOS draws in, light or dark, which
/// are those of the app in front. So the keyboard has no choice of its own.
///
/// The GPU draws the gradient, so this needs no memory for a picture.
final class SurfaceView: UIView {
    /// How strong the grey is, from the first point to the last. The numbers are points of the upright keyboard.
    private static let upright: [(y: Double, strength: Double)] = [
        (0, 0), (13, 0.07), (26, 0.26), (50, 0.5), (153, 0.6), (200, 0.35), (216, 0.2), (232, 0.09), (264, 0),
    ]
    /// From the middle to each edge: with the phone on its side, iOS's grey is on the left and the right too.
    private static let onItsSide: [(y: Double, strength: Double)] = [
        (0, 0.6), (0.5, 0.55), (0.75, 0.3), (0.9, 0.08), (1, 0),
    ]

    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }
    private var metrics = KeyboardMetrics.upright

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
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
        let color = Theme.graphite.resolvedColor(with: traitCollection)
        let opacity = color.cgColor.alpha
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.type = isUpright ? .axial : .radial
        gradient.startPoint = isUpright ? CGPoint(x: 0.5, y: 0) : CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = isUpright ? CGPoint(x: 0.5, y: 1) : CGPoint(x: 1, y: 1)
        gradient.locations = stops.map { NSNumber(value: isUpright ? $0.y / metrics.height : $0.y) }
        gradient.colors = stops.map { color.withAlphaComponent(opacity * $0.strength).cgColor }
        CATransaction.commit()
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
