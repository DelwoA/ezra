import EzraFormatting
import EzraIPC
import UIKit

/// One symbol for each page of the emoji. A tap goes there, and a finger can also slide along: nine of them are narrower
/// than a finger, and each step is felt.
final class EmojiGroupBar: UIControl {
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    var onPage: ((Int) -> Void)?

    /// How far the symbols are above the middle.
    var lift: CGFloat = 0 { didSet { if lift != oldValue { setNeedsLayout() } } }

    /// The page on screen.
    private var current = 0
    /// The one under the finger, while there is one.
    private var underFinger: Int?

    private let mark = UIView()
    private let pages: [EmojiPage]
    private let icons: [UIImageView]
    private var elements: [KeyElement] = []

    private static let markSize: CGFloat = 30
    private static let symbolSize: CGFloat = 16.5
    /// With the largest text size. It still fits in the mark.
    private static let largestSymbol: CGFloat = 20

    init(pages: [EmojiPage]) {
        self.pages = pages
        icons = pages.map { _ in UIImageView() }
        super.init(frame: .zero)
        mark.backgroundColor = Theme.groupMark
        mark.layer.cornerRadius = Self.markSize / 2
        // The touches are for the whole bar.
        for view in [mark] + icons { view.isUserInteractionEnabled = false }
        for view in [mark] + icons { addSubview(view) }
        for icon in icons {
            icon.contentMode = .center
            icon.tintColor = Theme.flatText
        }
        elements = pages.enumerated().map { index, page in
            let element = KeyElement(accessibilityContainer: self)
            element.accessibilityLabel = page.name
            element.accessibilityIdentifier = "emoji-group-\(page.identifier)"
            element.activate = { [weak self] in
                self?.onTouchDown?(.functionKey)
                self?.onPage?(index)
            }
            return element
        }
        accessibilityElements = elements
        drawSymbols()
        markCurrent()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: EmojiGroupBar, _) in view.drawSymbols()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func frame(of index: Int) -> CGRect {
        let width = bounds.width / CGFloat(icons.count)
        return CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
    }

    private var markFrame: CGRect {
        let place = frame(of: current)
        return CGRect(
            x: place.midX - Self.markSize / 2, y: place.midY - lift - Self.markSize / 2, width: Self.markSize,
            height: Self.markSize)
    }

    private func drawSymbols() {
        let size = UIFont.keyboard(Self.symbolSize, max: Self.largestSymbol, for: traitCollection).pointSize
        let weight: UIImage.SymbolWeight = traitCollection.legibilityWeight == .bold ? .semibold : .regular
        for (page, icon) in zip(pages, icons) { icon.image = page.symbol(size: size, weight: weight) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, icon) in icons.enumerated() {
            let place = frame(of: index)
            icon.frame = place.offsetBy(dx: 0, dy: -lift)
            elements[index].accessibilityFrameInContainerSpace = place
        }
        mark.frame = markFrame
    }

    /// The emoji have scrolled to this page.
    func show(_ page: Int) {
        guard page != current else { return }
        current = page
        markCurrent()
        if Motion.isReduced || window == nil {
            mark.frame = markFrame
        } else {
            Motion.spring(0.3) { self.mark.frame = self.markFrame }
        }
    }

    private func markCurrent() {
        for (index, element) in elements.enumerated() {
            element.accessibilityTraits = index == current ? [.button, .selected] : .button
        }
    }

    // MARK: Touches

    private func page(under touch: UITouch) -> Int {
        let index = Int(touch.location(in: self).x / bounds.width * CGFloat(icons.count))
        return min(max(index, 0), icons.count - 1)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let page = page(under: touch)
        underFinger = page
        onTouchDown?(.functionKey)
        onPage?(page)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let page = page(under: touch)
        guard page != underFinger else { return true }
        underFinger = page
        onFeel?(.menuItem)
        onPage?(page)
        return true
    }
}

extension EmojiPage {
    var name: String {
        switch self {
        case .frequent: String(localized: "Frequently used")
        case .group(.smileys): String(localized: "Smileys and People")
        case .group(.nature): String(localized: "Animals and Nature")
        case .group(.food): String(localized: "Food")
        case .group(.activity): String(localized: "Activity")
        case .group(.travel): String(localized: "Travel")
        case .group(.objects): String(localized: "Objects")
        case .group(.symbols): String(localized: "Symbols")
        case .group(.flags): String(localized: "Flags")
        }
    }

    fileprivate var identifier: String {
        switch self {
        case .frequent: "frequent"
        case .group(let group): group.rawValue
        }
    }

    /// Solid, in one colour.
    fileprivate func symbol(size: CGFloat, weight: UIImage.SymbolWeight) -> UIImage? {
        let name =
            switch self {
            case .frequent: "clock.fill"
            // iOS has no symbol for it that an app may use.
            case .group(.smileys): String?.none
            case .group(.nature): "dog.fill"
            case .group(.food): "carrot.fill"
            case .group(.activity): "soccerball"
            case .group(.travel): "car.fill"
            case .group(.objects): "lightbulb.fill"
            case .group(.symbols): "heart.fill"
            case .group(.flags): "flag.fill"
            }
        return name.map { .symbol($0, size: size, weight: weight) } ?? .face(diameter: size)
    }
}

extension UIImage {
    fileprivate static func face(diameter: CGFloat) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath.face(
                center: CGPoint(x: diameter / 2, y: diameter / 2), diameter: diameter, isSolid: true
            ).fill()
        }.withRenderingMode(.alwaysTemplate)
    }
}
