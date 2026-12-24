import UIKit

/// The microphone, the check mark and the X: a disc that is lit from above, and gets smaller under a finger.
///
/// Everything but the symbol is made of layers, which need no memory for a picture.
final class RoundButton: UIControl {
    enum Look {
        /// Orange, with a light of its own.
        case main
        /// The grey of the keyboard shows through.
        case quiet
    }

    var look: Look { didSet { if look != oldValue { update() } } }
    var symbol: String { didSet { if symbol != oldValue { updateSymbol() } } }
    var color: UIColor { didSet { if color != oldValue { icon.tintColor = color } } }
    /// Asked when a finger lands. False lets the whole touch pass without an effect.
    var acceptsTouch: () -> Bool = { true }
    /// A green dot at the top right.
    var hasDot = false { didSet { dot.isHidden = !hasDot } }
    /// A spinner in place of the symbol.
    var isWorking = false { didSet { if isWorking != oldValue { updateSpinner() } } }

    private let diameter: CGFloat
    private let symbolSize: CGFloat
    /// How far the ring around the disc goes. None for a button without one.
    private let ring: CGFloat
    private let halo = CALayer()
    private let disc = CAGradientLayer()
    private let edge = CAShapeLayer()
    private let dot = CALayer()
    private let icon = UIImageView()
    /// Made when it is needed first.
    private var spinner: UIActivityIndicatorView?

    /// - Parameter glow: how far the light around an orange button reaches.
    init(
        _ look: Look, symbol: String, symbolSize: CGFloat, color: UIColor, diameter: CGFloat,
        ring: CGFloat = 0, glow: CGFloat = 0
    ) {
        self.look = look
        self.symbol = symbol
        self.symbolSize = symbolSize
        self.color = color
        self.diameter = diameter
        self.ring = ring
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .button

        halo.shadowOffset = CGSize(width: 0, height: 3)
        halo.shadowRadius = glow
        for part in [halo, disc, edge] { layer.addSublayer(part) }
        icon.tintColor = color
        icon.contentMode = .center
        addSubview(icon)
        dot.isHidden = true
        layer.addSublayer(dot)

        updateSymbol()
        update()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: RoundButton, _) in view.update() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        acceptsTouch() && super.beginTracking(touch, with: event)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            update()
            Motion.press(self, isDown: isHighlighted)
        }
    }

    override var isEnabled: Bool {
        didSet {
            if isEnabled {
                accessibilityTraits.remove(.notEnabled)
            } else {
                accessibilityTraits.insert(.notEnabled)
            }
        }
    }

    /// The disc, in this view.
    var circle: CGRect {
        CGRect(
            x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
    }

    /// Starts where another button is, and moves to its own place.
    /// - Parameter frame: the disc of the other one, in the given view.
    func morph(from frame: CGRect, in view: UIView) {
        guard let superview, !Motion.isReduced, frame.height > 0 else { return }
        layoutIfNeeded()
        transform = .identity
        let start = superview.convert(frame, from: view)
        let own = convert(circle, to: superview)
        let scale = start.height / diameter
        transform = CGAffineTransform(translationX: start.midX - own.midX, y: start.midY - own.midY)
            .scaledBy(x: scale, y: scale)
        Motion.spring(0.34, bounce: 0.2) { self.transform = .identity }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let circle = circle
        halo.frame = circle.insetBy(dx: -ring, dy: -ring)
        halo.cornerRadius = halo.bounds.width / 2
        // With a path, iOS does not have to look at the pixels to know the shape of the shadow.
        halo.shadowPath = UIBezierPath(ovalIn: halo.bounds.insetBy(dx: ring, dy: ring)).cgPath
        disc.frame = circle
        disc.cornerRadius = diameter / 2
        edge.path = UIBezierPath.topEdge(of: circle, cornerRadius: diameter / 2, thickness: 1).cgPath
        dot.frame = CGRect(x: circle.maxX - 12, y: circle.minY - 1, width: 13, height: 13)
        dot.cornerRadius = 6.5
        CATransaction.commit()
        icon.frame = bounds
        spinner?.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private func updateSymbol() {
        icon.image = .symbol(symbol, size: symbolSize, weight: .semibold)
    }

    private func updateSpinner() {
        icon.isHidden = isWorking
        guard isWorking else {
            spinner?.stopAnimating()
            return
        }
        let spinner = spinner ?? UIActivityIndicatorView(style: .medium)
        if self.spinner == nil {
            self.spinner = spinner
            addSubview(spinner)
            setNeedsLayout()
        }
        spinner.color = Theme.accent
        spinner.startAnimating()
    }

    /// Layers do not follow light and dark mode by themselves.
    private func update() {
        let isMain = look == .main
        func color(_ color: UIColor) -> CGColor { color.resolvedColor(with: traitCollection).cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        halo.isHidden = !isMain
        halo.backgroundColor = color(Theme.accentRing)
        halo.shadowColor = color(Theme.accentGlow)
        halo.shadowOpacity = 0.4
        edge.isHidden = !isMain
        edge.fillColor = color(Theme.accentEdge)
        let fill: Theme.Fill =
            switch (look, isHighlighted) {
            case (.main, false): Theme.accentLit
            case (.main, true): Theme.Fill(Theme.accentPressed)
            case (.quiet, false): Theme.Fill(Theme.tool)
            case (.quiet, true): Theme.Fill(Theme.toolPressed)
            }
        disc.colors = fill.colors(for: traitCollection)
        disc.locations = [0, 0.65]
        disc.borderWidth = isMain ? 0 : 0.75
        disc.borderColor = color(Theme.toolEdge)
        dot.backgroundColor = color(Theme.success)
        dot.borderWidth = 2
        dot.borderColor = color(Theme.strip)
        CATransaction.commit()
    }
}
