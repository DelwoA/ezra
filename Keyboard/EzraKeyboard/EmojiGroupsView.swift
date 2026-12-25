import EzraFormatting
import EzraIPC
import UIKit

/// All emoji in one list, and below it ABC and delete with the symbols of the groups between them.
///
/// The views are used again, so there are hardly more of them, and of their pictures, than fit on screen.
final class EmojiGroupsView: UIView {
    /// ABC and delete, which work as on the keys.
    let keys: KeyGridView
    /// What is on screen. Only scrolling changes it, and not a phone that turns: a column of three begins with another
    /// emoji than a column of four, and turning back and forth would lead away from the place.
    private(set) var place: EmojiGrid.Place

    private let picker: EmojiPicker
    private let shelf: EmojiShelf
    /// The first page keeps its order as long as this view is there, so that quick taps do not miss.
    private let sections: [EmojiShelf.Section]
    private let bar = EmojiGroupBar(pages: EmojiPage.all)
    private var metrics: KeyboardMetrics
    /// The height of the row with the keys and the symbols.
    private var bottomHeight: CGFloat = 0
    private var laidOutSize = CGSize.zero
    private var isLayingOut = false

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - place: what is on screen first.
    init(picker: EmojiPicker, keys: KeyGridView, place: EmojiGrid.Place, metrics: KeyboardMetrics) {
        self.picker = picker
        self.keys = keys
        self.place = place
        self.metrics = metrics
        shelf = picker.makeShelf()
        let groups = picker.list.groups.map {
            EmojiShelf.Section(name: EmojiPage.group($0.group).name, identifier: "emoji", emoji: $0.emoji)
        }
        sections = [.frequent(of: picker)] + groups
        super.init(frame: .zero)
        // Without this, a fade would first draw all emoji into another layer.
        layer.allowsGroupOpacity = false
        keys.metrics = metrics
        shelf.onScroll = { [weak self] in self?.followScrolling() }
        bar.show(place.group)
        bar.onPage = { [weak self] in self?.jump(to: .init(group: $0)) }
        for view in [shelf, keys, bar] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Passes on what the finger on the symbols feels.
    func onBar(touchDown: ((KeyboardFeedback.Event) -> Void)?, feel: ((KeyboardFeedback.Event) -> Void)?) {
        bar.onTouchDown = touchDown
        bar.onFeel = feel
    }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        keys.metrics = metrics
        layOutAgain()
    }

    /// - Parameter bottomHeight: of the row with the keys and the symbols.
    func fill(_ frame: CGRect, bottomHeight: CGFloat) {
        self.frame = frame
        guard bottomHeight != self.bottomHeight else { return }
        self.bottomHeight = bottomHeight
        layOutAgain()
    }

    private func layOutAgain() {
        laidOutSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, laidOutSize != bounds.size else { return }
        laidOutSize = bounds.size
        picker.closeRow()

        let list = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - bottomHeight))
        keys.frame = CGRect(x: 0, y: list.maxY, width: bounds.width, height: bottomHeight)
        let slots = keys.layout.slots(in: keys.bounds.size, margin: metrics.margin)
        if let abc = slots.first?.touchFrame, let delete = slots.last?.touchFrame {
            bar.frame = CGRect(
                x: abc.maxX, y: keys.frame.minY, width: delete.minX - abc.maxX, height: bottomHeight)
        }
        // In one line with what stands on the two keys.
        bar.lift = metrics.lift

        // A list that changes its size scrolls by itself, and that is not where the user went.
        isLayingOut = true
        shelf.frame = list
        shelf.show(
            sections,
            in: .groups(
                sections.map(\.emoji.count), rows: EmojiLayout.rows(isUpright: metrics.isUpright),
                height: list.height))
        shelf.layoutIfNeeded()
        scroll(to: place)
        isLayingOut = false
    }

    /// At once: on the way, iOS would draw every emoji between here and there.
    private func scroll(to place: EmojiGrid.Place) {
        let offset = shelf.grid.offset(of: place, width: shelf.bounds.width)
        shelf.setContentOffset(CGPoint(x: offset, y: 0), animated: false)
    }

    private func jump(to place: EmojiGrid.Place) {
        scroll(to: place)
        followScrolling()
    }

    private func followScrolling() {
        // Before the first layout, the list has no places.
        guard !isLayingOut, laidOutSize != .zero else { return }
        place = shelf.grid.place(at: shelf.contentOffset.x)
        bar.show(place.group)
    }
}

extension EmojiShelf.Section {
    /// The ones that are used most, as of now.
    static func frequent(of picker: EmojiPicker) -> Self {
        .init(
            name: EmojiPage.frequent.name, identifier: "frequent",
            emoji: picker.memory.frequent(in: picker.list))
    }
}
