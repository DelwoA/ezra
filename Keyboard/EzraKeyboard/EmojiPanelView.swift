import EzraFormatting
import EzraIPC
import UIKit

/// All emoji, in place of the keys: the last ones used, the groups below them, and in the last row ABC and delete with
/// the symbols of the groups between them.
///
/// It exists only while it is open. The views are used again, so there are hardly more of them, and of their pictures,
/// than fit on screen. All pictures are of one size.
final class EmojiPanelView: UIView {
    /// The text to type, with its skin tone.
    var onEmoji: ((String) -> Void)?
    /// A finger landed on something.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    /// The finger that is down has reached something else.
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    /// VoiceOver's gesture for going back.
    var onClose: (() -> Void)?

    /// The last emoji and the skin tones, with what was typed here.
    private(set) var memory: EmojiMemory
    private let list = EmojiList { EmojiPainter.canDraw($0) }
    private let painter = EmojiPainter()
    /// They keep their places while the panel is open, so that quick taps do not miss.
    private var recent: [Emoji] = []

    private let clock = UIImageView(image: .symbol("clock", size: 15, weight: .regular))
    private let recentRow = EmojiPanelView.makeCollection()
    private let line = UIView()
    private let groups = EmojiPanelView.makeCollection()
    /// ABC and delete, which work as on the keys.
    private let keys: KeyGridView
    private let groupBar = EmojiGroupBar(groups: EmojiGroup.allCases)
    private let holdRow: HoldRowView
    private var metrics = KeyboardMetrics.upright
    private var laidOutSize = CGSize.zero
    /// Where each group begins.
    private var starts: [CGFloat] = []

    private static let sideMargin: CGFloat = 7
    private static let clockWidth: CGFloat = 24
    private static let rowHeight: CGFloat = 41

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - holdRow: where a held hand or person shows its skin tones.
    init(memory: EmojiMemory, keys: KeyGridView, holdRow: HoldRowView) {
        self.memory = memory
        self.keys = keys
        self.holdRow = holdRow
        super.init(frame: .zero)
        // Without this, a fade would first draw the whole panel into another layer.
        layer.allowsGroupOpacity = false

        clock.tintColor = Theme.mutedText
        clock.contentMode = .center
        clock.isAccessibilityElement = true
        clock.accessibilityTraits = .header
        clock.accessibilityLabel = String(localized: "Recently used")
        line.backgroundColor = Theme.tool
        recentRow.isScrollEnabled = false
        recentRow.clipsToBounds = false
        for collection in [recentRow, groups] {
            collection.dataSource = self
            collection.delegate = self
        }
        groupBar.onTouchDown = { [weak self] in self?.onTouchDown?($0) }
        groupBar.onFeel = { [weak self] in self?.onFeel?($0) }
        groupBar.onGroup = { [weak self] in self?.jump(to: $0) }
        for view in [clock, recentRow, line, groups, keys, groupBar] { addSubview(view) }

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
        hold.minimumPressDuration = HoldMenu.delay
        hold.delegate = self
        addGestureRecognizer(hold)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: EmojiPanelView, _) in view.layOutAgain()
        }
        // A few of the signs are drawn in the colour of the text.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: EmojiPanelView, _) in
            view.showAgain { _ in true }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static func makeCollection() -> UICollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.contentInsetAdjustmentBehavior = .never
        collection.showsVerticalScrollIndicator = false
        if #available(iOS 26, *) {
            // iOS blurs what is near an edge, for the bars of an app. Here that is the whole row at the top.
            collection.topEdgeEffect.isHidden = true
            collection.bottomEdgeEffect.isHidden = true
        }
        // It would draw emoji that nobody looks at yet.
        collection.isPrefetchingEnabled = false
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.name)
        collection.register(
            EmojiGroupTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: EmojiGroupTitle.name)
        return collection
    }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        keys.metrics = metrics
        layOutAgain()
    }

    private func layOutAgain() {
        laidOutSize = .zero
        setNeedsLayout()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, laidOutSize != bounds.size else { return }
        laidOutSize = bounds.size
        // Before anything moves: a list that changes its size scrolls by itself, and the bar follows it.
        let group = groupBar.current
        // The emoji move, for example because the phone turns.
        holdRow.close()

        // Three points less than the bar that is here above the keys.
        let top = metrics.topBar - 3
        let row = CGRect(x: 0, y: 3, width: bounds.width, height: min(Self.rowHeight, top - 4))
        clock.frame = CGRect(x: Self.sideMargin, y: row.minY, width: Self.clockWidth, height: row.height)
        let left = clock.frame.maxX
        recentRow.frame = CGRect(
            x: left, y: row.minY, width: bounds.width - Self.sideMargin - left, height: row.height)
        line.frame = CGRect(x: 0, y: top - 1, width: bounds.width, height: 1)

        // The keys stand where the last row of the other keys is.
        let bottom = (metrics.height - metrics.topBar) / 4
        keys.frame = CGRect(x: 0, y: bounds.height - bottom, width: bounds.width, height: bottom)
        // While the phone turns, the keyboard is too low for a moment.
        groups.frame = CGRect(
            x: 0, y: top, width: bounds.width, height: max(Self.rowHeight, keys.frame.minY - top))
        let slots = keys.layout.slots(in: keys.bounds.size, margin: metrics.margin)
        if let abc = slots.first?.touchFrame, let delete = slots.last?.touchFrame {
            groupBar.frame = CGRect(
                x: abc.maxX, y: keys.frame.minY, width: delete.minX - abc.maxX, height: bottom)
        }

        recent = memory.firstRow(of: list, count: place(recentRow))
        recentRow.reloadData()
        layoutGroups(staysAt: group)
    }

    /// Gives every emoji a whole number of points, so that a row holds as many as it should. What is left goes to both
    /// sides. Returns how many are in a row.
    @discardableResult
    private func place(_ collection: UICollectionView, sideMargin: CGFloat = 0, titleHeight: CGFloat = 0)
        -> Int
    {
        guard let layout = collection.collectionViewLayout as? UICollectionViewFlowLayout else { return 0 }
        let width = collection.bounds.width - 2 * sideMargin
        let columns = EmojiLayout.columns(in: width)
        let itemWidth = max(1, (width / CGFloat(columns)).rounded(.down))
        let rest = max(0, collection.bounds.width - itemWidth * CGFloat(columns))
        let left = (rest / 2).rounded(.down)
        layout.itemSize = CGSize(width: itemWidth, height: min(Self.rowHeight, collection.bounds.height))
        layout.sectionInset = UIEdgeInsets(top: 0, left: left, bottom: 0, right: rest - left)
        layout.headerReferenceSize = CGSize(width: 0, height: titleHeight)
        return columns
    }

    private func layoutGroups(staysAt group: Int) {
        place(groups, sideMargin: Self.sideMargin, titleHeight: EmojiGroupTitle.height)
        groups.layoutIfNeeded()
        starts = list.groups.indices.map {
            groups.layoutAttributesForSupplementaryElement(
                ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: $0)
            )?.frame.minY ?? 0
        }
        // The emoji are at other places now. The group stays.
        jump(to: group)
    }

    // MARK: Groups

    private var end: CGFloat { max(0, groups.contentSize.height - groups.bounds.height) }

    /// At once: on the way, iOS would draw every emoji between here and there.
    private func jump(to group: Int) {
        guard starts.indices.contains(group) else { return }
        groups.setContentOffset(CGPoint(x: 0, y: min(starts[group], end)), animated: false)
        followScrolling()
    }

    private func followScrolling() {
        let offset = groups.contentOffset.y
        groupBar.show(EmojiLayout.group(at: offset, starts: starts, isAtEnd: offset >= end - 0.5))
    }

    // MARK: Emoji

    private func emoji(at path: IndexPath, in collection: UICollectionView) -> Emoji {
        collection === recentRow ? recent[path.item] : list.groups[path.section].emoji[path.item]
    }

    private func type(_ text: String, _ emoji: Emoji) {
        let hasNewTone = memory.text(of: emoji) != text
        memory.use(text, of: emoji)
        onEmoji?(text)
        if hasNewTone { showAgain { $0 == emoji } }
    }

    private func showAgain(_ isMeant: (Emoji) -> Bool) {
        for case let cell as EmojiCell in recentRow.visibleCells + groups.visibleCells {
            if let emoji = cell.emoji, isMeant(emoji) { show(emoji, in: cell) }
        }
    }

    private func show(_ emoji: Emoji, in cell: EmojiCell) {
        let text = memory.text(of: emoji)
        cell.show(emoji, as: text, picture: painter.picture(of: text, for: traitCollection))
        // VoiceOver's way to the skin tones.
        cell.accessibilityCustomActionsBlock = { [weak self] in
            self?.memory.menu(for: emoji)?.others.map { tone in
                UIAccessibilityCustomAction(attributedName: .spokenCharacter(tone)) { _ in
                    self?.onTouchDown?(.letter)
                    self?.type(tone, emoji)
                    return true
                }
            }
        }
    }

    // MARK: Holding an emoji

    private func held(at point: CGPoint) -> (cell: EmojiCell, emoji: Emoji, menu: KeyMenu)? {
        for collection in [recentRow, groups] where collection.frame.contains(point) {
            guard let path = collection.indexPathForItem(at: convert(point, to: collection)),
                let cell = collection.cellForItem(at: path) as? EmojiCell, let emoji = cell.emoji,
                let menu = memory.menu(for: emoji)
            else { return nil }
            return (cell, emoji, menu)
        }
        return nil
    }

    @objc private func hold(_ recognizer: UILongPressGestureRecognizer) {
        let finger = recognizer.location(in: holdRow)
        switch recognizer.state {
        case .began:
            guard let held = held(at: recognizer.location(in: self)) else { return }
            holdRow.open(
                held.menu, above: held.cell.bounds, of: held.cell, finger: finger, metrics: metrics
            ) { [weak self] in
                self?.type($0, held.emoji)
            }
        case .changed: holdRow.slide(to: finger)
        case .ended: holdRow.letGo()
        case .cancelled, .failed: holdRow.close()
        default: break
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        onClose?()
        return true
    }
}

extension EmojiPanelView: UIGestureRecognizerDelegate {
    /// An emoji without skin tones is typed when the finger lifts, however long that takes, and a held delete goes on.
    /// Saying no only once the time is up would be too late: on an iPhone, iOS has then taken the touch away from both.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        held(at: touch.location(in: self)) != nil
    }
}

extension EmojiPanelView: UICollectionViewDataSource, UICollectionViewDelegate {
    func numberOfSections(in collection: UICollectionView) -> Int {
        collection === recentRow ? 1 : list.groups.count
    }

    func collectionView(_ collection: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        collection === recentRow ? recent.count : list.groups[section].emoji.count
    }

    func collectionView(
        _ collection: UICollectionView, cellForItemAt path: IndexPath
    ) -> UICollectionViewCell {
        let cell = collection.dequeueReusableCell(withReuseIdentifier: EmojiCell.name, for: path)
        if let cell = cell as? EmojiCell {
            let emoji = emoji(at: path, in: collection)
            show(emoji, in: cell)
            // The same emoji can be in both places.
            cell.accessibilityIdentifier = (collection === recentRow ? "recent-" : "emoji-") + emoji.text
        }
        return cell
    }

    func collectionView(
        _ collection: UICollectionView, viewForSupplementaryElementOfKind kind: String, at path: IndexPath
    ) -> UICollectionReusableView {
        let title = collection.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: EmojiGroupTitle.name, for: path)
        (title as? EmojiGroupTitle)?.show(list.groups[path.section].group.name)
        return title
    }

    /// A finger that starts to scroll does not get here.
    func collectionView(_ collection: UICollectionView, didHighlightItemAt path: IndexPath) {
        onTouchDown?(.letter)
    }

    func collectionView(_ collection: UICollectionView, didSelectItemAt path: IndexPath) {
        collection.deselectItem(at: path, animated: false)
        let emoji = emoji(at: path, in: collection)
        type(memory.text(of: emoji), emoji)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView === groups { followScrolling() }
    }
}

/// Draws the emoji.
private final class EmojiPainter {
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

private final class EmojiCell: UICollectionViewCell {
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

private final class EmojiGroupTitle: UICollectionReusableView {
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
