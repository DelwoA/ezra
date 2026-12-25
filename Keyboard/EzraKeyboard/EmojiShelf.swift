import EzraFormatting
import EzraIPC
import UIKit

/// A list of emoji that scrolls sideways: all groups, or the row of a search. Its `EmojiPicker` fills it.
final class EmojiShelf: UICollectionView {
    struct Section: Equatable {
        /// What VoiceOver says before the first emoji. Results have no name.
        var name: String?
        /// In front of each emoji in its identifier, because the same one can be in two sections.
        let identifier: String
        let emoji: [Emoji]
    }

    private(set) var sections: [Section] = []
    var onScroll: (() -> Void)?

    private let gridLayout = EmojiGridLayout()
    var grid: EmojiGrid { gridLayout.grid }

    fileprivate init() {
        super.init(frame: .zero, collectionViewLayout: gridLayout)
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        hideEdgeEffects()
        // It would draw emoji that nobody looks at yet.
        isPrefetchingEnabled = false
        register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.name)
        register(
            EmojiGroupName.self, forSupplementaryViewOfKind: EmojiGridLayout.nameKind,
            withReuseIdentifier: EmojiGroupName.name)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// - Parameter grid: where the emoji of these sections are.
    func show(_ sections: [Section], in grid: EmojiGrid) {
        let isNew = sections != self.sections
        guard isNew || grid != gridLayout.grid else { return }
        self.sections = sections
        gridLayout.grid = grid
        gridLayout.hasNames = sections.map { $0.name != nil }
        gridLayout.invalidateLayout()
        if isNew { reloadData() }
    }

    /// The group that is in front.
    fileprivate var nameInFront: String? {
        let group = grid.group(at: contentOffset.x)
        return sections.indices.contains(group) ? sections[group].name : nil
    }
}

/// Puts the emoji where `EmojiGrid` says. It keeps nothing for each of them, and there are 1,900.
private final class EmojiGridLayout: UICollectionViewLayout {
    static let nameKind = "name"

    var grid = EmojiGrid()
    var hasNames: [Bool] = []

    override var collectionViewContentSize: CGSize { grid.size }

    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: path)
        attributes.frame = grid.frame(of: .init(group: path.section, item: path.item))
        return attributes
    }

    override func layoutAttributesForSupplementaryView(
        ofKind kind: String, at path: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        let attributes = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: kind, with: path)
        attributes.frame = grid.strip(before: path.section)
        return attributes
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        grid.visible(from: rect.minX, to: rect.maxX).flatMap { group, items in
            let name =
                hasNames[group]
                ? layoutAttributesForSupplementaryView(
                    ofKind: Self.nameKind, at: IndexPath(item: 0, section: group))
                : nil
            return [name].compactMap(\.self)
                + items.compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: group)) }
        }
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
    /// The emoji that are used most and the skin tones, with what was typed here.
    private(set) var memory: EmojiMemory
    var metrics = KeyboardMetrics.upright {
        didSet {
            guard metrics.isUpright != oldValue.isUpright else { return }
            painter = EmojiPainter(isUpright: metrics.isUpright)
            for shelf in shelves.allObjects { shelf.reloadData() }
        }
    }

    private var painter = EmojiPainter(isUpright: true)
    private let holdRow: HoldRowView
    private let shelves = NSHashTable<EmojiShelf>.weakObjects()

    /// - Parameter holdRow: where a held hand or person shows its skin tones.
    init(memory: EmojiMemory, holdRow: HoldRowView) {
        self.memory = memory
        self.holdRow = holdRow
    }

    func makeShelf() -> EmojiShelf {
        let shelf = EmojiShelf()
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

extension EmojiPicker: UICollectionViewDataSource, UICollectionViewDelegate, UIScrollViewAccessibilityDelegate
{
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
            let section = shelf.sections[path.section]
            let emoji = section.emoji[path.item]
            show(emoji, in: cell)
            cell.accessibilityIdentifier = "\(section.identifier)-\(emoji.text)"
        }
        return cell
    }

    func collectionView(
        _ collection: UICollectionView, viewForSupplementaryElementOfKind kind: String, at path: IndexPath
    ) -> UICollectionReusableView {
        let name = collection.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: EmojiGroupName.name, for: path)
        name.accessibilityLabel = sections(of: collection)[path.section].name
        return name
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

    /// What VoiceOver says after its gesture for scrolling, instead of a page number.
    func accessibilityScrollStatus(for scrollView: UIScrollView) -> String? {
        (scrollView as? EmojiShelf)?.nameInFront
    }
}
