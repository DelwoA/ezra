import EzraFormatting
import EzraIPC
import UIKit

/// One symbol for each group of emoji. A tap goes there, and a finger can also slide along: nine of them are narrower
/// than a finger, and each step is felt.
final class EmojiGroupBar: UIControl {
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    var onGroup: ((Int) -> Void)?

    /// The group on screen.
    private(set) var current = 0
    /// The one under the finger, while there is one.
    private var underFinger: Int?

    private let mark = UIView()
    private let icons: [UIImageView]
    private var elements: [KeyElement] = []

    private static let markHeight: CGFloat = 32

    init(groups: [EmojiGroup]) {
        icons = groups.map { UIImageView(image: .symbol($0.symbolName, size: 17, weight: .regular)) }
        super.init(frame: .zero)
        mark.backgroundColor = Theme.accentSoft
        mark.layer.cornerRadius = 10
        // The touches are for the whole bar.
        for view in [mark] + icons { view.isUserInteractionEnabled = false }
        for view in [mark] + icons { addSubview(view) }
        for icon in icons { icon.contentMode = .center }
        elements = groups.enumerated().map { index, group in
            let element = KeyElement(accessibilityContainer: self)
            element.accessibilityLabel = group.name
            element.accessibilityIdentifier = "emoji-group-\(group.rawValue)"
            element.activate = { [weak self] in
                self?.onTouchDown?(.functionKey)
                self?.onGroup?(index)
            }
            return element
        }
        accessibilityElements = elements
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func frame(of index: Int) -> CGRect {
        let width = bounds.width / CGFloat(icons.count)
        return CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
    }

    private var markFrame: CGRect {
        frame(of: current).insetBy(dx: 1, dy: max(0, (bounds.height - Self.markHeight) / 2))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, icon) in icons.enumerated() {
            icon.frame = frame(of: index)
            elements[index].accessibilityFrameInContainerSpace = icon.frame
        }
        mark.frame = markFrame
    }

    /// The emoji have scrolled to this group.
    func show(_ group: Int) {
        guard group != current else { return }
        current = group
        updateLook()
        if Motion.isReduced {
            mark.frame = markFrame
        } else {
            Motion.spring(0.3) { self.mark.frame = self.markFrame }
        }
    }

    private func updateLook() {
        for (index, icon) in icons.enumerated() {
            let isCurrent = index == current
            icon.tintColor = isCurrent ? Theme.accentText : Theme.mutedText
            elements[index].accessibilityTraits = isCurrent ? [.button, .selected] : .button
        }
    }

    // MARK: Touches

    private func group(under touch: UITouch) -> Int {
        let index = Int(touch.location(in: self).x / bounds.width * CGFloat(icons.count))
        return min(max(index, 0), icons.count - 1)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let group = group(under: touch)
        underFinger = group
        onTouchDown?(.functionKey)
        onGroup?(group)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let group = group(under: touch)
        guard group != underFinger else { return true }
        underFinger = group
        onFeel?(.menuItem)
        onGroup?(group)
        return true
    }
}

extension EmojiGroup {
    var name: String {
        switch self {
        case .smileys: String(localized: "Smileys")
        case .people: String(localized: "People")
        case .nature: String(localized: "Nature")
        case .food: String(localized: "Food")
        case .activity: String(localized: "Activity")
        case .travel: String(localized: "Travel")
        case .objects: String(localized: "Objects")
        case .symbols: String(localized: "Symbols")
        case .flags: String(localized: "Flags")
        }
    }

    fileprivate var symbolName: String {
        switch self {
        case .smileys: "face.smiling"
        case .people: "person"
        case .nature: "leaf"
        case .food: "cup.and.saucer"
        case .activity: "soccerball"
        case .travel: "car"
        case .objects: "lightbulb"
        case .symbols: "heart"
        case .flags: "flag"
        }
    }
}
