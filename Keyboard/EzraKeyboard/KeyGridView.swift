import EzraFormatting
import UIKit

/// Draws the keys of one layout and finds touches itself. One view instead of thirty keeps memory low.
///
/// A key press draws only that key again. The rest of the picture stays.
final class KeyGridView: UIView {
    var onKey: ((Key) -> Void)?
    /// A held delete key. The number counts repeats, starting at 1.
    var onDeleteRepeat: ((Int) -> Void)?
    /// A quick swipe to the left that started on delete.
    var onDeleteWord: (() -> Void)?
    /// The space bar was held, and is a trackpad until the finger lifts.
    var onCursorStart: (() -> Void)?
    /// By how many characters. Negative is to the left.
    var onCursorMove: ((Int) -> Void)?
    /// A finger landed on this key. Always before the text changes.
    var onTouchDown: ((Key) -> Void)?
    /// VoiceOver's way to caps lock, which otherwise needs two quick taps.
    var onCapsLock: (() -> Void)?

    var layout: KeyLayout { didSet { rebuild() } }
    var shift = ShiftState.Mode.off { didSet { if shift != oldValue { rebuild() } } }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { rebuild() } } }
    /// Return sends, searches or goes somewhere, so it stands out.
    var isReturnAccented = false { didSet { if isReturnAccented != oldValue { setNeedsDisplay() } } }
    var metrics = KeyboardMetrics.upright { didSet { if metrics != oldValue { rebuild() } } }
    /// Printed on the space bar. VoiceOver still says "space".
    private let spaceTitle: String

    /// A real control on top of its key, because iOS wants its touches. Hidden when iOS shows its own globe.
    private let globeControl: UIControl?
    /// Where a held key shows what else it types.
    private let holdRow: HoldRowView
    private var slots: [KeyLayout.Slot] = []
    /// Fingers that are down, oldest first, with the key under each.
    private var presses: [(touch: UITouch, key: Key, start: CGPoint)] = []
    /// The keys that are drawn as pressed.
    private var pressedKeys: Set<Key> = []
    private var deleteTimer: Timer?
    private var deleteTicks = 0
    /// Runs while the newest finger may be about to hold its key.
    private var holdTimer: Timer?
    /// The finger that opened the Row, and what the Row offers it.
    private var rowFinger: (touch: UITouch, items: [String])?
    /// While the space bar is a trackpad. No other key reacts then.
    private var trackpad: (touch: UITouch, cursor: SpaceCursor)?
    /// Made with the first key that needs it, and moved from key to key.
    private var popup: KeyPopup?
    private var laidOutSize = CGSize.zero

    init(layout: KeyLayout, spaceTitle: String, globeControl: UIControl?, holdRow: HoldRowView) {
        self.layout = layout
        self.spaceTitle = spaceTitle
        self.globeControl = globeControl
        self.holdRow = holdRow
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
        // Without this, a fade would first draw the keys and the globe into another layer.
        layer.allowsGroupOpacity = false
        if let globeControl {
            addSubview(globeControl)
            // iOS gets these touches, and the key under the button still has to look pressed.
            globeControl.addAction(
                UIAction { [weak self] _ in self?.setPressed(.globe, true) }, for: .touchDown)
            globeControl.addAction(
                UIAction { [weak self] _ in self?.setPressed(.globe, false) },
                for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        }
        let traits: [UITrait] = [
            UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
            UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self,
        ]
        registerForTraitChanges(traits) { (view: KeyGridView, _) in view.setNeedsDisplay() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if laidOutSize != bounds.size { rebuild() }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { releaseAll() }
    }

    /// iOS is short of memory. The next key makes a new one.
    func releasePopup() {
        popup?.removeFromSuperview()
        popup = nil
    }

    private func rebuild() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let hasFinger = closeRow()
        laidOutSize = bounds.size
        slots = layout.slots(in: bounds.size, lineSpacing: metrics.rowGap, margin: metrics.margin)
        let globeSlot = slots.first { $0.key == .globe }
        // A button draws its symbol even in an empty frame, so without a globe key it has to be hidden.
        globeControl?.isHidden = globeSlot == nil
        globeControl?.frame = globeSlot?.touchFrame ?? .zero
        accessibilityElements = makeAccessibilityElements()
        setNeedsDisplay()
        if hasFinger { pressesChanged() }
    }

    // MARK: Drawing

    /// How far the shadow of a key goes.
    private static let shadowReach: CGFloat = 10

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let slots = slots.filter { reach(of: $0).intersects(rect) }
        drawShadows(of: slots, in: context)
        for slot in slots { draw(slot, in: context) }
    }

    private func reach(of slot: KeyLayout.Slot) -> CGRect {
        slot.frame.insetBy(dx: -Self.shadowReach, dy: -Self.shadowReach)
    }

    private func setNeedsDisplay(_ key: Key) {
        guard let slot = slots.first(where: { $0.key == key }) else { return }
        setNeedsDisplay(reach(of: slot))
    }

    private func path(_ frames: [CGRect]) -> UIBezierPath {
        let path = UIBezierPath()
        for frame in frames {
            path.append(UIBezierPath(roundedRect: frame, cornerRadius: metrics.cornerRadius))
        }
        return path
    }

    /// One shadow for the keys of a row together. One for each key would take longer, and one for the whole keyboard
    /// needs a buffer as large as the keyboard while it is drawn, up to 4 MB.
    private func drawShadows(of slots: [KeyLayout.Slot], in context: CGContext) {
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: 3), blur: 6,
            color: Theme.keyShadow.resolvedColor(with: traitCollection).cgColor)
        Theme.key.bottom.setFill()
        for row in Dictionary(grouping: slots, by: \.frame.minY).values {
            // The keys cover this later, and half a point less leaves nothing of it at the edges.
            path(row.map { $0.frame.insetBy(dx: 0.5, dy: 0.5) }).fill()
        }
        context.restoreGState()
        Theme.keyLine.setFill()
        path(slots.map { $0.frame.offsetBy(dx: 0, dy: 1) }).fill()
    }

    private func draw(_ slot: KeyLayout.Slot, in context: CGContext) {
        let look = look(of: slot.key, isPressed: pressedKeys.contains(slot.key))
        context.saveGState()
        path([slot.frame]).addClip()
        let colors = look.fill.colors(for: traitCollection)
        if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
            context.drawLinearGradient(
                gradient, start: slot.frame.origin, end: CGPoint(x: slot.frame.minX, y: slot.frame.maxY),
                options: [])
        }
        context.restoreGState()
        look.edge.setFill()
        UIBezierPath.topEdge(of: slot.frame, cornerRadius: metrics.cornerRadius, thickness: 0.75).fill()

        // While the space bar is a trackpad, it says so, and the letters step back.
        let isTrackpad = trackpad != nil
        let ink = isTrackpad ? look.ink.withAlphaComponent(0.14) : look.ink
        if let name = symbolName(for: slot.key) {
            drawSymbol(name, color: ink, in: slot.frame)
        } else if slot.key == .space {
            drawText(
                isTrackpad ? String(localized: "Slide to move") : spaceTitle,
                font: .keyboard(13, max: 19, weight: .medium, for: traitCollection),
                color: isTrackpad ? Theme.accentText : Theme.secondaryText, in: slot.frame)
        } else if slot.key != .globe {
            let font: UIFont =
                slot.key.isCharacter
                ? .keyboard(23, max: 30, for: traitCollection)
                : .keyboard(
                    16, max: 22, weight: isAccented(slot.key) ? .semibold : .medium, for: traitCollection)
            drawText(title(for: slot.key), font: font, color: ink, in: slot.frame)
        }
    }

    private func isAccented(_ key: Key) -> Bool { key == .enter && isReturnAccented }

    private func look(of key: Key, isPressed: Bool) -> (fill: Theme.Fill, edge: UIColor, ink: UIColor) {
        if isAccented(key) {
            let color = isPressed ? Theme.accentPressed : Theme.accent
            return (.init(color), Theme.functionKeyEdge, Theme.onAccent)
        }
        if key.isCharacter || key == .space {
            return (isPressed ? .init(Theme.keyPressed) : Theme.key, Theme.keyEdge, Theme.text)
        }
        if key == .shift, shift != .off, !isPressed {
            return (.init(Theme.shiftOn), Theme.functionKeyEdge, Theme.onShift)
        }
        let fill = isPressed ? .init(Theme.functionKeyPressed) : Theme.functionKey
        return (fill, Theme.functionKeyEdge, Theme.text)
    }

    private func drawSymbol(_ name: String, color: UIColor, in frame: CGRect) {
        // The number and not the font, because a symbol made from the font grows with the text size a second time.
        let configuration = UIImage.SymbolConfiguration(
            pointSize: UIFont.keyboard(18, max: 24, for: traitCollection).pointSize,
            weight: traitCollection.legibilityWeight == .bold ? .semibold : .regular)
        guard
            let image = UIImage(systemName: name, withConfiguration: configuration)?
                .withTintColor(color, renderingMode: .alwaysOriginal)
        else { return }
        image.draw(
            at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
    }

    private func drawText(_ text: String, font: UIFont, color: UIColor, in frame: CGRect) {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        var measured = text.size(withAttributes: attributes)
        // Keys keep their size, so a long word such as "continue" shrinks until it fits.
        let scale = (frame.width - 4) / measured.width
        if scale < 1 {
            attributes[.font] = font.withSize(font.pointSize * scale)
            measured = text.size(withAttributes: attributes)
        }
        text.draw(
            at: CGPoint(x: frame.midX - measured.width / 2, y: frame.midY - measured.height / 2),
            withAttributes: attributes)
    }

    private func title(for key: Key) -> String {
        switch key {
        case .character(let text): shift.apply(to: text)
        case .space: String(localized: "space")
        case .enter: returnTitle
        case .layer(.letters): String(localized: "ABC")
        case .layer(.numbers): "123"
        case .layer(.symbols): "#+="
        case .shift, .delete, .globe: ""
        }
    }

    private func symbolName(for key: Key) -> String? {
        switch key {
        case .shift:
            switch shift {
            case .off: "shift"
            case .nextLetter: "shift.fill"
            case .locked: "capslock.fill"
            }
        case .delete: "delete.left"
        case .character, .space, .enter, .layer, .globe: nil
        }
    }

    // MARK: Touches

    private func key(at point: CGPoint) -> Key? {
        // A finger that slid just outside still counts for the nearest key.
        let inside = CGPoint(
            x: min(max(point.x, 0), bounds.width - 0.5), y: min(max(point.y, 0), bounds.height - 0.5))
        return slots.first { $0.touchFrame.contains(inside) }?.key
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches where trackpad == nil {
            let point = touch.location(in: self)
            guard let key = key(at: point) else { continue }
            // In fast typing a letter can be held so long that its Row opens. The next finger types it.
            let held = presses.map(\.key) + [takeFromRow()].compactMap(\.self)
            presses.removeAll { $0.key.typesOnRelease }
            presses.append((touch, key, point))
            KeyLanding.land(on: key, held: held, feel: { onTouchDown?($0) }, type: { onKey?($0) })
            if key == .delete { startDeleting() }
            waitForHold(on: key, hasLanded: true)
        }
        pressesChanged(hasLanded: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            if trackpad?.touch == touch {
                let steps = trackpad?.cursor.move(to: point.x) ?? 0
                if steps != 0 { onCursorMove?(steps) }
                continue
            }
            if rowFinger?.touch == touch {
                holdRow.slide(to: touch.location(in: holdRow))
                continue
            }
            guard let index = presses.firstIndex(where: { $0.touch == touch }) else { continue }
            let press = presses[index]
            if press.key == .delete, deleteTimer != nil, deleteTicks == 0,
                point.x < press.start.x - Self.deleteWordDistance
            {
                stopDeleting()
                onDeleteWord?()
                continue
            }
            guard let key = key(at: point), key != press.key else { continue }
            // A swipe to the left also leaves the delete key, and is not over yet.
            if press.key == .delete, point.x >= press.start.x || deleteTicks > 0 { stopDeleting() }
            // Sliding changes the letter. It never starts shift or delete.
            if press.key.typesOnRelease, key.typesOnRelease {
                presses[index].key = key
                pressesChanged()
                waitForHold(on: key, hasLanded: false)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if trackpad?.touch == touch {
                trackpad = nil
                setNeedsDisplay()
                continue
            }
            if rowFinger?.touch == touch {
                rowFinger = nil
                holdRow.letGo()
                continue
            }
            guard let index = presses.firstIndex(where: { $0.touch == touch }) else { continue }
            let key = presses.remove(at: index).key
            if key == .delete { stopDeleting() }
            if key.typesOnRelease { onKey?(key) }
        }
        pressesChanged()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseAll()
    }

    private func releaseAll() {
        presses = []
        if trackpad != nil { setNeedsDisplay() }
        trackpad = nil
        stopDeleting()
        rowFinger = nil
        holdRow.close()
        pressesChanged()
    }

    /// - Parameter hasLanded: false for a finger that slid to another key or lifted.
    private func pressesChanged(hasLanded: Bool = false) {
        if !presses.contains(where: \.key.typesOnRelease) { stopWaiting() }
        let keys = Set(presses.map(\.key))
        for key in keys.symmetricDifference(pressedKeys) where key != .globe {
            setPressed(key, keys.contains(key))
        }
        guard let key = presses.last?.key, key.isCharacter,
            let slot = slots.first(where: { $0.key == key })
        else {
            popup?.isHidden = true
            return
        }
        let popup = popup ?? KeyPopup()
        if self.popup == nil {
            addSubview(popup)
            self.popup = popup
        }
        popup.show(
            title(for: key), above: slot.frame, height: metrics.popupHeight, in: bounds,
            font: .keyboard(31, max: 36, for: traitCollection), grows: hasLanded)
    }

    private func setPressed(_ key: Key, _ isPressed: Bool) {
        guard pressedKeys.contains(key) != isPressed else { return }
        if isPressed {
            pressedKeys.insert(key)
        } else {
            pressedKeys.remove(key)
            showRelease(of: key)
        }
        setNeedsDisplay(key)
    }

    /// A key that was let go is a little brighter for a moment. One plain layer, gone right after.
    private func showRelease(of key: Key) {
        guard window != nil, !Motion.isReduced else { return }
        guard let slot = slots.first(where: { $0.key == key }) else { return }
        let light = CALayer()
        light.frame = slot.frame
        light.cornerRadius = metrics.cornerRadius
        light.backgroundColor = Theme.keyReleased.resolvedColor(with: traitCollection).cgColor
        light.opacity = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { light.removeFromSuperlayer() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = 0.2
        light.add(fade, forKey: nil)
        layer.addSublayer(light)
        CATransaction.commit()
    }

    // MARK: Holding a key

    /// The space bar becomes a trackpad, and some keys open a Row. The others wait for nothing.
    ///
    /// - Parameter hasLanded: false for a finger that slid here from another key.
    private func waitForHold(on key: Key, hasLanded: Bool) {
        stopWaiting()
        let delay: TimeInterval
        if key == .space, hasLanded {
            delay = SpaceCursor.delay
        } else if layout.menu(for: key) != nil {
            delay = HoldMenu.delay
        } else {
            return
        }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.holdReached() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    /// A key that is still down then opens no Row and no trackpad. The controller calls this when a dictation starts:
    /// the keys stay for a moment while the listening sheet comes up, and a Row must not open in front of it.
    func stopWaiting() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    private func holdReached() {
        stopWaiting()
        guard let index = presses.lastIndex(where: \.key.typesOnRelease) else { return }
        let press = presses[index]
        if press.key == .space {
            startTrackpad(press.touch)
        } else if let menu = layout.menu(for: press.key),
            let slot = slots.first(where: { $0.key == press.key })
        {
            // From here on the Row decides what the finger types when it lifts. The key and its popup are done.
            presses.remove(at: index)
            pressesChanged()
            open(menu, above: slot.frame, under: press.touch)
        }
    }

    private func startTrackpad(_ touch: UITouch) {
        let x = touch.location(in: self).x
        trackpad = (touch, SpaceCursor(at: x))
        // The finger types no space when it lifts.
        presses = []
        pressesChanged()
        setNeedsDisplay()
        if !Motion.isReduced, let slot = slots.first(where: { $0.key == .space }) {
            layer.showPulse(at: CGPoint(x: x, y: slot.frame.midY), for: traitCollection)
        }
        onCursorStart?()
    }

    private func open(_ menu: KeyMenu, above frame: CGRect, under touch: UITouch) {
        let key = convert(frame, to: holdRow)
        let row = HoldRow(
            count: menu.count, above: key, width: holdRow.bounds.width, sideMargin: metrics.rowMargin,
            itemSize: metrics.rowItem)
        let items = menu.items(plainAt: row.itemAboveKey)
        rowFinger = (touch, items)
        holdRow.open(
            HoldMenu(row: row, hasPlainItem: menu.plain != nil, finger: touch.location(in: holdRow)),
            items: items.map(shift.apply(to:)), above: key, from: self
        ) { [weak self] in
            self?.onKey?(.character(items[$0]))
        }
    }

    /// Closes a Row that is under a finger. Returns what the finger had chosen, which it would have typed.
    private func takeFromRow() -> Key? {
        guard let items = rowFinger?.items else { return nil }
        rowFinger = nil
        return holdRow.take().map { .character(items[$0]) }
    }

    /// The keys change or move, for example because the phone turns. A finger in the Row then goes on as a finger on
    /// a key: it types one character when it lifts, which is what it had chosen only if it has not moved to another
    /// key since. Returns true if there is one.
    private func closeRow() -> Bool {
        // It may also stand open without a finger.
        defer { holdRow.close() }
        guard let touch = rowFinger?.touch, let key = takeFromRow() else { return false }
        presses.append((touch, key, touch.location(in: self)))
        return true
    }

    // MARK: Delete

    private static let deleteWordDistance: CGFloat = 28

    private func startDeleting() {
        stopDeleting()
        deleteTicks = 0
        let timer = Timer(
            fire: .now + DeleteRepeat.delay, interval: DeleteRepeat.interval, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.repeatDelete() }
        }
        RunLoop.main.add(timer, forMode: .common)
        deleteTimer = timer
    }

    private func repeatDelete() {
        deleteTicks += 1
        onDeleteRepeat?(deleteTicks)
    }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: Accessibility

    private func makeAccessibilityElements() -> [Any] {
        slots.map { slot in
            if slot.key == .globe, let globeControl { return globeControl }
            let element = KeyElement(accessibilityContainer: self)
            element.accessibilityFrameInContainerSpace = slot.frame
            element.accessibilityTraits = .keyboardKey
            let label = label(for: slot.key)
            element.accessibilityAttributedLabel =
                slot.key.isCharacter ? .spokenCharacter(label) : NSAttributedString(string: label)
            element.accessibilityHint = hint(for: slot.key)
            element.accessibilityIdentifier = identifier(for: slot.key)
            if slot.key == .shift, shift != .off { element.accessibilityTraits.insert(.selected) }
            element.activate = { [weak self] in
                self?.onTouchDown?(slot.key)
                self?.onKey?(slot.key)
            }
            element.makeActions = { [weak self] in self?.makeActions(for: slot.key) ?? [] }
            return element
        }
    }

    /// What two quick taps or a hold do, for people who cannot use those.
    private func makeActions(for key: Key) -> [UIAccessibilityCustomAction] {
        if key == .shift, shift != .locked {
            let lock = UIAccessibilityCustomAction(name: String(localized: "Caps lock")) { [weak self] _ in
                self?.onCapsLock?()
                return true
            }
            return [lock]
        }
        return (layout.menu(for: key)?.others ?? []).map { item in
            UIAccessibilityCustomAction(attributedName: .spokenCharacter(shift.apply(to: item))) {
                [weak self] _ in
                self?.onTouchDown?(.character(item))
                self?.onKey?(.character(item))
                return true
            }
        }
    }

    private func label(for key: Key) -> String {
        switch key {
        case .shift: shift == .locked ? String(localized: "Caps lock") : String(localized: "Shift")
        case .delete: String(localized: "Delete")
        case .globe: String(localized: "Next keyboard")
        case .layer(.letters): String(localized: "Letters")
        case .layer(.numbers): String(localized: "Numbers")
        case .layer(.symbols): String(localized: "Symbols")
        case .character, .space, .enter: title(for: key)
        }
    }

    private func hint(for key: Key) -> String? {
        switch key {
        case .shift:
            switch shift {
            case .off: String(localized: "Makes the next letter a capital")
            case .nextLetter, .locked: String(localized: "Turns capitals off")
            }
        case .delete: String(localized: "Deletes the character before the cursor")
        case .layer: String(localized: "Shows other keys")
        case .character, .space, .enter, .globe: nil
        }
    }

    private func identifier(for key: Key) -> String {
        switch key {
        case .character(let text): "key-\(text)"
        case .shift: "key-shift"
        case .delete: "key-delete"
        case .space: "key-space"
        case .enter: "key-return"
        case .globe: "globe-key"
        case .layer(.letters): "key-letters"
        case .layer(.numbers): "key-numbers"
        case .layer(.symbols): "key-symbols"
        }
    }
}

/// The letter above the finger. One small view for all keys.
private final class KeyPopup: UIView {
    private static let width: CGFloat = 50
    private static let cornerRadius: CGFloat = 12

    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var gradient: CAGradientLayer { layer as! CAGradientLayer }
    private let edge = CAShapeLayer()
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        isHidden = true
        gradient.cornerRadius = Self.cornerRadius
        layer.shadowOffset = CGSize(width: 0, height: 6)
        layer.shadowRadius = 8
        layer.shadowOpacity = 1
        label.textColor = Theme.text
        label.textAlignment = .center
        layer.addSublayer(edge)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(
        _ text: String, above key: CGRect, height: CGFloat, in bounds: CGRect, font: UIFont, grows: Bool
    ) {
        let size = CGSize(width: Self.width, height: height)
        let x = min(max(key.midX - size.width / 2, 2), bounds.width - size.width - 2)
        transform = .identity
        frame = CGRect(origin: CGPoint(x: x, y: key.minY + 1 - size.height), size: size)
        label.frame = self.bounds
        label.font = font
        label.text = text

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = Theme.popup.colors(for: traitCollection)
        layer.shadowColor = Theme.popupShadow.resolvedColor(with: traitCollection).cgColor
        // With a path, iOS does not have to look at the pixels to know the shape of the shadow.
        layer.shadowPath = UIBezierPath(roundedRect: self.bounds, cornerRadius: Self.cornerRadius).cgPath
        edge.path =
            UIBezierPath.topEdge(of: self.bounds, cornerRadius: Self.cornerRadius, thickness: 0.75).cgPath
        edge.fillColor = Theme.keyEdge.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()

        isHidden = false
        guard grows, !Motion.isReduced else { return }
        alpha = 0.4
        transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.86, y: 0.86)
        Motion.spring(0.13) {
            self.alpha = 1
            self.transform = .identity
        }
    }
}

final class KeyElement: UIAccessibilityElement {
    var activate: (() -> Void)?
    var makeActions: (() -> [UIAccessibilityCustomAction])?
    /// Made when VoiceOver asks, and not before: every change of shift makes new elements for all keys, in the middle
    /// of typing.
    private lazy var actions = makeActions?()

    override func accessibilityActivate() -> Bool {
        activate?()
        return true
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get { actions }
        set { actions = newValue }
    }
}

extension NSAttributedString {
    /// Without the attribute, VoiceOver can stay silent on a key such as the comma.
    static func spokenCharacter(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.accessibilitySpeechPunctuation: true])
    }
}

extension Key {
    var isCharacter: Bool { if case .character = self { true } else { false } }
}
