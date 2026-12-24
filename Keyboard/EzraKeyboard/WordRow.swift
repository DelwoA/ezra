import EzraFormatting
import UIKit

/// The middle of the bar: three places for words, always as wide as each other, with a thin line between them.
///
/// Nothing moves when the words change. Only the words that are new fade in. Undo and a dictation that waits take the
/// first place, and a message takes all three.
final class WordRow: UIView {
    var onTouchDown: (() -> Void)?
    var onWord: ((SuggestedWord) -> Void)?

    /// False in a field that wants no words. What the user can do then stands in the middle, alone.
    var hasPlaces = false { didSet { if hasPlaces != oldValue { update() } } }
    /// Nil until the first words are found, and where none fit, such as in the middle of a word.
    var suggestions: Suggestions? { didSet { if suggestions != oldValue { update() } } }
    /// Undo, or a dictation that waits. A message is none.
    var hasOffer = false { didSet { if hasOffer != oldValue { update() } } }
    /// Something else needs the whole middle.
    var isCovered = false { didSet { if isCovered != oldValue { update() } } }

    /// The offer or the message. Made and changed by the bar.
    private let accessory: UIButton
    private let places = [WordPlace("word-left"), WordPlace("word-best"), WordPlace("word-right")]
    private let lines = [UIView(), UIView()]
    /// While a finger is on a word. It must not change under the finger that is about to choose it.
    private var isHeld = false

    private static let lineInset: CGFloat = 13
    private var showsPlaces: Bool { hasPlaces && !isCovered }

    init(accessory: UIButton) {
        self.accessory = accessory
        super.init(frame: .zero)
        for place in places {
            place.onTouchDown { [weak self] in
                self?.isHeld = true
                self?.onTouchDown?()
            }
            place.addAction(
                UIAction { [weak self, weak place] _ in
                    guard let word = place?.word else { return }
                    self?.onWord?(word)
                }, for: .touchUpInside)
            place.addAction(
                UIAction { [weak self] _ in
                    self?.isHeld = false
                    self?.update()
                }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
            addSubview(place)
        }
        for line in lines {
            line.backgroundColor = Theme.wordLine
            line.isUserInteractionEnabled = false
            addSubview(line)
        }
        addSubview(accessory)
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let first = CGRect(x: 0, y: 0, width: bounds.width / CGFloat(places.count), height: bounds.height)
        for (index, place) in places.enumerated() {
            place.frame = first.offsetBy(dx: CGFloat(index) * first.width, dy: 0)
        }
        for (index, line) in lines.enumerated() {
            line.frame = CGRect(
                x: CGFloat(index + 1) * first.width - 0.5, y: Self.lineInset, width: 1,
                height: bounds.height - 2 * Self.lineInset)
        }
        // The offer fills its place. Alone, or as a message, it is as wide as its words.
        let isFirst = showsPlaces && hasOffer
        let space = isFirst ? first.insetBy(dx: 2, dy: 0) : bounds
        let width = isFirst ? space.width : min(accessory.intrinsicContentSize.width, space.width)
        // Not the frame, which means nothing while a finger makes the button smaller.
        accessory.bounds.size = CGSize(width: width, height: space.height)
        accessory.center = CGPoint(x: space.midX, y: space.midY)
    }

    private func update() {
        guard !isHeld else { return }
        // The offer has an edge of its own.
        lines[0].isHidden = !showsPlaces || hasOffer
        lines[1].isHidden = !showsPlaces
        let words = showsPlaces ? suggestions?.places(hasOffer: hasOffer) : nil
        for (index, place) in places.enumerated() {
            // Beside an offer, no word stands out.
            place.show(words?[index], isBest: index == 1 && !hasOffer)
        }
        setNeedsLayout()
    }
}

/// One word. All of its place reacts to a finger, however short the word is.
private final class WordPlace: UIControl {
    private(set) var word: SuggestedWord?
    private let fill = UIView()
    private let label = UILabel()

    /// Down to 11.5 points. A word that is still too long ends in "…".
    private static let smallestScale: CGFloat = 11.5 / 16

    init(_ identifier: String) {
        super.init(frame: .zero)
        fill.backgroundColor = Theme.tool
        fill.layer.cornerRadius = 10
        fill.isUserInteractionEnabled = false
        fill.isHidden = true
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = Self.smallestScale
        label.baselineAdjustment = .alignCenters
        for view in [fill, label] { addSubview(view) }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = identifier
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isHighlighted: Bool { didSet { fill.isHidden = !isHighlighted } }

    override func layoutSubviews() {
        super.layoutSubviews()
        fill.frame = bounds.insetBy(dx: 2, dy: 4)
        // No higher than the text, so that its picture stays small.
        let height = min(bounds.height, label.font.lineHeight.rounded(.up) + 4)
        label.frame = CGRect(
            x: 6, y: (bounds.midY - height / 2).rounded(), width: max(0, bounds.width - 12), height: height)
    }

    func show(_ newWord: SuggestedWord?, isBest: Bool) {
        isHidden = newWord == nil
        let isNew = newWord?.text != word?.text || newWord?.kind != word?.kind
        word = newWord
        guard let newWord else { return }
        label.font = .label(.systemFont(ofSize: 16, weight: isBest ? .semibold : .regular), max: 19)
        label.textColor = isBest ? Theme.text : Theme.secondaryText
        guard isNew else { return }
        if newWord.kind == .correction {
            label.attributedText = NSAttributedString(
                string: newWord.text,
                attributes: [
                    .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.correctionLine,
                ])
        } else {
            label.attributedText = nil
            label.text = newWord.kind == .typed(isKnown: false) ? "“\(newWord.text)”" : newWord.text
        }
        accessibilityLabel = newWord.text
        accessibilityHint =
            switch newWord.kind {
            case .word: String(localized: "Finishes the word you are typing")
            case .correction: String(localized: "Corrects the word you are typing")
            case .typed: String(localized: "Keeps the word as you typed it")
            case .next: String(localized: "Adds this word")
            }
        Motion.fadeIn(label)
    }
}
