import EzraFormatting
import EzraIPC
import UIKit

/// The emoji, in place of the keys: a search field at the top, and all emoji in their groups below it.
///
/// While the search is open, there is one row with what was found below the field, and the letters stand below that. So
/// the groups are gone then.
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
    /// The text of the search is another one.
    var onSearchText: (() -> Void)?
    /// VoiceOver's gesture for going back.
    var onClose: (() -> Void)?

    /// The emoji that are used most and the skin tones, with what was typed here.
    var memory: EmojiMemory { picker.memory }
    /// ABC and delete below the groups. Nil during a search.
    var keys: KeyGridView? { groups?.keys }
    /// What is on screen, or was before the search.
    var place: EmojiGrid.Place { groups?.place ?? placeBeforeSearch }
    /// Where VoiceOver starts when the search opens.
    var fieldElement: Any { field.firstElement }
    /// Where the keys write during a search.
    var searchText: any SearchText { field.content }

    private let picker: EmojiPicker
    private let field: SearchFieldView
    /// Only during a search.
    private var row: EmojiShelf?
    private let nothingFound = UILabel()
    private var groups: EmojiGroupsView?
    private var placeBeforeSearch: EmojiGrid.Place

    /// Nil without a word to search for. The row then has the ones that are used most.
    private var found: [Emoji]?
    /// The text that `found` belongs to.
    private var searched = ""
    /// Only during a search.
    private var words: EmojiWords?
    /// Tells VoiceOver how many there are once typing pauses.
    private var announcement: Task<Void, Never>?

    private var metrics = KeyboardMetrics.upright
    private var laidOutWidth: CGFloat = 0
    private lazy var height = heightAnchor.constraint(equalToConstant: 0)

    /// Typing has paused.
    private static let pause: TimeInterval = 1

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - holdRow: where a held hand or person shows its skin tones.
    ///   - place: where the user has left the emoji. Nil if that was not since the keyboard came.
    ///   - canHaveFocus: false without Full Access. See `SearchTextField`.
    init(
        memory: EmojiMemory, keys: KeyGridView, holdRow: HoldRowView, place: EmojiGrid.Place?,
        canHaveFocus: Bool
    ) {
        picker = EmojiPicker(memory: memory, holdRow: holdRow)
        field = SearchFieldView(
            name: String(localized: "Search Emoji"), identifier: "emoji-search", canHaveFocus: canHaveFocus)
        // Before the first use, the first page has nothing of the user's.
        placeBeforeSearch = place ?? .init(group: memory.isEmpty ? 1 : 0)
        super.init(frame: .zero)
        // Without this, a fade would first draw the whole panel into another layer.
        layer.allowsGroupOpacity = false

        nothingFound.text = String(localized: "No emoji found")
        nothingFound.font = .label(.systemFont(ofSize: 15), max: 20)
        nothingFound.adjustsFontForContentSizeCategory = true
        nothingFound.textColor = Theme.mutedText
        nothingFound.textAlignment = .center
        nothingFound.accessibilityIdentifier = "emoji-nothing-found"
        nothingFound.isHidden = true
        for view in [field, nothingFound] { addSubview(view) }

        picker.onEmoji = { [weak self] in self?.onEmoji?($0) }
        picker.onTouchDown = { [weak self] in self?.onTouchDown?($0) }
        field.onTouchDown = { [weak self] in self?.onTouchDown?(.functionKey) }
        field.onOpen = { [weak self] in self?.onSearch?() }
        field.onCross = { [weak self] in self?.onCross?() }
        field.onChange = { [weak self] in self?.search() }
        addGroups(keys: keys)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: EmojiPanelView, _) in
            view.picker.colorsChanged()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        picker.metrics = metrics
        groups?.use(metrics)
        updateHeight()
        laidOutWidth = 0
        setNeedsLayout()
    }

    /// How high the keyboard has to be. During a search a little higher than with all emoji, because the letters stay
    /// where they always are.
    var neededHeight: CGFloat {
        groups == nil
            ? metrics.height + EmojiLayout.searchField : EmojiLayout.height(isUpright: metrics.isUpright)
    }

    /// Its own height and not that of the keyboard: iOS may need a moment until the keyboard is as high. Call when a
    /// search has started or ended, where the change is to be animated.
    func updateHeight() {
        height.constant = neededHeight
        height.isActive = true
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, laidOutWidth != bounds.width else { return }
        laidOutWidth = bounds.width
        picker.closeRow()
        placeViews()
    }

    /// From the top, for the height that the panel has or is about to get.
    private func placeViews() {
        guard let groups else {
            let head = EmojiLayout.search(
                in: CGSize(width: bounds.width, height: EmojiLayout.searchField + metrics.topBar))
            field.frame = head.field
            nothingFound.frame = head.row
            row?.frame = head.row
            return fillRow()
        }
        let parts = EmojiLayout.panel(in: CGSize(width: bounds.width, height: neededHeight))
        field.frame = parts.field
        groups.fill(parts.list.union(parts.bottom), bottomHeight: parts.bottom.height)
    }

    /// The results, or the ones that are used most.
    private func fillRow() {
        nothingFound.isHidden = found?.isEmpty != true
        guard let row else { return }
        let section = found.map { EmojiShelf.Section(name: nil, identifier: "result", emoji: $0) }
        let shown = section ?? .frequent(of: picker)
        row.show([shown], in: .row(of: shown.emoji.count, in: row.bounds.size))
        row.setContentOffset(.zero, animated: false)
    }

    // MARK: Groups

    private func addGroups(keys: KeyGridView) {
        let groups = EmojiGroupsView(picker: picker, keys: keys, place: placeBeforeSearch, metrics: metrics)
        groups.onBar(
            touchDown: { [weak self] in self?.onTouchDown?($0) }, feel: { [weak self] in self?.onFeel?($0) })
        self.groups = groups
        addSubview(groups)
    }

    // MARK: Search

    /// The groups make room for the row and the letters, which the keyboard puts in their place.
    func startSearch() {
        guard let groups else { return }
        placeBeforeSearch = groups.place
        self.groups = nil
        groups.keys.releaseAll()
        groups.isUserInteractionEnabled = false
        groups.accessibilityElementsHidden = true
        Motion.stepBack(groups).addCompletion { _ in groups.removeFromSuperview() }
        words = .bundled(language: "en")
        field.isOpen = true
        let row = picker.makeShelf()
        self.row = row
        insertSubview(row, belowSubview: nothingFound)
        placeViews()
        Motion.fadeIn(row)
    }

    /// iOS and the field may both report the same change.
    private func search() {
        let text = field.content.written
        guard text != searched else { return }
        searched = text
        let new = words?.find(text, in: picker.list, memory: picker.memory)
        if new != found {
            found = new
            fillRow()
        }
        announceResults()
        onSearchText?()
    }

    /// Nothing of the search stays.
    ///
    /// - Parameter keys: the row below the emoji, which is new.
    func endSearch(keys: KeyGridView) {
        announcement?.cancel()
        words = nil
        found = nil
        searched = ""
        field.isOpen = false
        nothingFound.isHidden = true
        row?.removeFromSuperview()
        row = nil
        addGroups(keys: keys)
        placeViews()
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

extension EmojiWords {
    fileprivate static func bundled(language: String) -> EmojiWords? {
        Data.mappedList(fileName(for: language)).map(EmojiWords.init)
    }
}
