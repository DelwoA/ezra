import EzraFormatting
import EzraIPC
import UIKit

/// What was copied, as cards or as a list in place of the keys. A tap types a card at the cursor, and the panel stays for
/// the next one. A keyboard can only type text, so a tap on a picture puts it on iOS's clipboard. Holding a card opens
/// the Row, which pins and deletes it. Below the cards are ABC, a note, Return and delete.
///
/// It exists only while it is open, and draws what `ClipboardKeeper` says. No text that was copied may be in an
/// identifier.
final class ClipboardView: UIView {
    /// A finger landed on something.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    /// Something happened that is not a finger landing.
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    /// The text of a card, for the field.
    var onText: ((String) -> Void)?
    /// The user wants something that is behind the "…", or the page of the app about the clipboard.
    var onShortcut: ((KeyboardShortcut) -> Void)?
    /// VoiceOver's gesture for going back.
    var onClose: (() -> Void)?

    /// Nil without Full Access.
    private let keeper: ClipboardKeeper?
    private let appName: String
    private let canOpenApp: Bool

    private let head: ClipboardHead
    private let cards = UICollectionView(frame: .zero, collectionViewLayout: ClipboardCardsLayout())
    private lazy var source = makeSource()
    /// Under the head while cards are behind it.
    private let line = UIView()
    private var message: ClipboardMessage?
    private var messageKind: ClipboardMessage.Kind?
    /// ABC, Return and delete, which work as on the keys.
    let keys: KeyGridView
    private let note = UIButton(configuration: .plain())
    private let holdRow: HoldRowView
    /// The card under the open Row.
    private var held: ClipboardItem.ID?
    /// Shows the cards that a finger has kept waiting.
    private var retry: Task<Void, Never>?
    private var metrics = KeyboardMetrics.upright
    private var laidOutSize = CGSize.zero
    private var laidOutAs = ClipboardOptions.Layout.cards
    /// VoiceOver has heard what is here.
    private var isAnnounced = false

    /// The controls at the top, also with the phone on its side.
    private static let fingerHeight: CGFloat = 44
    /// One item of the Row.
    private static let actionSize = CGSize(width: 112, height: 44)

    /// - Parameters:
    ///   - offered: what the "…" opens.
    ///   - canOpenApp: whether the keyboard can bring the user to the page about the clipboard.
    ///   - keys: the row below the cards.
    ///   - holdRow: where a held card shows what can be done with it.
    init(
        keeper: ClipboardKeeper?, appName: String, offered: [KeyboardShortcut], canOpenApp: Bool,
        keys: KeyGridView, holdRow: HoldRowView
    ) {
        self.keeper = keeper
        self.appName = appName
        self.canOpenApp = canOpenApp
        self.keys = keys
        self.holdRow = holdRow
        head = ClipboardHead(appName: appName, offered: offered)
        super.init(frame: .zero)
        maximumContentSizeCategory = .accessibilityMedium
        // Without this, a fade would first draw the whole panel into another layer.
        layer.allowsGroupOpacity = false

        head.onTouchDown = { [weak self] in self?.onTouchDown?($0) }
        head.onShortcut = { [weak self] in self?.onShortcut?($0) }
        head.onEraseAll = { [weak self] in self?.eraseAll() }
        cards.backgroundColor = .clear
        cards.contentInsetAdjustmentBehavior = .never
        cards.showsVerticalScrollIndicator = false
        cards.hideEdgeEffects()
        // It would make cards that nobody looks at yet.
        cards.isPrefetchingEnabled = false
        cards.delegate = self
        line.backgroundColor = Theme.tool
        line.alpha = 0
        note.onTouchDown { [weak self] in self?.onTouchDown?(.functionKey) }
        note.addAction(UIAction { [weak self] _ in self?.tapNote() }, for: .touchUpInside)
        note.accessibilityIdentifier = "clipboard-note"
        for view in [cards, line, head, keys, note] { addSubview(view) }

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
        hold.minimumPressDuration = HoldMenu.delay
        hold.delegate = self
        addGestureRecognizer(hold)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: ClipboardView, _) in view.layOutAgain()
        }
        update()
    }

    required init?(coder: NSCoder) { nil }

    func use(_ metrics: KeyboardMetrics) {
        self.metrics = metrics
        keys.metrics = metrics
        message?.use(metrics)
        layOutAgain()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { update() }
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
        // The cards move, for example because the phone turns.
        holdRow.close()
        // Upright, two rows of cards fit below it.
        let top = max(Self.fingerHeight, metrics.topBar - 3)
        head.frame = CGRect(x: 0, y: 0, width: bounds.width, height: top)
        head.use(height: top)
        // The keys stand where the last row of the other keys is.
        let bottom = (metrics.height - metrics.topBar) / 4
        keys.frame = CGRect(x: 0, y: bounds.height - bottom, width: bounds.width, height: bottom)
        // While the phone turns, the keyboard is too low for a moment.
        cards.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(1, keys.frame.minY - top))
        message?.frame = cards.frame
        line.frame = CGRect(x: 0, y: top - 1, width: bounds.width, height: 1)
        let slots = keys.layout.slots(in: keys.bounds.size, margin: metrics.margin)
        if slots.count > 1 {
            let left = slots[0].touchFrame.maxX
            note.frame = CGRect(
                x: left, y: keys.frame.minY, width: slots[1].touchFrame.minX - left, height: bottom)
        }
        layoutCards()
        // Their text may have another size.
        showVisibleCards()
    }

    private func layoutCards() {
        guard let layout = cards.collectionViewLayout as? UICollectionViewFlowLayout else { return }
        laidOutAs = keeper?.layout ?? .cards
        let columns = ClipboardLayout.columns(
            in: bounds.width, isList: laidOutAs == .list, hasLargeText: hasLargeText)
        let width = ClipboardLayout.cardWidth(in: bounds.width, columns: columns)
        layout.itemSize = CGSize(
            width: width, height: ClipboardCell.height(of: form, hasLargeText: hasLargeText))
        layout.minimumLineSpacing = ClipboardLayout.gap
        layout.minimumInteritemSpacing = ClipboardLayout.gap
        let used = CGFloat(columns) * (width + ClipboardLayout.gap) - ClipboardLayout.gap
        let left = ((bounds.width - used) / 2).rounded(.down)
        layout.sectionInset = UIEdgeInsets(top: 0, left: left, bottom: 0, right: bounds.width - used - left)
    }

    private var hasLargeText: Bool { traitCollection.preferredContentSizeCategory.isAccessibilityCategory }

    /// With very large text, a row has no room for anything beside its text.
    private var form: ClipboardCell.Form { laidOutAs == .list && !hasLargeText ? .row : .card }

    // MARK: What is there

    /// Call when the keeper has something else to show.
    func update() {
        // The user has just chosen the other one in the app.
        if let layout = keeper?.layout, layout != laidOutAs { layOutAgain() }
        // Its time may be over, and then there is nothing left to pin or delete.
        if let held, keeper?.item(held) == nil { holdRow.close() }
        let kind = kind
        show(kind)
        head.show(
            items.map { .init(all: $0.count, pinned: $0.count { $0.isPinned }) })
        cards.isHidden = kind != nil
        showCards()
        updateNote(isShown: items != nil)
        // The name says how many there are, so VoiceOver waits until that is known.
        guard !isAnnounced, window != nil, kind != nil || items != nil else { return }
        isAnnounced = true
        UIAccessibility.post(notification: .screenChanged, argument: head.title)
    }

    private var items: [ClipboardItem]? {
        guard case .items(let items) = keeper?.content else { return nil }
        return items
    }

    /// Nil where the cards say enough, and until the files have been read.
    private var kind: ClipboardMessage.Kind? {
        guard let keeper else { return .noFullAccess }
        switch keeper.content {
        case .off: return .off
        case .unreadable: return .unreadable
        case .items(let items) where items.isEmpty: return .nothingYet
        case .items, nil: return nil
        }
    }

    private func show(_ kind: ClipboardMessage.Kind?) {
        guard kind != messageKind else { return }
        messageKind = kind
        message?.removeFromSuperview()
        message = nil
        guard let kind else { return }
        let message = ClipboardMessage(
            kind, appName: appName, lifetime: keeper?.lifetime ?? .day, canOpenApp: canOpenApp)
        message.onTouchDown = { [weak self] in self?.onTouchDown?(.functionKey) }
        message.onTurnOn = { [weak self] in self?.onShortcut?(.page(.clipboard)) }
        message.use(metrics)
        message.frame = cards.frame
        insertSubview(message, belowSubview: line)
        self.message = message
        // The last copy is usually there a moment after the panel. Without this, "Nothing here yet" would flash.
        if kind == .nothingYet, window != nil {
            message.alpha = 0
            UIView.animate(withDuration: 0.17, delay: 0.15, options: .allowUserInteraction) {
                message.alpha = 1
            }
        }
    }

    // MARK: Cards

    private func makeSource() -> UICollectionViewDiffableDataSource<Int, ClipboardItem.ID> {
        let cell = UICollectionView.CellRegistration<ClipboardCell, ClipboardItem.ID> {
            [weak self] cell, path, id in
            self?.fill(cell, with: id, at: path)
        }
        return .init(collectionView: cards) { cards, path, id in
            cards.dequeueConfiguredReusableCell(using: cell, for: path, item: id)
        }
    }

    private func fill(_ cell: ClipboardCell, with id: ClipboardItem.ID, at path: IndexPath) {
        guard let item = items?.first(where: { $0.id == id }) else { return }
        let mark: ClipboardCell.Mark? =
            keeper?.isReady(id) == true ? .ready : keeper?.order(of: id).map { .added($0) }
        let isPicture = item.content == .picture
        // Very large text needs the whole width, and a picture that fills it would be a stripe.
        cell.show(ClipboardCard(item, now: .now), as: isPicture && hasLargeText ? .row : form, mark: mark)
        if isPicture { cell.showPicture(of: id) { [keeper] in await keeper?.smallPicture(of: id) } }
        cell.isSetBack = held != nil && held != id
        cell.accessibilityIdentifier = "clip-\(path.item)"
        cell.accessibilityCustomActions = CardAction.all(for: item).map { action in
            UIAccessibilityCustomAction(name: action.title) { [weak self] _ in
                self?.perform(action, on: id)
                return true
            }
        }
    }

    private func showCards() {
        retry?.cancel()
        // Before anything moves, so that a card that was just pinned says so on its way.
        showVisibleCards()
        let ids = items?.map(\.id) ?? []
        let old = source.snapshot().itemIdentifiers
        guard ids != old else { return }
        // A card must not move away under a finger that is about to choose it.
        guard !cards.isTracking, held == nil else {
            retry = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { self?.showCards() }
            }
            return
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, ClipboardItem.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids)
        let isAnimated = !old.isEmpty && window != nil && !Motion.isReduced
        source.apply(snapshot, animatingDifferences: isAnimated) { [weak self] in
            // The others have moved, and their identifiers count the places.
            self?.showVisibleCards()
        }
        // Brings a new card into sight. It comes after the pinned ones. A panel that opens shows its beginning.
        guard !old.isEmpty, keeper?.isOpening == false, let new = ids.firstIndex(where: { !old.contains($0) })
        else { return }
        let path = IndexPath(item: new, section: 0)
        if let frame = cards.layoutAttributesForItem(at: path)?.frame, !cards.bounds.contains(frame) {
            cards.scrollToItem(at: path, at: .centeredVertically, animated: isAnimated)
        }
    }

    private func showVisibleCards() {
        for path in cards.indexPathsForVisibleItems {
            guard let cell = cards.cellForItem(at: path) as? ClipboardCell,
                let id = source.itemIdentifier(for: path)
            else { continue }
            fill(cell, with: id, at: path)
        }
    }

    private func use(_ id: ClipboardItem.ID) {
        // It may have been erased a moment ago.
        guard let keeper, let item = keeper.item(id) else { return }
        switch item.content {
        case .text(let text):
            onText?(text)
            keeper.add(id)
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Inserted"))
        case .picture:
            Task { [weak self] in
                let isDone = await keeper.makeReady(id)
                self?.onFeel?(isDone ? .clipInserted : .failed)
                self?.report(isDone, ClipboardNoteLook.pasteIt)
            }
        }
    }

    // MARK: Holding a card

    private func card(at point: CGPoint) -> (cell: ClipboardCell, item: ClipboardItem)? {
        guard !cards.isHidden, cards.frame.contains(point),
            let path = cards.indexPathForItem(at: convert(point, to: cards)),
            let cell = cards.cellForItem(at: path) as? ClipboardCell,
            let id = source.itemIdentifier(for: path), let item = items?.first(where: { $0.id == id })
        else { return nil }
        return (cell, item)
    }

    @objc private func hold(_ recognizer: UILongPressGestureRecognizer) {
        holdRow.follow(recognizer) { finger in
            guard let (cell, item) = card(at: recognizer.location(in: self)) else { return }
            let (id, actions) = (item.id, CardAction.all(for: item))
            // Before the Row opens, because everything else steps back then.
            held = id
            holdRow.open(
                actions.enumerated().map { $1.item(at: $0) },
                above: part(of: cell, at: recognizer.location(in: cell).x), of: cell, finger: finger,
                metrics: metrics, itemSize: Self.actionSize
            ) { [weak self] in
                self?.perform(actions[$0], on: id)
            }
        }
    }

    /// The Row opens over the finger, and a row of the list is much wider than that.
    private func part(of cell: ClipboardCell, at x: CGFloat) -> CGRect {
        var part = cell.bounds
        part.size.width = min(part.width, 2 * Self.actionSize.width)
        part.origin.x = max(0, min(x - part.width / 2, cell.bounds.width - part.width))
        return part
    }

    /// While the Row is open, everything but the held card is half as strong.
    func setBack(_ isBack: Bool) {
        if !isBack { held = nil }
        for view in [head, keys, note] { view.alpha = isBack ? 0.5 : 1 }
        for path in cards.indexPathsForVisibleItems {
            (cards.cellForItem(at: path) as? ClipboardCell)?.isSetBack =
                isBack && source.itemIdentifier(for: path) != held
        }
    }

    private func perform(_ action: CardAction, on id: ClipboardItem.ID) {
        Task { [weak self, keeper] in
            guard let keeper else { return }
            let isDone =
                switch action {
                case .pin: await keeper.pin(id)
                case .unpin: await keeper.pin(id, false)
                case .delete: await keeper.erase(id)
                }
            // Choosing in the Row is silent, as with a held letter, and the cards show what has happened.
            if !isDone { self?.onFeel?(.failed) }
            self?.report(isDone, action.done)
        }
    }

    private func eraseAll() {
        Task { [weak self, keeper] in
            guard let keeper else { return }
            let isDone = await keeper.eraseAll()
            self?.onFeel?(isDone ? .clipsErased : .failed)
            self?.report(isDone, CardAction.delete.done)
        }
    }

    /// The line below the cards says why something did not work.
    private func report(_ isDone: Bool, _ done: String) {
        guard let words = isDone ? done : reasonForFailure else { return }
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    /// Nil if the clipboard has closed meanwhile, or cannot be read.
    private var reasonForFailure: String? {
        guard let keeper else { return nil }
        switch keeper.note {
        case .notErased, .tooManyPinned, .notPinned, .notUnpinned, .pictureNotReady:
            return look(of: keeper).text
        case .lifetime, .added, .lastCopy, .pictureReady:
            // Another keyboard has erased it, or its time was over.
            guard case .items = keeper.content else { return nil }
            return String(localized: "This copy is no longer there")
        }
    }

    // MARK: The note

    private func look(of keeper: ClipboardKeeper) -> ClipboardNoteLook {
        ClipboardNoteLook(
            keeper.note, lifetime: keeper.lifetime, appName: appName, canOpenApp: canOpenApp)
    }

    private func tapNote() {
        guard let keeper else { return }
        if keeper.note == .lastCopy(.asksEachTime) {
            onShortcut?(.page(.clipboard))
        } else {
            Task { await keeper.tapNote() }
        }
    }

    private func updateNote(isShown: Bool) {
        note.isHidden = !isShown
        guard isShown, let keeper else { return }
        let look = look(of: keeper)
        note.setTitle(look.text, size: look.size, max: look.size + 3, weight: look.weight)
        note.configuration?.titleAlignment = .center
        // Two lines, where the words need them.
        note.configuration?.titleLineBreakMode = .byWordWrapping
        note.configuration?.contentInsets = .init(top: 0, leading: 6, bottom: 0, trailing: 6)
        note.configuration?.baseForegroundColor = look.color
        note.setShape(cornerRadius: 10, inset: metrics.rowGap / 2, sideInset: 3)
        note.setFill(look.isButton ? Theme.accentSoft : .clear, pressed: Theme.toolPressed)
        note.isUserInteractionEnabled = look.isButton
        note.accessibilityTraits = look.isButton ? .button : .staticText
    }

    override func accessibilityPerformEscape() -> Bool {
        onClose?()
        return true
    }
}

extension ClipboardView: UICollectionViewDelegate {
    func collectionView(_ collection: UICollectionView, didSelectItemAt path: IndexPath) {
        collection.deselectItem(at: path, animated: false)
        if let id = source.itemIdentifier(for: path) { use(id) }
    }

    /// iOS can show a card again without making it anew, and that one has lost its picture.
    func collectionView(
        _ collection: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath
    ) {
        guard let cell = cell as? ClipboardCell, let id = source.itemIdentifier(for: path) else { return }
        fill(cell, with: id, at: path)
    }

    /// No picture stays in memory for a card that nobody sees.
    func collectionView(
        _ collection: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt path: IndexPath
    ) {
        (cell as? ClipboardCell)?.dropPicture()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        line.alpha = min(1, max(0, scrollView.contentOffset.y / 8))
    }
}

extension ClipboardView: UIGestureRecognizerDelegate {
    /// Only a finger on a card can hold it. Saying no once the time is up would be too late: on an iPhone, iOS has then
    /// taken the touch away from a held delete, for example.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        card(at: touch.location(in: self)) != nil
    }
}

/// What holding a card offers, and VoiceOver as actions.
private enum CardAction {
    case pin
    case unpin
    case delete

    /// From left to right.
    static func all(for item: ClipboardItem) -> [CardAction] { [item.isPinned ? .unpin : .pin, .delete] }

    var title: String {
        switch self {
        case .pin: String(localized: "Pin")
        case .unpin: String(localized: "Unpin")
        case .delete: String(localized: "Delete")
        }
    }

    /// What VoiceOver says when it has happened.
    var done: String {
        switch self {
        case .pin: String(localized: "Pinned")
        case .unpin: String(localized: "Unpinned")
        case .delete: String(localized: "Deleted")
        }
    }

    func item(at place: Int) -> HoldItem {
        let symbol =
            switch self {
            case .pin: "pin"
            case .unpin: "pin.slash"
            case .delete: "trash"
            }
        return HoldItem(
            title: title, symbol: symbol, spoken: title, place: place, isDestructive: self == .delete)
    }
}

/// A new card slides in from the left, a deleted one shrinks away, and the others move to their new places.
private final class ClipboardCardsLayout: UICollectionViewFlowLayout {
    private var added: Set<IndexPath> = []
    private var removed: Set<IndexPath> = []

    override func prepare(forCollectionViewUpdates updates: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updates)
        added = Set(updates.filter { $0.updateAction == .insert }.compactMap(\.indexPathAfterUpdate))
        removed = Set(updates.filter { $0.updateAction == .delete }.compactMap(\.indexPathBeforeUpdate))
    }

    override func finalizeCollectionViewUpdates() {
        super.finalizeCollectionViewUpdates()
        (added, removed) = ([], [])
    }

    override func initialLayoutAttributesForAppearingItem(at path: IndexPath)
        -> UICollectionViewLayoutAttributes?
    {
        let attributes = super.initialLayoutAttributesForAppearingItem(at: path)
        guard added.contains(path) else { return attributes }
        return changed(attributes, to: CGAffineTransform(translationX: -40, y: 0))
    }

    override func finalLayoutAttributesForDisappearingItem(at path: IndexPath)
        -> UICollectionViewLayoutAttributes?
    {
        let attributes = super.finalLayoutAttributesForDisappearingItem(at: path)
        guard removed.contains(path) else { return attributes }
        return changed(attributes, to: CGAffineTransform(scaleX: 0.85, y: 0.85))
    }

    /// iOS may use the same attributes elsewhere, so this changes a copy.
    private func changed(_ attributes: UICollectionViewLayoutAttributes?, to transform: CGAffineTransform)
        -> UICollectionViewLayoutAttributes?
    {
        let copy = attributes?.copy() as? UICollectionViewLayoutAttributes
        copy?.alpha = 0
        copy?.transform = transform
        return copy
    }
}

/// The words between ABC and Return, and how much they stand out.
private struct ClipboardNoteLook {
    let text: String
    var size: CGFloat = 11.5
    var weight = UIFont.Weight.regular
    var color = Theme.mutedText
    /// Something can be done about it.
    var isButton = false

    /// iOS lets a keyboard type nothing but text, so this step stays with the user.
    static var pasteIt: String { String(localized: "Tap the field, then Paste") }

    init(
        _ note: ClipboardKeeper.Note, lifetime: ClipboardOptions.Lifetime, appName: String, canOpenApp: Bool
    ) {
        switch note {
        case .lifetime: text = String(localized: "Kept for \(lifetime.words), on this iPhone")
        case .added(let count):
            text = String(localized: "\(count) added")
            (size, weight, color) = (13, .semibold, Theme.accentText)
        case .notErased:
            text = String(localized: "\(appName) could not finish deleting. Try again")
            isButton = true
        case .tooManyPinned:
            text = String(
                localized: "\(ClipboardClient.maxPinned) copies are pinned already. Unpin one first.")
            color = Theme.secondaryText
        case .notPinned:
            text = String(localized: "\(appName) could not pin this copy")
            color = Theme.secondaryText
        case .notUnpinned:
            text = String(localized: "\(appName) could not unpin this copy")
            color = Theme.secondaryText
        case .pictureReady:
            text = Self.pasteIt
            (size, weight, color) = (13, .semibold, Theme.accentText)
        case .pictureNotReady:
            text = String(localized: "\(appName) could not open this picture")
            color = Theme.secondaryText
        case .lastCopy(let note):
            switch note {
            case .newCopy: text = String(localized: "New copy. Add it")
            case .lastCopy: text = String(localized: "Add the last copy")
            case .asksEachTime:
                text =
                    canOpenApp
                    ? String(localized: "iOS asks each time. Stop that")
                    : String(localized: "iOS asks each time. \(appName) says how to stop that.")
            case .refused:
                text = String(localized: "iOS did not let \(appName) read the last copy. Try again")
            case .notKept: text = String(localized: "\(appName) could not keep the last copy. Try again")
            case .secret: text = String(localized: "The last copy is marked as secret, so it is not kept")
            case .tooLong: text = String(localized: "The last copy is too long to keep")
            case .tooLargePicture: text = String(localized: "The last picture is too large to keep")
            case .damagedPicture:
                text = String(localized: "The last picture cannot be opened, so it is not kept")
            case .noRoom: text = String(localized: "No room left. Unpin a picture, then try again")
            case .otherKind: text = String(localized: "Only text, links and pictures are kept")
            }
            isButton = note.offersToRead || (note == .asksEachTime && canOpenApp)
            color = Theme.secondaryText
        }
        if isButton { (size, weight, color) = (12, .semibold, Theme.accentText) }
    }
}
