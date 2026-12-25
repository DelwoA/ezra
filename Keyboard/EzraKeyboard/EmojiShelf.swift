import EzraFormatting
import EzraIPC
import UIKit

/// A list of emoji: the row at the top, or the groups below it. Its `EmojiPicker` fills it.
final class EmojiShelf: UICollectionView {
    struct Section: Equatable {
        /// The name of a group. The row has none.
        var title: String?
        let emoji: [Emoji]
    }

    private(set) var sections: [Section] = []
    /// In front of the emoji in its identifier, because the same one can be on two shelves.
    private(set) var prefix = ""
    var onScroll: (() -> Void)?

    static let rowHeight: CGFloat = 41

    fileprivate init(scrolls direction: UICollectionView.ScrollDirection) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = direction
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = 0
        super.init(frame: .zero, collectionViewLayout: layout)
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        hideEdgeEffects()
        // It would draw emoji that nobody looks at yet.
        isPrefetchingEnabled = false
        register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.name)
        register(
            EmojiGroupTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: EmojiGroupTitle.name)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ sections: [Section], prefix: String) {
        guard sections != self.sections || prefix != self.prefix else { return }
        self.sections = sections
        self.prefix = prefix
        reloadData()
    }

    /// Gives every emoji a whole number of points, so that a row holds as many as it should. What is left goes to both
    /// sides. Returns how many are in a row.
    @discardableResult
    func fit(sideMargin: CGFloat = 0, titleHeight: CGFloat = 0) -> Int {
        let width = bounds.width - 2 * sideMargin
        let columns = EmojiLayout.columns(in: width)
        let itemWidth = max(1, (width / CGFloat(columns)).rounded(.down))
        let rest = max(0, bounds.width - itemWidth * CGFloat(columns))
        let left = (rest / 2).rounded(.down)
        place(itemWidth: itemWidth, left: left, right: rest - left, titleHeight: titleHeight)
        return columns
    }

    /// For a row that goes on beyond the edge. The last emoji on the screen is cut in half, which says so.
    func fitWithMore() { place(itemWidth: EmojiLayout.widthWithMore(in: bounds.width)) }

    private func place(itemWidth: CGFloat, left: CGFloat = 0, right: CGFloat = 0, titleHeight: CGFloat = 0) {
        guard let layout = collectionViewLayout as? UICollectionViewFlowLayout else { return }
        layout.itemSize = CGSize(width: itemWidth, height: min(Self.rowHeight, bounds.height))
        layout.sectionInset = UIEdgeInsets(top: 0, left: left, bottom: 0, right: right)
        layout.headerReferenceSize = CGSize(width: 0, height: titleHeight)
    }
}

/// What a finger does with an emoji, on every shelf of the panel: a tap types it, and holding a hand or a person shows
/// the skin tones.
final class EmojiPicker: NSObject {
    /// The text to type, with its skin tone.
    var onEmoji: ((String) -> Void)?
    /// A finger landed on an emoji.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?

    let list = EmojiList { EmojiPainter.canDraw($0) }
    /// The last emoji and the skin tones, with what was typed here.
    private(set) var memory: EmojiMemory
    var metrics = KeyboardMetrics.upright

    private let painter = EmojiPainter()
    private let holdRow: HoldRowView
    private let shelves = NSHashTable<EmojiShelf>.weakObjects()

    /// - Parameter holdRow: where a held hand or person shows its skin tones.
    init(memory: EmojiMemory, holdRow: HoldRowView) {
        self.memory = memory
        self.holdRow = holdRow
    }

    func makeShelf(scrolls direction: UICollectionView.ScrollDirection) -> EmojiShelf {
        let shelf = EmojiShelf(scrolls: direction)
        shelf.dataSource = self
        shelf.delegate = self
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
        hold.minimumPressDuration = HoldMenu.delay
        hold.delegate = self
        shelf.addGestureRecognizer(hold)
        shelves.add(shelf)
        return shelf
    }

    /// The emoji move, for example because the phone turns.
    func closeRow() { holdRow.close() }

    /// A few of the signs are drawn in the colour of the text, and that has changed.
    func colorsChanged() { showAgain { _ in true } }

    private func type(_ text: String, _ emoji: Emoji) {
        let hasNewTone = memory.text(of: emoji) != text
        memory.use(text, of: emoji)
        onEmoji?(text)
        if hasNewTone { showAgain { $0 == emoji } }
    }

    private func showAgain(_ isMeant: (Emoji) -> Bool) {
        for case let cell as EmojiCell in shelves.allObjects.flatMap(\.visibleCells) {
            if let emoji = cell.emoji, isMeant(emoji) { show(emoji, in: cell) }
        }
    }

    private func show(_ emoji: Emoji, in cell: EmojiCell) {
        let text = memory.text(of: emoji)
        cell.show(emoji, as: text, picture: painter.picture(of: text, for: cell.traitCollection))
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

    private func held(at point: CGPoint, on shelf: EmojiShelf) -> (
        cell: EmojiCell, emoji: Emoji, menu: KeyMenu
    )? {
        guard let path = shelf.indexPathForItem(at: point),
            let cell = shelf.cellForItem(at: path) as? EmojiCell,
            let emoji = cell.emoji, let menu = memory.menu(for: emoji)
        else { return nil }
        return (cell, emoji, menu)
    }

    @objc private func hold(_ recognizer: UILongPressGestureRecognizer) {
        holdRow.follow(recognizer) { finger in
            guard let shelf = recognizer.view as? EmojiShelf,
                let held = held(at: recognizer.location(in: shelf), on: shelf)
            else { return }
            holdRow.open(
                held.menu, above: held.cell.bounds, of: held.cell, finger: finger, metrics: metrics
            ) { [weak self] in
                self?.type($0, held.emoji)
            }
        }
    }
}

extension EmojiPicker: UIGestureRecognizerDelegate {
    /// An emoji without skin tones is typed when the finger lifts, however long that takes, and a held delete goes on.
    /// Saying no only once the time is up would be too late: on an iPhone, iOS has then taken the touch away from both.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let shelf = recognizer.view as? EmojiShelf else { return false }
        return held(at: touch.location(in: shelf), on: shelf) != nil
    }
}

extension EmojiPicker: UICollectionViewDataSource, UICollectionViewDelegate {
    private func sections(of collection: UICollectionView) -> [EmojiShelf.Section] {
        (collection as? EmojiShelf)?.sections ?? []
    }

    private func emoji(at path: IndexPath, on collection: UICollectionView) -> Emoji {
        sections(of: collection)[path.section].emoji[path.item]
    }

    func numberOfSections(in collection: UICollectionView) -> Int { sections(of: collection).count }

    func collectionView(_ collection: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections(of: collection)[section].emoji.count
    }

    func collectionView(
        _ collection: UICollectionView, cellForItemAt path: IndexPath
    ) -> UICollectionViewCell {
        let cell = collection.dequeueReusableCell(withReuseIdentifier: EmojiCell.name, for: path)
        if let cell = cell as? EmojiCell, let shelf = collection as? EmojiShelf {
            let emoji = emoji(at: path, on: shelf)
            show(emoji, in: cell)
            cell.accessibilityIdentifier = "\(shelf.prefix)-\(emoji.text)"
        }
        return cell
    }

    func collectionView(
        _ collection: UICollectionView, viewForSupplementaryElementOfKind kind: String, at path: IndexPath
    ) -> UICollectionReusableView {
        let title = collection.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: EmojiGroupTitle.name, for: path)
        (title as? EmojiGroupTitle)?.show(sections(of: collection)[path.section].title ?? "")
        return title
    }

    /// A finger that starts to scroll does not get here.
    func collectionView(_ collection: UICollectionView, didHighlightItemAt path: IndexPath) {
        onTouchDown?(.letter)
    }

    func collectionView(_ collection: UICollectionView, didSelectItemAt path: IndexPath) {
        collection.deselectItem(at: path, animated: false)
        let emoji = emoji(at: path, on: collection)
        type(memory.text(of: emoji), emoji)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { (scrollView as? EmojiShelf)?.onScroll?() }
}
