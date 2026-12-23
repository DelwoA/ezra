import EzraFormatting
import UIKit

/// Draws the keys of one layout and finds touches itself. One view instead of thirty keeps memory low.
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
    var onTouchDown: (() -> Void)?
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
    private var slots: [KeyLayout.Slot] = []
    /// Fingers that are down, oldest first, with the key under each.
    private var presses: [(touch: UITouch, key: Key, start: CGPoint)] = []
    private var deleteTimer: Timer?
    private var deleteTicks = 0
    private var spaceTimer: Timer?
    /// While the space bar is a trackpad. No other key reacts then.
    private var trackpad: (touch: UITouch, cursor: SpaceCursor)?
    /// Made with the first key that needs it, and moved from key to key.
    private var popup: KeyPopup?
    private var laidOutSize = CGSize.zero

    init(layout: KeyLayout, spaceTitle: String, globeControl: UIControl?) {
        self.layout = layout
        self.spaceTitle = spaceTitle
        self.globeControl = globeControl
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
        if let globeControl { addSubview(globeControl) }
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
        laidOutSize = bounds.size
        slots = layout.slots(in: bounds.size, lineSpacing: metrics.rowGap, margin: metrics.margin)
        let globeSlot = slots.first { $0.key == .globe }
        // A button draws its symbol even in an empty frame, so without a globe key it has to be hidden.
        globeControl?.isHidden = globeSlot == nil
        globeControl?.frame = globeSlot?.touchFrame ?? .zero
        accessibilityElements = makeAccessibilityElements()
        setNeedsDisplay()
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        let pressed = Set(presses.map(\.key))
        for slot in slots { draw(slot, isPressed: pressed.contains(slot.key)) }
    }

    private func draw(_ slot: KeyLayout.Slot, isPressed: Bool) {
        Theme.keyShadow.setFill()
        UIBezierPath(
            roundedRect: slot.frame.offsetBy(dx: 0, dy: 1), cornerRadius: metrics.cornerRadius
        ).fill()
        let colors = colors(for: slot.key)
        (isPressed ? colors.pressed : colors.fill).setFill()
        UIBezierPath(roundedRect: slot.frame, cornerRadius: metrics.cornerRadius).fill()

        let ink = trackpad == nil ? colors.ink : colors.ink.withAlphaComponent(0.3)
        if let name = symbolName(for: slot.key) {
            drawSymbol(name, color: ink, in: slot.frame)
        } else if slot.key == .space {
            drawText(
                spaceTitle, font: .keyboard(13, max: 19, weight: .medium, for: traitCollection),
                color: Theme.mutedText.withAlphaComponent(0.55), in: slot.frame)
        } else if slot.key != .globe {
            let font: UIFont =
                slot.key.isCharacter
                ? .keyboard(22, max: 30, for: traitCollection)
                : .keyboard(
                    15, max: 22, weight: isAccented(slot.key) ? .semibold : .medium, for: traitCollection)
            drawText(title(for: slot.key), font: font, color: ink, in: slot.frame)
        }
    }

    private func isAccented(_ key: Key) -> Bool {
        key == .enter ? isReturnAccented : key == .shift && shift == .locked
    }

    private func colors(for key: Key) -> (fill: UIColor, pressed: UIColor, ink: UIColor) {
        if isAccented(key) { return (Theme.accent, Theme.accentPressed, Theme.onAccent) }
        if key == .shift, shift == .nextLetter { return (Theme.shiftOn, Theme.keyPressed, Theme.onShift) }
        if key.isCharacter || key == .space { return (Theme.key, Theme.keyPressed, Theme.text) }
        return (Theme.functionKey, Theme.functionKeyPressed, Theme.text)
    }

    private func drawSymbol(_ name: String, color: UIColor, in frame: CGRect) {
        let configuration = UIImage.SymbolConfiguration(font: .keyboard(17, max: 24, for: traitCollection))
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
        case .character(let text): shift == .off ? text : text.uppercased()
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
            // Fast typing: the next finger lands before the last one lifts.
            for press in presses where press.key.typesOnRelease { onKey?(press.key) }
            presses.removeAll { $0.key.typesOnRelease }
            presses.append((touch, key, point))
            onTouchDown?()
            if !key.typesOnRelease { onKey?(key) }
            if key == .delete { startDeleting() }
            if key == .space { waitForTrackpad(touch) }
        }
        pressesChanged()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            if trackpad?.touch == touch {
                let steps = trackpad?.cursor.move(to: point.x) ?? 0
                if steps != 0 { onCursorMove?(steps) }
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
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if trackpad?.touch == touch {
                trackpad = nil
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
        trackpad = nil
        stopDeleting()
        pressesChanged()
    }

    private func pressesChanged() {
        if !presses.contains(where: { $0.key == .space }) {
            spaceTimer?.invalidate()
            spaceTimer = nil
        }
        setNeedsDisplay()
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
            title(for: key), above: slot.frame, in: bounds,
            font: .keyboard(28, max: 34, for: traitCollection))
    }

    // MARK: The space bar as a trackpad

    private func waitForTrackpad(_ touch: UITouch) {
        spaceTimer?.invalidate()
        let timer = Timer(timeInterval: SpaceCursor.delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.startTrackpad() }
        }
        RunLoop.main.add(timer, forMode: .common)
        spaceTimer = timer
    }

    private func startTrackpad() {
        guard let press = presses.last, press.key == .space else { return }
        trackpad = (press.touch, SpaceCursor(at: press.touch.location(in: self).x))
        // The finger types no space when it lifts.
        presses = []
        pressesChanged()
        onCursorStart?()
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
            // Without the attribute, VoiceOver can stay silent on a key such as the comma.
            element.accessibilityAttributedLabel = NSAttributedString(
                string: label(for: slot.key),
                attributes: slot.key.isCharacter ? [.accessibilitySpeechPunctuation: true] : [:])
            element.accessibilityHint = hint(for: slot.key)
            element.accessibilityIdentifier = identifier(for: slot.key)
            if slot.key == .shift, shift != .off { element.accessibilityTraits.insert(.selected) }
            if slot.key == .shift, shift != .locked {
                let lock = UIAccessibilityCustomAction(name: String(localized: "Caps lock")) {
                    [weak self] _ in
                    self?.onCapsLock?()
                    return true
                }
                element.accessibilityCustomActions = [lock]
            }
            element.activate = { [weak self] in self?.onKey?(slot.key) }
            return element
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
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        backgroundColor = Theme.popup
        layer.cornerRadius = 8
        layer.borderWidth = 0.5
        label.textColor = Theme.text
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ text: String, above key: CGRect, in bounds: CGRect, font: UIFont) {
        let size = CGSize(width: key.width + 10, height: 48)
        let x = min(max(key.midX - size.width / 2, 2), bounds.width - size.width - 2)
        frame = CGRect(origin: CGPoint(x: x, y: key.minY - size.height - 2), size: size)
        label.frame = self.bounds
        label.font = font
        label.text = text
        layer.borderColor = Theme.hairline.resolvedColor(with: traitCollection).cgColor
        isHidden = false
    }
}

private final class KeyElement: UIAccessibilityElement {
    var activate: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        activate?()
        return true
    }
}

extension Key {
    var isCharacter: Bool { if case .character = self { true } else { false } }

    /// Shift and delete react when the finger lands. The others wait, so that a slide can correct a miss.
    fileprivate var typesOnRelease: Bool { self != .shift && self != .delete }
}
