import EzraIPC
import UIKit

/// One copy: the beginning of its text, and how old it is, or that it is pinned. After a tap it has a number, which says
/// in which order the copies went into the text.
final class ClipboardCell: UICollectionViewCell {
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
    /// What the line of facts says where there is room for all of it, and where there is not.
    private var factsLine = (whole: NSAttributedString(), short: NSAttributedString())

    private static let gap: CGFloat = 2
    private static let badgeSize: CGFloat = 21
    /// Between the facts and the badge, so that the number stands clear of the text.
    private static let ring: CGFloat = 3
    /// Between the text of a row and its facts.
    private static let column: CGFloat = 12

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
        for view in [text, facts, badge] { contentView.addSubview(view) }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Types it at the cursor")
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: ClipboardCell, _) in
            cell.updateEdge()
        }
    }

    required init?(coder: NSCoder) { nil }

    /// - Parameter order: when it went in, counted from 1. Nil if it did not.
    func show(_ card: ClipboardCard, as form: Form, order: Int?) {
        self.form = form
        text.font = form.textFont
        text.text = card.preview
        facts.numberOfLines = form == .card ? 1 : 2
        facts.textAlignment = form == .card ? .left : .right
        let words = card.words.map { String(localized: "\($0) words") }
        let pinned = String(localized: "Pinned")
        let first = card.age?.short ?? pinned
        func line(_ parts: String?...) -> NSAttributedString {
            Self.line(parts.compactMap(\.self).joined(separator: form == .card ? " · " : "\n"), of: card)
        }
        factsLine = (whole: line(first, words), short: line(first))

        let isNew = order.map { "\($0)" != badge.text || badge.isHidden } ?? false
        badge.text = order.map { "\($0)" }
        badge.isHidden = order == nil
        updateEdge()
        setNeedsLayout()
        if isNew, window != nil, !Motion.isReduced {
            badge.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            Motion.spring(0.28) { self.badge.transform = .identity }
        }

        accessibilityLabel = card.preview
        accessibilityValue = [
            card.age?.spoken ?? pinned, card.isLink ? String(localized: "Link") : nil, words,
            order.map { String(localized: "Added, number \($0)") },
        ].compactMap(\.self).joined(separator: ", ")
    }

    /// A pin or a link has a symbol in front.
    private static func line(_ facts: String, of card: ClipboardCard) -> NSAttributedString {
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
            [.font: factsFont, .foregroundColor: Theme.mutedText],
            range: NSRange(location: 0, length: line.length))
        // The symbol takes the colour of its text.
        if card.isPinned, symbol != nil {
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
        // A label wants a little more than two line heights for two lines, and shows only one where it does not fit.
        let room = CGSize(
            width: max(0, area.width - width - Self.column), height: contentView.bounds.height - 6)
        text.numberOfLines = 2
        let textHeight = min(text.sizeThatFits(room).height, room.height)
        text.frame = CGRect(
            x: area.minX, y: (area.midY - textHeight / 2).rounded(), width: room.width, height: textHeight)
    }

    /// Layers need a colour that no longer changes.
    private func updateEdge() {
        let isAdded = !badge.isHidden
        contentView.layer.borderWidth = isAdded ? 1.25 : 0.75
        contentView.layer.borderColor =
            (isAdded ? Theme.accent : Theme.tool).resolvedColor(with: traitCollection).cgColor
    }

    /// Lighter at once under the finger, as a key, and back in a moment.
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            guard !isHighlighted else {
                contentView.layer.removeAllAnimations()
                contentView.backgroundColor = Theme.keyPressed
                return
            }
            // From the pressed look, which iOS never drew if the tap was a quick one.
            Motion.ease(0.2) { self.contentView.backgroundColor = Theme.chip }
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
