import EzraFormatting
import EzraIPC
import UIKit

/// The emoji, in place of the keys: a search field and one row at the top, and all emoji in their groups below them.
///
/// While the search is open, the letters stand where the groups were, so only one of the two exists. The field and the
/// row stay where they are.
final class EmojiPanelView: UIView {
    /// The text to type, with its skin tone.
    var onEmoji: ((String) -> Void)?
    /// A finger landed on something.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    /// The finger that is down has reached something else.
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    /// A tap on the field.
    var onSearch: (() -> Void)?
    /// A tap on the cross at the end of the field.
    var onCross: (() -> Void)?
    /// VoiceOver's gesture for going back.
    var onClose: (() -> Void)?

    /// The last emoji and the skin tones, with what was typed here.
    var memory: EmojiMemory { picker.memory }
    /// ABC and delete below the groups. Nil during a search.
    var keys: KeyGridView? { groups?.keys }
    /// Where VoiceOver starts when the search opens.
    var fieldElement: Any { field.element }

    private let picker: EmojiPicker
    private let field = SearchFieldView(name: String(localized: "Search Emoji"), identifier: "emoji-search")
    private let clock = UIImageView(image: .symbol("clock", size: 15, weight: .regular))
    private let row: EmojiShelf
    private let nothingFound = UILabel()
    private var groups: EmojiGroupsView?
    /// The one to go back to after a search.
    private var lastGroup = 0

    /// Nil without a word to search for. The row then has the last ones used.
    private var found: [Emoji]?
    /// Only during a search.
    private var words: EmojiWords?
    /// Tells VoiceOver how many there are once typing pauses.
    private var announcement: Task<Void, Never>?

    private var metrics = KeyboardMetrics.upright
    private var laidOutSize = CGSize.zero
    private lazy var height = heightAnchor.constraint(equalToConstant: 0)

    private static let clockWidth: CGFloat = 24
    /// Typing has paused.
    private static let pause: TimeInterval = 1

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - holdRow: where a held hand or person shows its skin tones.
    init(memory: EmojiMemory, keys: KeyGridView, holdRow: HoldRowView) {
        picker = EmojiPicker(memory: memory, holdRow: holdRow)
        row = picker.makeShelf(scrolls: .horizontal)
        super.init(frame: .zero)
        // Without this, a fade would first draw the whole panel into another layer.
        layer.allowsGroupOpacity = false

        clock.tintColor = Theme.mutedText
        clock.contentMode = .center
        clock.isAccessibilityElement = true
        clock.accessibilityTraits = .header
        clock.accessibilityLabel = String(localized: "Recently used")
        nothingFound.text = String(localized: "No emoji found")
        nothingFound.font = .label(.systemFont(ofSize: 15), max: 20)
        nothingFound.adjustsFontForContentSizeCategory = true
        nothingFound.textColor = Theme.mutedText
        nothingFound.textAlignment = .center
        nothingFound.accessibilityIdentifier = "emoji-nothing-found"
        nothingFound.isHidden = true
        for view in [field, clock, row, nothingFound] { addSubview(view) }

        picker.onEmoji = { [weak self] in self?.onEmoji?($0) }
        picker.onTouchDown = { [weak self] in self?.onTouchDown?($0) }
        field.onTouchDown = { [weak self] in self?.onTouchDown?(.functionKey) }
        field.onOpen = { [weak self] in self?.onSearch?() }
        field.onCross = { [weak self] in self?.onCross?() }
        addGroups(keys: keys)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: EmojiPanelView, _) in
            view.layOutAgain()
            view.groups?.layOutAgain()
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: EmojiPanelView, _) in
            view.picker.colorsChanged()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        picker.metrics = metrics
        groups?.use(metrics)
        // Its own height and not that of the keyboard: iOS may need a moment until the keyboard is as high.
        height.constant = metrics.height + metrics.searchField
        height.isActive = true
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
        picker.closeRow()
        // The bar that is here above the keys, and the field.
        let headHeight = metrics.searchField + metrics.topBar
        let head = EmojiLayout.head(
            in: CGSize(width: bounds.width, height: headHeight), fieldHeight: metrics.searchField,
            rowHeight: EmojiShelf.rowHeight)
        field.frame = head.field
        nothingFound.frame = head.row
        clock.frame = CGRect(
            x: head.row.minX, y: head.row.minY, width: Self.clockWidth, height: head.row.height)
        layoutGroups()
        fillRow()
    }

    private func layoutGroups() {
        // The line below the row is the first of their points.
        let top = metrics.searchField + metrics.topBar - 4
        groups?.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
    }

    /// The results, or the last ones used with the clock in front of them.
    private func fillRow() {
        let place = nothingFound.frame
        clock.isHidden = found != nil
        nothingFound.isHidden = found?.isEmpty != true
        // Results scroll. With the phone on its side they would go on over the cross of the field, which is beside them.
        row.clipsToBounds = found != nil && metrics.searchField == 0
        // Before the size, because the cells of the last search have other sizes.
        row.setContentOffset(.zero, animated: false)
        if let found {
            row.frame = place
            row.fitWithMore()
            row.show([.init(emoji: found)], prefix: "result")
        } else {
            row.frame = CGRect(
                x: clock.frame.maxX, y: place.minY, width: max(0, place.maxX - clock.frame.maxX),
                height: place.height)
            // They keep their places until the row is filled again, so that quick taps do not miss.
            let recent = picker.memory.firstRow(of: picker.list, count: row.fit())
            row.show([.init(emoji: recent)], prefix: "recent")
        }
    }

    // MARK: Groups

    private func addGroups(keys: KeyGridView) {
        let groups = EmojiGroupsView(picker: picker, keys: keys, group: lastGroup, metrics: metrics)
        groups.onBar(
            touchDown: { [weak self] in self?.onTouchDown?($0) }, feel: { [weak self] in self?.onFeel?($0) })
        self.groups = groups
        addSubview(groups)
    }

    // MARK: Search

    /// The groups make room for the letters, which the keyboard puts in their place.
    func startSearch() {
        guard let groups else { return }
        lastGroup = groups.group
        self.groups = nil
        groups.keys.releaseAll()
        groups.isUserInteractionEnabled = false
        groups.accessibilityElementsHidden = true
        Motion.stepBack(groups).addCompletion { _ in groups.removeFromSuperview() }
        words = .bundled(language: "en")
        field.isOpen = true
    }

    /// - Parameter text: what the keys have written so far.
    func search(for text: String) {
        guard text != field.text else { return }
        field.text = text
        let new = words?.find(text, in: picker.list, memory: picker.memory)
        if new != found {
            found = new
            fillRow()
        }
        announceResults()
    }

    /// Nothing of the search stays.
    ///
    /// - Parameter keys: the row below the emoji, which is new.
    func endSearch(keys: KeyGridView) {
        announcement?.cancel()
        words = nil
        search(for: "")
        field.isOpen = false
        addGroups(keys: keys)
        layoutGroups()
        guard let groups else { return }
        groups.layoutIfNeeded()
        Motion.comeUp(groups)
    }

    private func announceResults() {
        announcement?.cancel()
        guard let count = found?.count, UIAccessibility.isVoiceOverRunning else { return }
        announcement = Task {
            try? await Task.sleep(for: .seconds(Self.pause))
            guard !Task.isCancelled else { return }
            let text =
                switch count {
                case 0: String(localized: "No emoji found")
                case 1: String(localized: "1 emoji found")
                default: String(localized: "\(count) emoji found")
                }
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { announcement?.cancel() }
    }

    override func accessibilityPerformEscape() -> Bool {
        onClose?()
        return true
    }
}

extension KeyboardMetrics {
    /// How much higher the keyboard is while the emoji are open, for the search field at the top. With the phone on its
    /// side the field stands beside the row of emoji, because the app needs what is left of the height.
    var searchField: CGFloat { self == .upright ? 46 : 0 }
}

extension EmojiWords {
    /// The words stay in their file, and iOS can drop its pages again.
    fileprivate static func bundled(language: String) -> EmojiWords? {
        Bundle.main.url(forResource: fileName(for: language), withExtension: "txt")
            .flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
            .map(EmojiWords.init)
    }
}
