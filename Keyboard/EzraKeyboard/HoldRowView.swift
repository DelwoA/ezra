import EzraFormatting
import EzraIPC
import UIKit

/// The Row: one straight bar above a held key or emoji. The finger slides to an item, and letting go chooses it.
///
/// The keyboard has one, in front of everything else. The view that was held opens it and passes on what its finger
/// does, and `HoldMenu` decides what that means. While the Row is open, other fingers land here. Closed, this is an
/// empty hidden view.
final class HoldRowView: UIView {
    var onFeel: ((KeyboardFeedback.Event) -> Void)?
    /// What is behind the bar steps back while it is open.
    var onOpenChange: ((Bool) -> Void)?

    private var menu: HoldMenu?
    /// From left to right.
    private var items: [String] = []
    private var pick: ((String) -> Void)?
    private weak var source: UIView?

    private static let cornerRadius: CGFloat = 15
    private static let highlightInset: CGFloat = 4
    /// How much of the bar is there when it starts to open.
    private static let firstWidth: CGFloat = 40
    private static let opening: TimeInterval = 0.24

    private let bar = UIView()
    /// Cuts the items off while the bar opens. A plain rectangle costs no extra drawing, and nothing in it reaches the
    /// round corners.
    private let content = UIView()
    private let edge = CAShapeLayer()
    private let highlight = UIView()
    private var labels: [UILabel] = []
    private var closing: UIViewPropertyAnimator?

    init() {
        super.init(frame: .zero)
        isHidden = true
        accessibilityViewIsModal = true
        // Without this, a fade would first draw the bar and its items into another layer.
        layer.allowsGroupOpacity = false
        bar.layer.allowsGroupOpacity = false
        bar.isUserInteractionEnabled = false
        bar.backgroundColor = Theme.menu
        bar.layer.cornerRadius = Self.cornerRadius
        bar.layer.shadowOffset = CGSize(width: 0, height: 8)
        bar.layer.shadowRadius = 11
        bar.layer.shadowOpacity = 1
        content.clipsToBounds = true
        highlight.backgroundColor = Theme.accent
        highlight.layer.cornerRadius = Self.cornerRadius - Self.highlightInset
        highlight.alpha = 0
        content.layer.addSublayer(edge)
        content.addSubview(highlight)
        bar.addSubview(content)
        addSubview(bar)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: What the held view calls

    /// - Parameters:
    ///   - offer: what is held, and what else it types.
    ///   - frame: the place of what is held, in the view that was held.
    ///   - finger: where it is, in this view.
    ///   - title: how an item looks. Shift makes a capital of a letter, for example.
    ///   - pick: gets the chosen item. It is not called if the finger chooses nothing.
    func open(
        _ offer: KeyMenu, above frame: CGRect, of source: UIView, finger: CGPoint, metrics: KeyboardMetrics,
        title: (String) -> String = { $0 }, pick: @escaping (String) -> Void
    ) {
        onFeel?(.menuOpened)
        let key = source.convert(frame, to: self)
        let row = HoldRow(
            count: offer.count, above: key, width: bounds.width, sideMargin: metrics.rowMargin,
            itemSize: metrics.rowItem)
        let menu = HoldMenu(row: row, hasPlainItem: offer.plain != nil, finger: finger)
        let items = offer.items(plainAt: row.itemAboveKey)
        let titles = items.map(title)
        // The last one may still be fading.
        closing?.stopAnimation(true)
        empty()
        self.menu = menu
        self.items = items
        self.source = source
        self.pick = pick
        for (index, title) in titles.enumerated() {
            let label = UILabel(frame: row.itemFrame(index))
            label.font = .keyboard(24, max: 30, for: traitCollection)
            label.textAlignment = .center
            label.text = title
            content.addSubview(label)
            labels.append(label)
        }
        accessibilityElements = makeAccessibilityElements(for: titles, in: row)
        superview?.bringSubviewToFront(self)
        alpha = 1
        isHidden = false
        showChosen()
        reveal(row, fromRight: key.midX > row.frame.midX)
        if !Motion.isReduced { layer.showPulse(at: CGPoint(x: key.midX, y: key.midY), for: traitCollection) }
        onOpenChange?(true)
    }

    /// The finger that opened it moved.
    func slide(to point: CGPoint) {
        if menu?.isHeld == true { follow(point) }
    }

    /// The finger that opened it lifted.
    func letGo() {
        if menu?.isHeld == true { release() }
    }

    /// Closes the Row under the finger that opened it, and returns what was chosen so far. The caller types that. Nil
    /// if nothing was chosen, or if nobody holds the Row.
    func take() -> String? {
        guard let menu, menu.isHeld else { return nil }
        close()
        return menu.chosen.map { items[$0] }
    }

    /// Chooses nothing, and the finger feels nothing.
    func close(animated: Bool = true) {
        guard let menu else { return }
        self.menu = nil
        pick = nil
        source = nil
        onOpenChange?(false)
        // VoiceOver was in here.
        if !menu.isHeld { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        guard animated else { return empty() }
        closing = Motion.ease(0.13) {
            self.alpha = 0
        } completion: { [weak self] in
            self?.empty()
        }
    }

    /// Nothing of a closed Row stays.
    private func empty() {
        closing = nil
        isHidden = true
        accessibilityElements = nil
        for label in labels { label.removeFromSuperview() }
        labels = []
        for layer in [bar.layer, content.layer, highlight.layer] { layer.removeAllAnimations() }
        highlight.alpha = 0
    }

    // MARK: The other fingers

    /// The next letter in fast typing belongs to the keys, which then type what was chosen here first.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let menu else { return nil }
        if menu.nextFingerTypes, let source, source.bounds.contains(convert(point, to: source)) { return nil }
        return super.hitTest(point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // While a letter is held, a finger beside the keys means nothing. The buttons there are behind the Row.
        guard let touch = touches.first, menu?.nextFingerTypes == false else { return }
        chosenChanged(isOnItem: menu?.land(at: touch.location(in: self)) == true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first, menu?.isHeld == false { follow(touch.location(in: self)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if menu?.isHeld == false { release() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if menu?.isHeld == false { close() }
    }

    // MARK: The steps

    private func follow(_ point: CGPoint) {
        let previous = menu?.chosen
        let isOnItem = menu?.slide(to: point) == true
        if menu?.chosen != previous { chosenChanged(isOnItem: isOnItem) }
    }

    private func chosenChanged(isOnItem: Bool) {
        if isOnItem { onFeel?(.menuItem) }
        showChosen()
        // Someone who holds with VoiceOver on cannot see where the finger is.
        guard isOnItem, let chosen = menu?.chosen else { return }
        let spoken = NSAttributedString.spokenCharacter(labels[chosen].text ?? "")
        UIAccessibility.post(notification: .announcement, argument: spoken)
    }

    private func release() {
        switch menu?.letGo() {
        case .choose(let index): choose(index)
        case .stayOpen:
            UIAccessibility.post(notification: .screenChanged, argument: accessibilityElements?.first)
        case .cancel:
            onFeel?(.menuCancelled)
            close()
        case nil: break
        }
    }

    private func choose(_ index: Int) {
        // Before the text, as with every key.
        onFeel?(.menuChosen)
        let pick = pick
        close()
        pick?(items[index])
    }

    // MARK: Drawing

    private func showChosen() {
        guard let menu else { return }
        for (index, label) in labels.enumerated() {
            label.textColor = index == menu.chosen ? Theme.onAccent : Theme.text
        }
        guard let chosen = menu.chosen else {
            Motion.ease(0.12) { self.highlight.alpha = 0 }
            return
        }
        let frame = menu.row.itemFrame(chosen).insetBy(dx: Self.highlightInset, dy: Self.highlightInset)
        if highlight.alpha > 0, !Motion.isReduced {
            Motion.spring(Self.opening) { self.highlight.frame = frame }
        } else {
            // There is no item it could come from.
            highlight.frame = frame
            Motion.ease(0.12) { self.highlight.alpha = 1 }
        }
    }

    /// The bar opens from the side of the finger.
    private func reveal(_ row: HoldRow, fromRight: Bool) {
        let all = CGRect(origin: .zero, size: row.frame.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.path = UIBezierPath.topEdge(of: all, cornerRadius: Self.cornerRadius, thickness: 0.75).cgPath
        edge.fillColor = Theme.menuEdge.resolvedColor(with: traitCollection).cgColor
        bar.layer.shadowColor = Theme.menuShadow.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()

        bar.alpha = 0
        if !Motion.isReduced {
            let x = fromRight ? all.width - Self.firstWidth : 0
            show(CGRect(x: x, y: 0, width: Self.firstWidth, height: all.height), of: row)
            let growth = CABasicAnimation(keyPath: "shadowPath")
            growth.fromValue = bar.layer.shadowPath
            growth.duration = Self.opening
            growth.timingFunction = Motion.easing
            bar.layer.add(growth, forKey: nil)
        } else {
            show(all, of: row)
        }
        Motion.ease(Self.opening) {
            self.bar.alpha = 1
            self.show(all, of: row)
        }
    }

    /// Shows this part of the bar. The items do not move.
    private func show(_ part: CGRect, of row: HoldRow) {
        bar.frame = part.offsetBy(dx: row.frame.minX, dy: row.frame.minY)
        content.frame = bar.bounds
        content.bounds.origin.x = part.minX
        // With a path, iOS does not have to look at the pixels to know the shape of the shadow.
        bar.layer.shadowPath = UIBezierPath(roundedRect: bar.bounds, cornerRadius: Self.cornerRadius).cgPath
    }

    // MARK: Accessibility

    /// A Row that stays open can be used like any row of buttons.
    private func makeAccessibilityElements(for titles: [String], in row: HoldRow) -> [Any] {
        let elements = titles.enumerated().map { index, title in
            let element = KeyElement(accessibilityContainer: self)
            element.accessibilityFrameInContainerSpace =
                row.itemFrame(index).offsetBy(dx: row.frame.minX, dy: row.frame.minY)
            element.accessibilityTraits = .keyboardKey
            element.accessibilityAttributedLabel = .spokenCharacter(title)
            element.accessibilityIdentifier = "row-\(title)"
            element.activate = { [weak self] in self?.choose(index) }
            return element
        }
        // For everyone who cannot tap beside the bar.
        let close = KeyElement(accessibilityContainer: self)
        close.accessibilityFrameInContainerSpace = bounds
        close.accessibilityTraits = .button
        close.accessibilityLabel = String(localized: "Close")
        close.accessibilityIdentifier = "row-close"
        close.activate = { [weak self] in self?.close() }
        return elements + [close]
    }

    override func accessibilityPerformEscape() -> Bool {
        guard menu != nil else { return false }
        close()
        return true
    }
}
