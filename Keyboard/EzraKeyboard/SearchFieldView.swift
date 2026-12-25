import EzraFormatting
import UIKit

/// A search field in the keyboard. At first it is a button that opens the search. After that it shows what the keys
/// write, with a cross at its end.
final class SearchFieldView: UIControl {
    /// A finger landed on the closed field or on the cross. In the open field, iOS decides what touches do.
    var onTouchDown: (() -> Void)?
    var onOpen: (() -> Void)?
    var onCross: (() -> Void)?
    /// The text may have changed.
    var onChange: (() -> Void)?

    /// Whether the keys write into it. Closing it leaves nothing of the text.
    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            if isOpen { content.open() } else { content.close() }
            update()
        }
    }
    /// The text and its cursor.
    let content: any SearchText
    /// The field itself, for VoiceOver.
    var firstElement: NSObject { isOpen ? textField ?? element : element }

    /// Nil without Full Access.
    private let textField: SearchTextField?
    /// The field while it is a button, and always without Full Access.
    private lazy var element = KeyElement(accessibilityContainer: self)
    private let capsule = UIView()
    private let magnifier = UIImageView(image: .symbol("magnifyingglass", size: 17, weight: .regular))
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

    /// - Parameters:
    ///   - name: what it searches. It stands in the empty field.
    ///   - canHaveFocus: false without Full Access. See `SearchTextField`.
    init(name: String, identifier: String, canHaveFocus: Bool) {
        let start = Self.textStart
        textField =
            canHaveFocus ? SearchTextField(name: name, identifier: identifier, textStart: start) : nil
        content = textField ?? DrawnSearchText(name: name, textStart: start)
        cross = ToolButton(
            "xmark.circle.fill", label: "", identifier: "\(identifier)-cross", symbolSize: 17.5,
            color: Theme.fieldCross)
        super.init(frame: .zero)
        // One row. Longer text would push the cross out.
        maximumContentSizeCategory = .extraExtraLarge
        capsule.isUserInteractionEnabled = false
        magnifier.tintColor = Theme.mutedText
        magnifier.contentMode = .center
        magnifier.isUserInteractionEnabled = false
        for view in [capsule, magnifier, content, cross] as [UIView] { addSubview(view) }

        addAction(
            UIAction { [weak self] _ in if self?.isOpen == false { self?.onTouchDown?() } }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.open() }, for: .touchUpInside)
        cross.onTouchDown { [weak self] in self?.onTouchDown?() }
        cross.addAction(UIAction { [weak self] _ in self?.onCross?() }, for: .touchUpInside)
        content.onChange = { [weak self] in
            self?.update()
            self?.onChange?()
        }

        element.accessibilityLabel = name
        element.accessibilityIdentifier = identifier
        element.accessibilityTraits = .searchField
        element.activate = { [weak self] in
            guard self?.isOpen == false else { return }
            self?.onTouchDown?()
            self?.open()
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func open() { if !isOpen { onOpen?() } }

    private func update() {
        capsule.backgroundColor = isHighlighted && !isOpen ? Theme.toolPressed : Theme.tool
        cross.isHidden = !isOpen
        cross.accessibilityLabel =
            content.written.isEmpty
            ? String(localized: "Close the search") : String(localized: "Clear the search")
        element.accessibilityValue = content.written
        element.accessibilityHint = isOpen ? nil : String(localized: "Shows the letters, which write in here")
        accessibilityElements = isOpen ? [firstElement, cross] : [firstElement]
        setNeedsLayout()
    }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { update() } } }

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

        let end = isOpen ? cross.center.x - Self.crossWidth / 2 : bounds.width
        let right = min(end, shape.maxX - Self.crossMiddle)
        content.frame = CGRect(x: shape.minX, y: 0, width: max(0, right - shape.minX), height: bounds.height)
        element.accessibilityFrameInContainerSpace = CGRect(
            x: 0, y: 0, width: end, height: bounds.height)
    }
}
