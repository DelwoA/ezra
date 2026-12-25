import UIKit

/// A search field in the keyboard. At first it is a button that opens the search. After that it shows what the keys
/// write into an `OwnField`, with a cross at its end.
///
/// iOS gives the keys of a keyboard only to the app in front, so this is no `UITextField`.
final class SearchFieldView: UIControl {
    /// A finger landed on the field or its cross.
    var onTouchDown: (() -> Void)?
    var onOpen: (() -> Void)?
    var onCross: (() -> Void)?

    /// Whether the keys write into it.
    var isOpen = false {
        didSet { if isOpen != oldValue { update() } }
    }
    var text = "" {
        didSet { if text != oldValue { update() } }
    }
    /// The field itself, for VoiceOver.
    private(set) lazy var element = KeyElement(accessibilityContainer: self)

    private let name: String
    private let capsule = UIView()
    private let magnifier = UIImageView(image: .symbol("magnifyingglass", size: 17, weight: .regular))
    private let label = UILabel()
    private let caret = UIView()
    private let cross: ToolButton

    // What is drawn, with the sizes of Apple's keyboard. What reacts is as large as the view.
    private static let height: CGFloat = 40
    private static let edge: CGFloat = 2
    private static let sideEdge: CGFloat = 8.5
    /// From the left end of what is drawn.
    private static let magnifierMiddle: CGFloat = 21.7
    private static let textStart: CGFloat = 37.2
    /// From its right end to the middle of the cross.
    private static let crossMiddle: CGFloat = 18.3
    private static let crossWidth: CGFloat = 44
    private static let caretWidth: CGFloat = 2

    /// - Parameter name: what it searches. It stands in the empty field.
    init(name: String, identifier: String) {
        self.name = name
        cross = ToolButton(
            "xmark.circle.fill", label: "", identifier: "\(identifier)-cross", symbolSize: 17.5,
            color: Theme.fieldCross)
        super.init(frame: .zero)
        // One row. Longer text would push the cross out.
        maximumContentSizeCategory = .extraExtraLarge
        capsule.isUserInteractionEnabled = false
        magnifier.tintColor = Theme.mutedText
        magnifier.contentMode = .center
        label.font = .label(.systemFont(ofSize: 17), max: 20)
        label.adjustsFontForContentSizeCategory = true
        // The end is what the user has just typed.
        label.lineBreakMode = .byTruncatingHead
        caret.backgroundColor = Theme.accent
        caret.layer.cornerRadius = Self.caretWidth / 2
        for view in [magnifier, label, caret] { view.isUserInteractionEnabled = false }
        for view in [capsule, magnifier, label, caret, cross] { addSubview(view) }

        addAction(
            UIAction { [weak self] _ in if self?.isOpen == false { self?.onTouchDown?() } }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.open() }, for: .touchUpInside)
        cross.onTouchDown { [weak self] in self?.onTouchDown?() }
        cross.addAction(UIAction { [weak self] _ in self?.onCross?() }, for: .touchUpInside)

        element.accessibilityLabel = name
        element.accessibilityIdentifier = identifier
        element.accessibilityTraits = .searchField
        element.activate = { [weak self] in
            guard self?.isOpen == false else { return }
            self?.onTouchDown?()
            self?.open()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: SearchFieldView, _) in view.setNeedsLayout()
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func open() { if !isOpen { onOpen?() } }

    private func update() {
        label.text = text.isEmpty ? name : text
        label.textColor = text.isEmpty ? Theme.mutedText : Theme.text
        capsule.backgroundColor = isHighlighted && !isOpen ? Theme.toolPressed : Theme.tool
        caret.isHidden = !isOpen
        cross.isHidden = !isOpen
        cross.accessibilityLabel =
            text.isEmpty ? String(localized: "Close the search") : String(localized: "Clear the search")
        element.accessibilityValue = text
        element.accessibilityHint = isOpen ? nil : String(localized: "Shows the letters, which write in here")
        accessibilityElements = isOpen ? [element, cross] : [element]
        setNeedsLayout()
        if isOpen { blink() } else { caret.layer.removeAllAnimations() }
    }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { update() } } }

    /// Starts again with each letter, so the caret is there while somebody types.
    private func blink() {
        guard !Motion.isReduced else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        blink.duration = 1.1
        blink.repeatCount = .infinity
        // iOS ends it when the keyboard goes, and the search ends then too.
        caret.layer.add(blink, forKey: "blink")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = min(Self.height, bounds.height - 2 * Self.edge)
        let shape = CGRect(
            x: Self.sideEdge, y: (bounds.height - height) / 2,
            width: max(0, bounds.width - 2 * Self.sideEdge),
            height: height)
        capsule.frame = shape
        capsule.layer.cornerRadius = height / 2
        magnifier.frame = CGRect(x: shape.minX, y: 0, width: 2 * Self.magnifierMiddle, height: bounds.height)
        // Not its frame: under a finger the cross is a little smaller at this moment, and would then stay too large.
        cross.bounds.size = CGSize(width: Self.crossWidth, height: bounds.height)
        cross.center = CGPoint(x: shape.maxX - Self.crossMiddle, y: bounds.height / 2)
        cross.use(height: bounds.height)

        let left = shape.minX + Self.textStart
        let end = isOpen ? cross.center.x - Self.crossWidth / 2 : bounds.width
        let right = min(end, shape.maxX - Self.crossMiddle)
        label.frame = CGRect(
            x: left, y: 0, width: max(0, right - left - Self.caretWidth), height: bounds.height)
        // A label ends before a space at its end, and the caret has to move with it.
        let written = (text as NSString).size(withAttributes: [.font: label.font as Any]).width
        let line = label.font.lineHeight
        caret.frame = CGRect(
            x: left + min(written, label.frame.width), y: (bounds.height - line) / 2, width: Self.caretWidth,
            height: line)
        element.accessibilityFrameInContainerSpace = CGRect(
            x: 0, y: 0, width: end, height: bounds.height)
    }
}
