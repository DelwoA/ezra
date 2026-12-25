import EzraFormatting
import UIKit

/// Draws the emoji, and keeps none: each cell has its own picture, and drops it for the next one.
final class EmojiPainter {
    // A face is then 35 points wide, as on Apple's keyboard. With the phone on its side, the rows are lower.
    private static let uprightSize: CGFloat = 38
    private static let sizeOnItsSide: CGFloat = 32
    private let font: UIFont
    private let renderer: UIGraphicsImageRenderer

    init(isUpright: Bool) {
        font = .systemFont(ofSize: isUpright ? Self.uprightSize : Self.sizeOnItsSide)
        let format = UIGraphicsImageRendererFormat()
        // At three pixels for each point, a picture needs more than twice the memory and takes longer to draw. The
        // difference is hard to see at this size.
        format.scale = 2
        format.preferredRange = .standard
        let size = CGSize(
            width: Self.width(of: Self.sample, in: font).rounded(.up), height: font.lineHeight.rounded(.up))
        renderer = UIGraphicsImageRenderer(size: size, format: format)
    }

    func picture(of text: String, for traits: UITraitCollection) -> UIImage {
        let color = Theme.text.resolvedColor(with: traits)
        return renderer.image { _ in
            text.draw(at: .zero, withAttributes: [.font: font, .foregroundColor: color])
        }
    }

    // MARK: What iOS can draw

    private static let sample = "😀"
    private static let sampleFont = UIFont.systemFont(ofSize: 28)
    private static let sampleWidth = width(of: sample, in: sampleFont)

    /// Whether iOS has one picture for this text. It draws an unknown emoji as a box, and an unknown combination as its
    /// parts side by side. Neither is as wide as an emoji.
    static func canDraw(_ text: String) -> Bool { abs(width(of: text, in: sampleFont) - sampleWidth) < 0.5 }

    private static func width(of text: String, in font: UIFont) -> CGFloat {
        text.size(withAttributes: [.font: font]).width
    }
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

/// The name of a group, in the empty strip in front of it. Nobody sees it: VoiceOver reads it as a heading.
final class EmojiGroupName: UICollectionReusableView {
    static let name = "name"

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .header
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}
