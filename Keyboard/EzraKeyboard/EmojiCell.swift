import EzraFormatting
import UIKit

/// Draws the emoji.
final class EmojiPainter {
    private static let font = UIFont.systemFont(ofSize: 28)
    private static let size = width(of: "😀")
    private let renderer: UIGraphicsImageRenderer

    init() {
        let format = UIGraphicsImageRendererFormat()
        // iOS keeps every emoji it has drawn, also after the panel has closed. At two pixels for each point, it takes
        // its picture of 64 pixels and not the one of 96, which needs twice the memory and more than three times as
        // long. The difference is hard to see at this size.
        format.scale = 2
        format.preferredRange = .standard
        let size = CGSize(width: Self.size.rounded(.up), height: Self.font.lineHeight.rounded(.up))
        renderer = UIGraphicsImageRenderer(size: size, format: format)
    }

    func picture(of text: String, for traits: UITraitCollection) -> UIImage {
        let color = Theme.text.resolvedColor(with: traits)
        return renderer.image { _ in
            text.draw(at: .zero, withAttributes: [.font: Self.font, .foregroundColor: color])
        }
    }

    /// Whether iOS has one picture for this text. It draws an unknown emoji as a box, and an unknown combination as its
    /// parts side by side. Neither is as wide as an emoji.
    static func canDraw(_ text: String) -> Bool { abs(width(of: text) - size) < 0.5 }

    private static func width(of text: String) -> CGFloat { text.size(withAttributes: [.font: font]).width }
}

final class EmojiCell: UICollectionViewCell {
    static let name = "emoji"

    private(set) var emoji: Emoji?
    private let picture = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10
        picture.contentMode = .center
        picture.frame = contentView.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(picture)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The new picture replaces the last one, which a cell keeps while it waits to be used again.
    func show(_ emoji: Emoji, as text: String, picture image: UIImage) {
        self.emoji = emoji
        picture.image = image
        accessibilityAttributedLabel = .spokenCharacter(text)
    }

    private static let pressedScale: CGFloat = 1.16

    /// The emoji grows at once under the finger, and letting go has the bounce.
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            for layer in [contentView.layer, picture.layer] { layer.removeAllAnimations() }
            contentView.backgroundColor = isHighlighted ? Theme.tool : .clear
            let isLarge = isHighlighted && !Motion.isReduced
            picture.transform =
                isLarge ? CGAffineTransform(scaleX: Self.pressedScale, y: Self.pressedScale) : .identity
            if !isHighlighted { showRelease() }
        }
    }

    /// Both start from the pressed look, which iOS never drew if the tap was a quick one.
    private func showRelease() {
        let light = Theme.tool.resolvedColor(with: traitCollection)
        let fade = CABasicAnimation(keyPath: "backgroundColor")
        fade.fromValue = light.cgColor
        fade.toValue = light.withAlphaComponent(0).cgColor
        fade.duration = 0.2
        contentView.layer.add(fade, forKey: nil)
        guard !Motion.isReduced else { return }
        let bounce = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.35)
        bounce.keyPath = "transform.scale"
        bounce.fromValue = Self.pressedScale
        bounce.toValue = 1
        bounce.duration = bounce.settlingDuration
        picture.layer.add(bounce, forKey: nil)
    }
}

final class EmojiGroupTitle: UICollectionReusableView {
    static let name = "title"

    private static let above: CGFloat = 7
    private static let below: CGFloat = 2
    private static var font: UIFont { .label(.systemFont(ofSize: 11.5, weight: .semibold), max: 16) }
    static var height: CGFloat { (above + font.lineHeight + below).rounded(.up) }

    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Self.font
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.mutedText
        label.accessibilityTraits = .header
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(
            x: 11, y: Self.above, width: bounds.width - 22,
            height: max(0, bounds.height - Self.above - Self.below))
    }

    func show(_ name: String) { label.text = name }
}
