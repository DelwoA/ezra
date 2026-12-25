import EzraIPC
import UIKit

/// One copy: the beginning of its text or a small picture, and how old it is, or that it is pinned.
final class ClipboardCell: UICollectionViewCell {
    /// What a tap has done with it.
    enum Mark: Equatable {
        /// When its text went into the field, counted from 1.
        case added(Int)
        /// The picture waits for Paste.
        case ready
    }

    enum Form {
        /// The facts are in one line under the text.
        case card
        /// As wide as the keyboard. The facts are beside the text.
        case row

        fileprivate var textFont: UIFont {
            .label(.systemFont(ofSize: self == .card ? 13 : 14.5), max: 22)
        }
        fileprivate var padding: UIEdgeInsets {
            switch self {
            case .card: UIEdgeInsets(top: 7, left: 9, bottom: 6, right: 9)
            case .row: UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 10)
            }
        }
    }

    /// Another card is held, and this one steps back with everything else behind the Row.
    var isSetBack = false { didSet { contentView.alpha = isSetBack ? 0.5 : 1 } }

    private var form = Form.card
    private let text = UILabel()
    private let facts = UILabel()
    private let badge = UILabel()
    /// The picture fills a card, and stands at the left of a row.
    private let picture = UIImageView()
    /// Instead of the picture, until it is there.
    private let placeholder = UIImageView(image: .symbol("photo", size: 17, weight: .regular))
    /// Lets the facts be read on any picture.
    private let shade = CAGradientLayer()
    private var card: ClipboardCard?
    private var mark: Mark?
    /// The copy whose picture is here or on its way.
    private var pictureID: ClipboardItem.ID?
    private var loading: Task<Void, Never>?
    /// What the line of facts says where there is room for all of it, and where there is not.
    private var factsLine = (whole: NSAttributedString(), short: NSAttributedString())

    private static let gap: CGFloat = 2
    private static let badgeSize: CGFloat = 21
    /// Between the facts and the badge, so that the number stands clear of the text.
    private static let ring: CGFloat = 3
    /// Between the text of a row and its facts.
    private static let column: CGFloat = 12
    /// Around the picture of a row.
    private static let pictureInset: CGFloat = 5

    private static var factsFont: UIFont { .label(.systemFont(ofSize: 11.5), max: 18) }

    /// Beside each other, all cards are as high as three lines need. With very large text, two lines of it have to fit,
    /// and so they do in a row.
    static func height(of form: Form, hasLargeText: Bool) -> CGFloat {
        let height = 2 * form.textFont.lineHeight + form.padding.top + form.padding.bottom
        switch form {
        case .card where !hasLargeText: return 79
        case .card: return (height + gap + factsFont.lineHeight).rounded(.up)
        case .row: return max(50, height.rounded(.up))
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.chip
        contentView.layer.cornerRadius = 12
        contentView.layer.cornerCurve = .continuous
        // Without this, a card that steps back would first be drawn into another layer.
        contentView.layer.allowsGroupOpacity = false
        text.textColor = Theme.text
        text.lineBreakMode = .byTruncatingTail
        badge.font = .systemFont(ofSize: 12.5, weight: .bold)
        badge.textColor = Theme.onAccent
        badge.backgroundColor = Theme.accent
        badge.textAlignment = .center
        badge.layer.cornerRadius = 7
        badge.layer.masksToBounds = true
        badge.isHidden = true
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerCurve = .continuous
        picture.accessibilityIgnoresInvertColors = true
        picture.layer.addSublayer(shade)
        placeholder.contentMode = .center
        placeholder.tintColor = Theme.mutedText
        for view in [placeholder, picture, text, facts, badge] { contentView.addSubview(view) }
        isAccessibilityElement = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: ClipboardCell, _) in
            cell.updateEdge()
        }
    }

    required init?(coder: NSCoder) { nil }

    /// - Parameter mark: nil if it was not tapped.
    func show(_ card: ClipboardCard, as form: Form, mark: Mark?) {
        self.card = card
        self.form = form
        self.mark = mark
        text.font = form.textFont
        // On a card, the picture says it.
        text.text = !card.isPicture ? card.preview : form == .row ? Self.photo : nil
        facts.numberOfLines = form == .card ? 1 : 2
        facts.textAlignment = form == .card ? .left : .right
        if card.isPicture { updateFacts() } else { dropPicture() }

        let order: Int? = if case .added(let order) = mark { order } else { nil }
        let isNew = order.map { "\($0)" != badge.text || badge.isHidden } ?? false
        badge.text = order.map { "\($0)" }
        badge.isHidden = order == nil
        updateEdge()
        setNeedsLayout()
        if isNew, window != nil, !Motion.isReduced {
            badge.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            Motion.spring(0.28) { self.badge.transform = .identity }
        }

        accessibilityLabel = card.isPicture ? Self.photo : card.preview
        accessibilityValue = [
            card.age?.spoken ?? Self.pinned, card.isLink ? String(localized: "Link") : nil,
            Self.words(of: card), order.map { String(localized: "Added, number \($0)") },
        ].compactMap(\.self).joined(separator: ", ")
        accessibilityHint =
            card.isPicture
            ? String(localized: "Gets it ready to paste") : String(localized: "Types it at the cursor")
        accessibilityTraits = mark == .ready ? [.button, .selected] : .button
    }

    private static var photo: String { String(localized: "Photo") }
    private static var pinned: String { String(localized: "Pinned") }

    private static func words(of card: ClipboardCard) -> String? {
        card.words.map { String(localized: "\($0) words") }
    }

    /// Their colour depends on whether a picture is behind them.
    private func updateFacts() {
        guard let card else { return }
        let isOnPicture = card.isPicture && form == .card && picture.image != nil
        shade.isHidden = !isOnPicture
        placeholder.isHidden = !card.isPicture || picture.image != nil
        let first = card.age?.short ?? Self.pinned
        func line(_ parts: String?...) -> NSAttributedString {
            Self.line(
                parts.compactMap(\.self).joined(separator: form == .card ? " · " : "\n"), of: card,
                isOnPicture: isOnPicture)
        }
        factsLine = (whole: line(first, Self.words(of: card)), short: line(first))
        setNeedsLayout()
    }

    // MARK: The picture

    /// Call for each card with a picture that comes on the screen. Does nothing if its picture is there already.
    func showPicture(of id: ClipboardItem.ID, load: @escaping () async -> Data?) {
        guard pictureID != id else { return }
        dropPicture()
        pictureID = id
        loading = Task { [weak self] in
            // Decoded away from the main thread, so that scrolling does not wait for it.
            let image = await load().flatMap { UIImage(data: $0) }?.byPreparingForDisplay()
            guard let self, !Task.isCancelled else { return }
            guard let image else {
                // It could not be read. The next time the card is shown, it tries again.
                pictureID = nil
                return
            }
            picture.image = image
            updateFacts()
            Motion.fadeIn(picture)
        }
    }

    /// The card has left the screen, and its picture leaves the memory.
    func dropPicture() {
        loading?.cancel()
        (loading, pictureID, picture.image) = (nil, nil, nil)
        updateFacts()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        dropPicture()
    }

    // MARK: The facts

    /// A pin or a link has a symbol in front.
    private static func line(
        _ facts: String, of card: ClipboardCard, isOnPicture: Bool
    ) -> NSAttributedString {
        let line = NSMutableAttributedString()
        let mark = card.isPinned ? "pin.fill" : card.isLink ? "link" : nil
        let symbol = mark.flatMap {
            UIImage.symbol($0, size: factsFont.pointSize - (card.isPinned ? 1 : 2), weight: .semibold)
        }
        if let symbol {
            line.append(NSAttributedString(attachment: NSTextAttachment(image: symbol)))
            line.append(NSAttributedString(string: " "))
        }
        line.append(NSAttributedString(string: facts))
        line.addAttributes(
            [.font: factsFont, .foregroundColor: isOnPicture ? Theme.onPicture : Theme.mutedText],
            range: NSRange(location: 0, length: line.length))
        // The symbol takes the colour of its text.
        if card.isPinned, symbol != nil, !isOnPicture {
            line.addAttribute(
                .foregroundColor, value: Theme.accentText, range: NSRange(location: 0, length: 1))
        }
        return line
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let badgeWidth = max(Self.badgeSize, badge.intrinsicContentSize.width + 8)
        // Not the frame, which means nothing while the badge springs.
        badge.bounds.size = CGSize(width: badgeWidth, height: Self.badgeSize)
        let area = contentView.bounds.inset(by: form.padding)
        switch form {
        case .card: layOutCard(in: area)
        case .row: layOutRow(in: area)
        }
    }

    private func layOutCard(in area: CGRect) {
        placePicture(in: contentView.bounds, cornerRadius: contentView.layer.cornerRadius)
        let line = Self.factsFont.lineHeight.rounded(.up)
        let badgeLeft = contentView.bounds.maxX - 5 - badge.bounds.width
        badge.center = CGPoint(
            x: badgeLeft + badge.bounds.width / 2, y: contentView.bounds.maxY - 5 - Self.badgeSize / 2)
        let end = badge.isHidden ? area.maxX : badgeLeft - Self.ring
        let width = max(0, end - area.minX)
        // The number of words goes as a whole. Cut off, "120 words" would look like another number.
        facts.attributedText = factsLine.whole
        if facts.intrinsicContentSize.width > width { facts.attributedText = factsLine.short }
        facts.frame = CGRect(x: area.minX, y: area.maxY - line, width: width, height: line)
        // As many lines as there is room for, and a short text stays at the top.
        let room = max(0, facts.frame.minY - Self.gap - area.minY)
        text.numberOfLines = max(1, Int(room / text.font.lineHeight))
        let height = text.sizeThatFits(CGSize(width: area.width, height: room)).height
        text.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: min(room, height))
        // From well above the line of facts, so that it has no edge.
        let top = max(0, facts.frame.minY - line)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = CGRect(
            x: 0, y: top, width: contentView.bounds.width, height: contentView.bounds.height - top)
        CATransaction.commit()
    }

    /// Not by the frame: a picture that is still fading in keeps its size right.
    private func placePicture(in frame: CGRect, cornerRadius: CGFloat) {
        for view in [placeholder, picture] {
            view.bounds.size = frame.size
            view.center = CGPoint(x: frame.midX, y: frame.midY)
        }
        picture.layer.cornerRadius = cornerRadius
    }

    /// Two lines of text, and beside them two short lines of facts. The number takes the place of the second one.
    private func layOutRow(in area: CGRect) {
        facts.attributedText = factsLine.whole
        // Of all facts, so that the text does not break in another place when the number comes.
        let width = max(facts.intrinsicContentSize.width, badge.bounds.width).rounded(.up)
        if !badge.isHidden { facts.attributedText = factsLine.short }
        let height = facts.intrinsicContentSize.height.rounded(.up)
        let below = badge.isHidden ? 0 : Self.ring + Self.badgeSize
        facts.frame = CGRect(
            x: area.maxX - width, y: (area.midY - (height + below) / 2).rounded(), width: width,
            height: height)
        badge.center = CGPoint(
            x: area.maxX - badge.bounds.width / 2, y: facts.frame.maxY + below - Self.badgeSize / 2)
        var left = area.minX
        if card?.isPicture == true {
            let side = contentView.bounds.height - 2 * Self.pictureInset
            let frame = CGRect(x: Self.pictureInset, y: Self.pictureInset, width: side, height: side)
            placePicture(in: frame, cornerRadius: contentView.layer.cornerRadius - Self.pictureInset)
            left = frame.maxX + 10
        }
        // A label wants a little more than two line heights for two lines, and shows only one where it does not fit.
        let room = CGSize(
            width: max(0, area.maxX - left - width - Self.column), height: contentView.bounds.height - 6)
        text.numberOfLines = 2
        let textHeight = min(text.sizeThatFits(room).height, room.height)
        text.frame = CGRect(
            x: left, y: (area.midY - textHeight / 2).rounded(), width: room.width, height: textHeight)
    }

    /// Layers need a colour that no longer changes.
    private func updateEdge() {
        // On a picture, the thin one would hardly be seen.
        contentView.layer.borderWidth = mark == .ready ? 2 : mark == nil ? 0.75 : 1.25
        contentView.layer.borderColor =
            (mark == nil ? Theme.tool : Theme.accent).resolvedColor(with: traitCollection).cgColor
        let bottom = Theme.pictureShade.resolvedColor(with: traitCollection)
        shade.colors = [bottom.withAlphaComponent(0).cgColor, bottom.cgColor]
    }

    /// Lighter at once under the finger, as a key, and back in a moment.
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            guard !isHighlighted else {
                contentView.layer.removeAllAnimations()
                contentView.backgroundColor = Theme.keyPressed
                picture.layer.removeAllAnimations()
                picture.alpha = 0.7
                return
            }
            // From the pressed look, which iOS never drew if the tap was a quick one.
            Motion.ease(0.2) {
                self.contentView.backgroundColor = Theme.chip
                self.picture.alpha = 1
            }
        }
    }
}

extension ClipboardCard.Age {
    /// "4 min"
    fileprivate var short: String { text(.abbreviated) }

    /// "4 minutes ago"
    fileprivate var spoken: String {
        guard self != .justNow else { return short }
        return String(localized: "\(text(.wide)) ago", comment: "For example: 4 minutes ago")
    }

    private func text(_ width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        switch self {
        case .justNow: String(localized: "Just now")
        case .minutes(let count):
            Duration.seconds(count * 60).formatted(.units(allowed: [.minutes], width: width))
        case .hours(let count):
            Duration.seconds(count * 3_600).formatted(.units(allowed: [.hours], width: width))
        case .days(let count):
            Duration.seconds(count * 86_400).formatted(.units(allowed: [.days], width: width))
        }
    }
}
