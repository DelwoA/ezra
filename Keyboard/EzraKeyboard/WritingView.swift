import UIKit

/// The app writes the text of a recording. How far it is, the keyboard does not know, so the bars only say that it goes on.
/// It does not look like a button.
final class WritingView: UIView {
    /// The heights of a spoken sentence.
    private static let bars: [CGFloat] = [
        5, 9, 7, 13, 18, 11, 15, 20, 14, 9, 16, 19, 12, 17, 10, 14, 7, 11, 6, 4,
    ]
    private static let size = CGSize(width: 132, height: 20)
    private static let round: TimeInterval = 2.4
    /// Written already, in the picture that stands still.
    private static let stillCount = 11

    private let empty = WritingView.bars.map { _ in CALayer() }
    private let written = WritingView.bars.map { _ in CALayer() }
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .updatesFrequently
        accessibilityIdentifier = "writing"
        label.text = String(localized: "Writing what you said…")
        label.textColor = Theme.secondaryText
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        accessibilityLabel = label.text
        addSubview(label)
        for bar in empty + written {
            bar.cornerRadius = 1.5
            layer.addSublayer(bar)
        }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
        ]) { (view: WritingView, _) in view.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = label.font.lineHeight.rounded(.up)
        let top = bounds.midY - (Self.size.height + 5 + height) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let step = (Self.size.width - 3) / CGFloat(Self.bars.count - 1)
        for (index, barHeight) in Self.bars.enumerated() {
            let frame = CGRect(
                x: bounds.midX - Self.size.width / 2 + CGFloat(index) * step,
                y: top + (Self.size.height - barHeight) / 2, width: 3, height: barHeight)
            empty[index].frame = frame
            written[index].frame = frame
        }
        CATransaction.commit()
        label.frame = CGRect(x: 0, y: top + Self.size.height + 5, width: bounds.width, height: height)
    }

    /// iOS takes the animations away while the keyboard is not on screen. And nothing runs behind other cases.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        animate()
    }

    override var isHidden: Bool { didSet { if isHidden != oldValue { animate() } } }

    private func animate() {
        let start = CACurrentMediaTime()
        for (index, bar) in written.enumerated() {
            bar.removeAllAnimations()
            bar.opacity = Motion.isReduced && index < Self.stillCount ? 1 : 0
            guard window != nil, !isHidden, !Motion.isReduced else { continue }
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = [0, 1, 1, 0, 0]
            animation.keyTimes = [0, 0.08, 0.4, 0.62, 1]
            animation.duration = Self.round
            animation.repeatCount = .infinity
            animation.beginTime = start + Double(index) * 0.07
            bar.add(animation, forKey: nil)
        }
    }

    private func update() {
        label.font = .label(.systemFont(ofSize: 13, weight: .medium), max: 16)
        for bar in empty { bar.backgroundColor = Theme.barEmpty.resolvedColor(with: traitCollection).cgColor }
        for bar in written { bar.backgroundColor = Theme.accent.resolvedColor(with: traitCollection).cgColor }
        setNeedsLayout()
    }
}
