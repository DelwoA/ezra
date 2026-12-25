import EzraFormatting
import UIKit

/// The middle of the bar: three places for words, always as wide as each other, with a thin line between them.
///
/// Nothing moves when the words change. Only the words that are new fade in. Undo and a text that waits take the first
/// place. A recording that waits takes more, and leaves the words what is left. A message takes all three. An emoji for
/// the word at the cursor takes the last place, and nothing else.
final class WordRow: UIView {
    var onTouchDown: (() -> Void)?
    var onWord: ((SuggestedWord) -> Void)?
    var onEmoji: ((SuggestedEmoji) -> Void)?

    /// False in a field that wants no words. What the user can do then stands in the middle, alone.
    var hasPlaces = false { didSet { if hasPlaces != oldValue { update() } } }
    /// Nil until the first words are found, and where none fit, such as in the middle of a word.
    var suggestions: Suggestions? { didSet { if suggestions != oldValue { update() } } }
    enum Offer {
        /// In the first place.
        case short
        /// As wide as its words.
        case wide
    }

    /// Undo, or a dictation that waits. A message is none.
    var offer: Offer? { didSet { if offer != oldValue { update() } } }
    /// Something else needs the whole middle.
    var isCovered = false { didSet { if isCovered != oldValue { update() } } }

    /// The offer or the message. Made and changed by the bar.
    private let accessory: UIButton
    private let places = [WordPlace("word-left"), WordPlace("word-best"), WordPlace("word-right")]
    /// Both in the last place.
    private let emojiPlaces = [EmojiPlace("emoji-suggestion"), EmojiPlace("emoji-suggestion-second")]
    private let lines = [UIView(), UIView()]
    /// While a finger is on a word or an emoji. It must not change under the finger that is about to choose it.
    private var isHeld = false

    private static let lineInset: CGFloat = 13
    private var showsPlaces: Bool { hasPlaces && !isCovered }
    /// Beside a wide offer there is not always room for both words. The second one goes first.
    private var hasRoomForSecond = true { didSet { if hasRoomForSecond != oldValue { update() } } }
    private var mostEmoji = 1 { didSet { if mostEmoji != oldValue { update() } } }

    init(accessory: UIButton) {
        self.accessory = accessory
        super.init(frame: .zero)
        for place in places {
            add(place) { [weak self, weak place] in
                guard let word = place?.word else { return }
                self?.onWord?(word)
            }
        }
        for place in emojiPlaces {
            add(place) { [weak self, weak place] in
                guard let emoji = place?.emoji else { return }
                self?.onEmoji?(emoji)
            }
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

    private func add(_ place: BarPlace, onTap: @escaping () -> Void) {
        place.onTouchDown { [weak self] in
            self?.isHeld = true
            self?.onTouchDown?()
        }
        place.addAction(UIAction { _ in onTap() }, for: .touchUpInside)
        place.addAction(
            UIAction { [weak self] _ in
                self?.isHeld = false
                self?.update()
            }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addSubview(place)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var first = CGRect(x: 0, y: 0, width: bounds.width / CGFloat(places.count), height: bounds.height)
        var wordWidth = first.width
        var hasRoom = true
        if showsPlaces, offer == .wide {
            let wide = WideOffer(wanted: accessory.intrinsicContentSize.width + 4, in: bounds.width)
            first.size.width = wide.width
            wordWidth = (bounds.width - wide.width) / CGFloat(wide.wordCount)
            hasRoom = wide.wordCount > 1
        }
        places[0].frame = first
        for (index, place) in places.dropFirst().enumerated() {
            place.frame = CGRect(
                x: first.maxX + CGFloat(index) * wordWidth, y: 0, width: wordWidth, height: bounds.height)
        }
        for (line, place) in zip(lines, places.dropFirst()) {
            line.frame = CGRect(
                x: place.frame.minX - 0.5, y: Self.lineInset, width: 1,
                height: bounds.height - 2 * Self.lineInset)
        }
        hasRoomForSecond = hasRoom
        mostEmoji = SuggestedEmoji.count(in: wordWidth)
        let shownEmoji = emojiPlaces.filter { !$0.isHidden }
        for (index, place) in shownEmoji.enumerated() {
            let width = wordWidth / CGFloat(shownEmoji.count)
            place.frame = CGRect(
                x: places[2].frame.minX + CGFloat(index) * width, y: 0, width: width, height: bounds.height)
        }
        // The offer fills its place. Alone, or as a message, it is as wide as its words.
        let isFirst = showsPlaces && offer != nil
        let space = isFirst ? first.insetBy(dx: 2, dy: 0) : bounds
        let width = isFirst ? space.width : min(accessory.intrinsicContentSize.width, space.width)
        // Not the frame, which means nothing while a finger makes the button smaller.
        accessory.bounds.size = CGSize(width: width, height: space.height)
        accessory.center = CGPoint(x: space.midX, y: space.midY)
    }

    private func update() {
        guard !isHeld else { return }
        // The offer has an edge of its own.
        lines[0].isHidden = !showsPlaces || offer != nil
        lines[1].isHidden = !showsPlaces || !hasRoomForSecond
        let words = showsPlaces ? suggestions?.places(hasOffer: offer != nil) : nil
        for (index, place) in places.enumerated() {
            // Beside an offer, no word stands out.
            place.show(
                index == 2 && !hasRoomForSecond ? nil : words?[index], isBest: index == 1 && offer == nil)
        }
        let emoji = showsPlaces && hasRoomForSecond ? suggestions?.emoji.prefix(mostEmoji) ?? [] : []
        for (index, place) in emojiPlaces.enumerated() {
            place.show(index < emoji.count ? emoji[index] : nil)
        }
        setNeedsLayout()
    }
}

/// A word or an emoji. All of its place reacts to a finger, however short the word is.
private class BarPlace: UIControl {
    private let fill = UIView()
    let label = UILabel()

    init(_ identifier: String) {
        super.init(frame: .zero)
        fill.backgroundColor = Theme.tool
        fill.layer.cornerRadius = 10
        fill.isUserInteractionEnabled = false
        fill.isHidden = true
        label.textAlignment = .center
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
}

private final class WordPlace: BarPlace {
    private(set) var word: SuggestedWord?

    /// Down to 11.5 points. A word that is still too long ends in "…".
    private static let smallestScale: CGFloat = 11.5 / 16

    override init(_ identifier: String) {
        super.init(identifier)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = Self.smallestScale
        label.baselineAdjustment = .alignCenters
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ newWord: SuggestedWord?, isBest: Bool) {
        isHidden = newWord == nil
        let isNew = newWord?.text != word?.text || newWord?.kind != word?.kind
        word = newWord
        guard let newWord else { return }
        label.font = .label(.systemFont(ofSize: 16, weight: isBest ? .semibold : .regular), max: 19)
        label.textColor = isBest ? Theme.text : Theme.secondaryText
        guard isNew else { return }
        let isPhrase = newWord.text.contains(" ")
        if newWord.kind == .correction {
            label.attributedText = NSAttributedString(
                string: newWord.text,
                attributes: [
                    .underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.correctionLine,
                ])
        } else {
            label.attributedText = nil
            // Of a phrase, the beginning and the end say more than the middle.
            label.lineBreakMode = isPhrase ? .byTruncatingMiddle : .byTruncatingTail
            label.text = newWord.kind == .typed(isKnown: false) ? "“\(newWord.text)”" : newWord.text
        }
        accessibilityLabel = newWord.text
        accessibilityHint =
            switch newWord.kind {
            case .word: String(localized: "Finishes the word you are typing")
            case .correction: String(localized: "Corrects the word you are typing")
            case .typed: String(localized: "Keeps the word as you typed it")
            case .next where isPhrase: String(localized: "Adds these words")
            case .next: String(localized: "Adds this word")
            }
        Motion.fadeIn(label)
    }
}

private final class EmojiPlace: BarPlace {
    private(set) var emoji: SuggestedEmoji?

    override init(_ identifier: String) {
        super.init(identifier)
        // A picture, so it does not follow the text size.
        label.font = .systemFont(ofSize: 24)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        // A few emoji are signs in the colour of text.
        label.textColor = Theme.text
        accessibilityValue = String(localized: "Suggested emoji")
        accessibilityHint = String(localized: "Replaces the word you are typing, or follows a finished one")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ newEmoji: SuggestedEmoji?) {
        isHidden = newEmoji == nil
        let isNew = newEmoji?.text != emoji?.text
        emoji = newEmoji
        guard let newEmoji, isNew else { return }
        label.text = newEmoji.text
        accessibilityAttributedLabel = .spokenCharacter(newEmoji.text)
        Motion.fadeIn(label)
    }
}
