import EzraFormatting
import UIKit

/// The one deep grey behind everything. In the middle it covers what iOS draws around a keyboard, because that is glass:
/// the page of the app in front would shine through between the keys and behind the words. At the edges it has iOS's own
/// grey and ends at nothing, so there is no edge between the two. This works only in the colours that iOS draws in, light
/// or dark, which are those of the app in front. So the keyboard has no choice of its own.
///
/// Upright, the GPU draws a gradient, so this needs no memory for a picture. With the phone on its side it stretches two
/// small ones.
final class SurfaceView: UIView {
    /// - `at`: points from the top.
    /// - `depth`: from iOS's grey, 0, to the keyboard's own, 1.
    /// - `cover`: how much of what lies behind is gone.
    private typealias Stop = (at: Double, depth: Double, cover: Double)

    private static let upright: [Stop] = [
        (0, 0, 0), (6, 0.05, 0.5), (14, 0.15, 1), (26, 0.43, 1), (50, 0.83, 1), (153, 1, 1), (200, 0.58, 1),
        (216, 0.33, 1), (232, 0.15, 1), (248, 0.07, 1), (264, 0, 0),
    ]
    /// The upper corners of iOS's grey are round on an iPhone 12 Pro Max, by 26 points. Outside them is the app in front.
    private static let corner: CGFloat = 27

    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }
    /// For the phone on its side. Made when they are first needed, and kept: turning back and forth makes no new ones.
    /// The lower one has iOS's own grey everywhere, the upper one the keyboard's own in its middle.
    private let evenPicture = UIImageView()
    private let picture = UIImageView()
    private var metrics = KeyboardMetrics.upright

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.corner
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        gradient.locations = Self.upright.map { NSNumber(value: $0.at / KeyboardMetrics.upright.height) }
        for view in [evenPicture, picture] {
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SurfaceView, _) in
            view.evenPicture.image = nil
            view.picture.image = nil
            view.update()
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        update()
    }

    /// With the phone on its side, the deeper grey is the ground that the keys stand on. Without keys it would be a
    /// cloud around the waveform. What lies behind stays covered.
    func setEven(_ isEven: Bool) { picture.alpha = isEven ? 0 : 1 }

    private func update() {
        let isUpright = metrics == .upright
        let edge = Theme.strip.resolvedColor(with: traitCollection)
        let middle = Theme.graphite.resolvedColor(with: traitCollection)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors =
            isUpright
            ? Self.upright.map {
                edge.mixed(with: middle, share: $0.depth).withAlphaComponent($0.cover).cgColor
            } : nil
        evenPicture.isHidden = isUpright
        picture.isHidden = isUpright
        if !isUpright, picture.image == nil {
            evenPicture.image = makePicture(edge: edge, middle: edge)
            picture.image = makePicture(edge: edge, middle: middle)
        }
        CATransaction.commit()
    }

    private func makePicture(edge: UIColor, middle: UIColor) -> UIImage? {
        SideSurface.picture(edge: edge.components, middle: middle.components).map {
            // One pixel is one point, and the only column and the only row between the edges are stretched.
            UIImage(cgImage: $0).resizableImage(
                withCapInsets: UIEdgeInsets(
                    top: CGFloat(SideSurface.top), left: CGFloat(SideSurface.side),
                    bottom: CGFloat(SideSurface.bottom), right: CGFloat(SideSurface.side)),
                resizingMode: .stretch)
        }
    }
}

/// For colours that no longer change.
extension UIColor {
    fileprivate var components: SideSurface.Color {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return (red, green, blue)
    }

    fileprivate func mixed(with other: UIColor, share: CGFloat) -> UIColor {
        let (mine, its) = (components, other.components)
        return UIColor(
            red: mine.red + (its.red - mine.red) * share,
            green: mine.green + (its.green - mine.green) * share,
            blue: mine.blue + (its.blue - mine.blue) * share, alpha: 1)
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
