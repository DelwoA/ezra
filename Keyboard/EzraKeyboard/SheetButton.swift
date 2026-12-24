import UIKit

/// A button of the sheet that says that a dictation has stopped. It can be a disc with a symbol or fill the row with a word,
/// and changes from one to the other in its place.
///
/// The name below it belongs to it: a finger may land there too.
final class SheetButton: UIControl {
    enum Look: Equatable {
        /// The grey of the keyboard shows through.
        case quiet
        /// Orange. Only the one that brings the text has a light of its own.
        case main(glows: Bool)
        /// The opposite of the keyboard around it, for the answer that loses nothing.
        case bright
    }

    struct Face: Equatable {
        var look = Look.quiet
        /// In the middle, without a word.
        var symbol: String?
        var title: String?
        /// Symbols beside the title.
        var before: String?
        var after: String?
        var isDestructive = false
        /// Below the button.
        var name: String?
        let label: String
        var hint: String?
        let identifier: String
    }

    /// Asked when a finger lands. False lets the whole touch pass without an effect.
    var acceptsTouch: () -> Bool = { true }
    var face: Face {
        didSet {
            guard face != oldValue else { return }
            // Before the sheet is there, nobody has seen the old one.
            guard window != nil else { return update() }
            Motion.crossfade(fill.layer, 0.2)
            update()
            for part in [content, name] { Motion.fadeIn(part) }
        }
    }

    private let halo = UIView()
    private let fill = GradientView()
    private let edge = ShapeView()
    private let content = UIView()
    private let icon = UIImageView()
    private let title = UILabel()
    private let name = UILabel()

    private static let nameGap: CGFloat = 3

    init(_ face: Face) {
        self.face = face
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .button
        icon.contentMode = .center
        for label in [title, name] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.8
        }
        fill.gradient.locations = [0, 0.65]
        content.addSubview(icon)
        content.addSubview(title)
        for part in [halo, fill, edge, content, name] {
            part.isUserInteractionEnabled = false
            addSubview(part)
        }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
            UITraitLegibilityWeight.self,
        ]) { (view: SheetButton, _) in view.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Touches

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        acceptsTouch() && super.beginTracking(touch, with: event)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let nameHeight = name.isHidden ? 0 : name.bounds.height + Self.nameGap
        return bounds.inset(by: UIEdgeInsets(top: 0, left: 0, bottom: -nameHeight, right: 0)).contains(point)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            updateColors()
            Motion.press(self, isDown: isHighlighted, scale: bounds.width > 100 ? 0.97 : 0.92)
        }
    }

    // MARK: Moving

    /// Not `frame`, which means nothing while a finger makes the button smaller.
    func place(_ frame: CGRect) {
        bounds.size = frame.size
        center = CGPoint(x: frame.midX, y: frame.midY)
        layoutIfNeeded()
    }

    /// Starts as the check mark, and grows into its own place.
    /// - Parameter frame: the disc of the check mark, in the superview.
    func grow(from frame: CGRect) {
        guard !Motion.isReduced else { return }
        let own = CGRect(
            x: center.x - bounds.width / 2, y: center.y - bounds.height / 2, width: bounds.width,
            height: bounds.height)
        place(frame)
        // The light is drawn for the full size, and words come once there is room for them.
        for part in [halo, edge, content, name] { part.alpha = 0 }
        Motion.spring(0.34, bounce: 0.2) { self.place(own) }
        Motion.ease(0.2, after: 0.1) { [self] in
            for part in [halo, edge, content, name] { part.alpha = 1 }
        }
    }

    /// The symbol that stood here a moment ago makes room for the own one.
    func change(from symbol: String, size: CGFloat) {
        let old = UIImageView(image: .symbol(symbol, size: size, weight: .semibold))
        old.tintColor = icon.tintColor
        old.contentMode = .center
        old.frame = bounds
        addSubview(old)
        for part in [content, name] { part.alpha = 0 }
        Motion.ease(0.18) { [content, name] in
            old.alpha = 0
            for part in [content, name] { part.alpha = 1 }
        } completion: {
            old.removeFromSuperview()
        }
    }

    // MARK: Drawing

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = bounds.height / 2
        fill.frame = bounds
        fill.layer.cornerRadius = radius
        content.frame = bounds
        icon.frame = bounds
        title.frame = bounds.insetBy(dx: 10, dy: 0)
        // Names can be wider than their buttons, and stand below the middle of them.
        let size = name.intrinsicContentSize
        name.frame = CGRect(
            x: bounds.midX - size.width / 2, y: bounds.maxY + Self.nameGap, width: size.width,
            height: size.height)
        halo.frame = bounds
        // With a path, iOS does not have to look at the pixels to know the shape of the shadow.
        halo.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        edge.frame = bounds
        guard bounds.width > 0 else { return }
        edge.shape.path = UIBezierPath.topEdge(of: bounds, cornerRadius: radius, thickness: 1).cgPath
    }

    private func update() {
        icon.image = face.symbol.flatMap { .symbol($0, size: 18, weight: .semibold) }
        name.font = .label(.systemFont(ofSize: 12, weight: .medium), max: 13)
        name.text = face.name
        name.isHidden = face.name == nil
        updateColors()
        accessibilityLabel = face.label
        accessibilityHint = face.hint
        accessibilityIdentifier = face.identifier
        setNeedsLayout()
    }

    private func makeTitle(_ color: UIColor) -> NSAttributedString? {
        guard let text = face.title else { return nil }
        let font = UIFont.label(.systemFont(ofSize: 17, weight: .semibold), max: 20)
        let whole = NSMutableAttributedString()
        func add(_ symbol: String?, size: CGFloat) {
            guard
                let image = symbol.flatMap({
                    UIImage.symbol($0, size: size * font.pointSize / 17, weight: .semibold)
                })
            else { return }
            whole.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
        }
        add(face.before, size: 15)
        if face.before != nil { whole.append(NSAttributedString(string: "  ")) }
        whole.append(NSAttributedString(string: text))
        if face.after != nil { whole.append(NSAttributedString(string: "  ")) }
        add(face.after, size: 13)
        whole.addAttributes(
            [.font: font, .foregroundColor: color], range: NSRange(location: 0, length: whole.length))
        return whole
    }

    /// Layers do not follow light and dark mode by themselves.
    private func updateColors() {
        func color(_ color: UIColor) -> CGColor { color.resolvedColor(with: traitCollection).cgColor }
        let colors: Theme.Fill
        let ink: UIColor
        switch face.look {
        case .quiet:
            colors = Theme.Fill(isHighlighted ? Theme.sheetToolPressed : Theme.sheetTool)
            ink = face.isDestructive ? Theme.destructive : Theme.text
        case .main:
            colors = isHighlighted ? Theme.Fill(Theme.accentPressed) : Theme.accentLit
            ink = Theme.onAccent
        case .bright:
            colors = Theme.Fill(isHighlighted ? Theme.brightPressed : Theme.shiftOn)
            ink = Theme.onShift
        }
        icon.tintColor = ink
        title.attributedText = makeTitle(ink)
        name.textColor = Theme.secondaryText
        fill.gradient.colors = colors.colors(for: traitCollection)
        fill.layer.borderWidth = face.look == .quiet ? 0.75 : 0
        fill.layer.borderColor = color(Theme.sheetEdge)
        edge.shape.fillColor = color(Theme.accentEdge)
        let shadow: (color: UIColor, y: CGFloat, radius: CGFloat) =
            switch face.look {
            case .main: (Theme.mainShadow, 3, 5.5)
            case .bright, .quiet: (Theme.brightShadow, 2, 4)
            }
        halo.layer.shadowColor = color(shadow.color)
        halo.layer.shadowOpacity = 1
        halo.layer.shadowOffset = CGSize(width: 0, height: shadow.y)
        halo.layer.shadowRadius = shadow.radius
        switch face.look {
        case .quiet: (halo.isHidden, edge.isHidden) = (true, true)
        case .main(let glows): (halo.isHidden, edge.isHidden) = (!glows, false)
        case .bright: (halo.isHidden, edge.isHidden) = (false, true)
        }
    }
}

/// These are the layers of views, so that they move together with them.
private final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

private final class ShapeView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }
    var shape: CAShapeLayer { layer as! CAShapeLayer }
}
