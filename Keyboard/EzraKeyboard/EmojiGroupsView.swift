import EzraFormatting
import EzraIPC
import UIKit

/// All emoji in their groups, and in the last row ABC and delete with the symbols of the groups between them.
///
/// The views are used again, so there are hardly more of them, and of their pictures, than fit on screen.
final class EmojiGroupsView: UIView {
    /// ABC and delete, which work as on the keys.
    let keys: KeyGridView
    private let picker: EmojiPicker
    private let line = UIView()
    private let shelf: EmojiShelf
    private let bar = EmojiGroupBar(groups: EmojiGroup.allCases)
    private var metrics = KeyboardMetrics.upright
    private var laidOutSize = CGSize.zero
    /// Where each group begins.
    private var starts: [CGFloat] = []

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - group: the one that is on screen first.
    init(picker: EmojiPicker, keys: KeyGridView, group: Int, metrics: KeyboardMetrics) {
        self.picker = picker
        self.keys = keys
        self.metrics = metrics
        shelf = picker.makeShelf(scrolls: .vertical)
        super.init(frame: .zero)
        // Without this, a fade would first draw all emoji into another layer.
        layer.allowsGroupOpacity = false
        keys.metrics = metrics
        line.backgroundColor = Theme.tool
        shelf.show(
            picker.list.groups.map { .init(title: $0.group.name, emoji: $0.emoji) }, prefix: "emoji")
        shelf.onScroll = { [weak self] in self?.followScrolling() }
        bar.show(group)
        bar.onGroup = { [weak self] in self?.jump(to: $0) }
        for view in [line, shelf, keys, bar] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Passes on what the finger on the symbols feels.
    func onBar(touchDown: ((KeyboardFeedback.Event) -> Void)?, feel: ((KeyboardFeedback.Event) -> Void)?) {
        bar.onTouchDown = touchDown
        bar.onFeel = feel
    }

    /// The group on screen.
    var group: Int { bar.current }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        keys.metrics = metrics
        layOutAgain()
    }

    func layOutAgain() {
        laidOutSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, laidOutSize != bounds.size else { return }
        laidOutSize = bounds.size
        // Before anything moves: a list that changes its size scrolls by itself, and the bar follows it.
        let group = bar.current
        picker.closeRow()

        line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
        // The keys stand where the last row of the other keys is.
        let bottom = (metrics.height - metrics.topBar) / 4
        keys.frame = CGRect(x: 0, y: bounds.height - bottom, width: bounds.width, height: bottom)
        // While the phone turns, the keyboard is too low for a moment.
        let top = line.frame.maxY
        shelf.frame = CGRect(
            x: 0, y: top, width: bounds.width, height: max(EmojiShelf.rowHeight, keys.frame.minY - top))
        let slots = keys.layout.slots(in: keys.bounds.size, margin: metrics.margin)
        if let abc = slots.first?.touchFrame, let delete = slots.last?.touchFrame {
            bar.frame = CGRect(x: abc.maxX, y: keys.frame.minY, width: delete.minX - abc.maxX, height: bottom)
        }

        shelf.fit(sideMargin: EmojiLayout.sideMargin, titleHeight: EmojiGroupTitle.height)
        shelf.layoutIfNeeded()
        starts = shelf.sections.indices.map {
            shelf.layoutAttributesForSupplementaryElement(
                ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: $0)
            )?.frame.minY ?? 0
        }
        // The emoji are at other places now. The group stays.
        jump(to: group)
    }

    private var end: CGFloat { max(0, shelf.contentSize.height - shelf.bounds.height) }

    /// At once: on the way, iOS would draw every emoji between here and there.
    private func jump(to group: Int) {
        guard starts.indices.contains(group) else { return }
        shelf.setContentOffset(CGPoint(x: 0, y: min(starts[group], end)), animated: false)
        followScrolling()
    }

    private func followScrolling() {
        // The list scrolls to its start by itself before anybody knows where the groups are.
        guard !starts.isEmpty else { return }
        let offset = shelf.contentOffset.y
        bar.show(EmojiLayout.group(at: offset, starts: starts, isAtEnd: offset >= end - 0.5))
    }
}
