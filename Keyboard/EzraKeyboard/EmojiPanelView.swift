import EzraFormatting
import EzraIPC
import UIKit

/// The emoji, in place of the keys: a search field at the top, and all emoji in their groups below it.
///
/// While the search is open, there is one row with what was found below the field, and the letters stand below that. So
/// the groups are gone then. Upright, the field stays where it is.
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

    /// The emoji that are used most and the skin tones, with what was typed here.
    var memory: EmojiMemory { picker.memory }
    /// ABC and delete below the groups. Nil during a search.
    var keys: KeyGridView? { groups?.keys }
    /// What is on screen, or was before the search.
    var place: EmojiGrid.Place { groups?.place ?? placeBeforeSearch }
    /// Where VoiceOver starts when the search opens.
    var fieldElement: Any { field.element }

    private let picker: EmojiPicker
    private let field = SearchFieldView(name: String(localized: "Search Emoji"), identifier: "emoji-search")
    /// Only during a search.
    private var row: EmojiShelf?
    private let nothingFound = UILabel()
    private var groups: EmojiGroupsView?
    private var placeBeforeSearch: EmojiGrid.Place

    /// Nil without a word to search for. The row then has the ones that are used most.
    private var found: [Emoji]?
    /// Only during a search.
    private var words: EmojiWords?
    /// Tells VoiceOver how many there are once typing pauses.
    private var announcement: Task<Void, Never>?

    private var metrics = KeyboardMetrics.upright
    private var laidOutSize = CGSize.zero
    private lazy var height = heightAnchor.constraint(equalToConstant: 0)

    /// Typing has paused.
    private static let pause: TimeInterval = 1

    /// - Parameters:
    ///   - keys: the row below the emoji.
    ///   - holdRow: where a held hand or person shows its skin tones.
    ///   - place: where the user has left the emoji. Nil if that was not since the keyboard came.
    init(memory: EmojiMemory, keys: KeyGridView, holdRow: HoldRowView, place: EmojiGrid.Place?) {
        picker = EmojiPicker(memory: memory, holdRow: holdRow)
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
        // Its own height and not that of the keyboard: iOS may need a moment until the keyboard is as high.
        height.constant = metrics.height + metrics.searchField
        height.isActive = true
        laidOutSize = .zero
        setNeedsLayout()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, laidOutSize != bounds.size else { return }
        laidOutSize = bounds.size
        picker.closeRow()
        placeViews()
    }

    private func placeViews(movesField: Bool = false) {
        guard let groups else {
            let head = EmojiLayout.search(
                in: CGSize(width: bounds.width, height: metrics.searchField + metrics.topBar),
                isUpright: metrics.isUpright)
            moveField(to: head.field, animated: movesField)
            nothingFound.frame = head.row
            row?.frame = head.row
            return fillRow()
        }
        let parts = EmojiLayout.panel(
            in: bounds.size, isUpright: metrics.isUpright, keyRow: (metrics.height - metrics.topBar) / 4)
        moveField(to: parts.field, animated: movesField)
        groups.fill(parts.list.union(parts.bottom), bottomHeight: parts.bottom.height)
    }

    /// With the phone on its side, the field gets narrower for the search. Upright, it stays.
    private func moveField(to frame: CGRect, animated: Bool) {
        guard animated, !Motion.isReduced else {
            field.frame = frame
            return
        }
        Motion.ease(0.26) {
            self.field.frame = frame
            self.field.layoutIfNeeded()
        }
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
        placeViews(movesField: true)
        Motion.fadeIn(row)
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
        found = nil
        field.text = ""
        field.isOpen = false
        nothingFound.isHidden = true
        row?.removeFromSuperview()
        row = nil
        addGroups(keys: keys)
        placeViews(movesField: true)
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
    /// How much higher the keyboard is while the emoji are open, for the search field at the top. Not with the phone on
    /// its side, because the app needs what is left of the height.
    var searchField: CGFloat { isUpright ? EmojiLayout.searchField : 0 }
}

extension EmojiWords {
    /// The words stay in their file, and iOS can drop its pages again.
    fileprivate static func bundled(language: String) -> EmojiWords? {
        Bundle.main.url(forResource: fileName(for: language), withExtension: "txt")
            .flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
            .map(EmojiWords.init)
    }
}
