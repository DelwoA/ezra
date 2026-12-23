import EzraFormatting
import UIKit

/// Draws the keys of one layout and finds touches itself. One view instead of thirty keeps memory low.
final class KeyGridView: UIView {
    var onKey: ((Key) -> Void)?
    /// A held delete key. The number counts repeats, starting at 1.
    var onDeleteRepeat: ((Int) -> Void)?
    var onTouchDown: (() -> Void)?

    var layout: KeyLayout { didSet { rebuild() } }
    var shift = ShiftState.Mode.off { didSet { if shift != oldValue { rebuild() } } }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { rebuild() } } }

    /// A real control on top of its key, because iOS wants its touches. Nil when iOS shows its own globe.
    private let globeControl: UIControl?
    private var slots: [KeyLayout.Slot] = []
    /// Fingers that are down, oldest first, with the key under each.
    private var presses: [(touch: UITouch, key: Key)] = []
    private var deleteTimer: Timer?
    private var deleteTicks = 0
    private var laidOutSize = CGSize.zero

    init(layout: KeyLayout, globeControl: UIControl?) {
        self.layout = layout
        self.globeControl = globeControl
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        contentMode = .redraw
        if let globeControl { addSubview(globeControl) }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (view: KeyGridView, _) in view.setNeedsDisplay()
        }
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

    private func rebuild() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        laidOutSize = bounds.size
        slots = layout.slots(in: bounds.size)
        globeControl?.frame = slots.first { $0.key == .globe }?.touchFrame ?? .zero
        accessibilityElements = makeAccessibilityElements()
        setNeedsDisplay()
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        let pressed = Set(presses.map(\.key))
        for slot in slots where slot.key != .globe {
            draw(slot, isPressed: pressed.contains(slot.key))
        }
    }

    private func draw(_ slot: KeyLayout.Slot, isPressed: Bool) {
        let radius = Theme.cornerRadius
        Theme.keyShadow.setFill()
        UIBezierPath(roundedRect: slot.frame.offsetBy(dx: 0, dy: 1), cornerRadius: radius).fill()
        let isLit = slot.key == .shift && shift != .off
        let isPlain = isLit || slot.key.isCharacter || slot.key == .space
        // A pressed key swaps the two colours, so it shows without colour vision too.
        (isPlain != isPressed ? Theme.key : Theme.functionKey).setFill()
        UIBezierPath(roundedRect: slot.frame, cornerRadius: radius).fill()

        if let name = symbolName(for: slot.key) {
            drawSymbol(name, in: slot.frame)
        } else {
            drawText(title(for: slot.key), size: slot.key.isCharacter ? 22 : 16, in: slot.frame)
        }
    }

    private func drawSymbol(_ name: String, in frame: CGRect) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        guard
            let image = UIImage(systemName: name, withConfiguration: configuration)?
                .withTintColor(.label, renderingMode: .alwaysOriginal)
        else { return }
        image.draw(
            at: CGPoint(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2))
    }

    private func drawText(_ text: String, size: CGFloat, in frame: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.label,
        ]
        let measured = text.size(withAttributes: attributes)
        text.draw(
            at: CGPoint(x: frame.midX - measured.width / 2, y: frame.midY - measured.height / 2),
            withAttributes: attributes)
    }

    private func title(for key: Key) -> String {
        switch key {
        case .character(let text): shift == .off ? text : text.uppercased()
        case .space: "space"
        case .enter: returnTitle
        case .layer(.letters): "ABC"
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
        for touch in touches {
            guard let key = key(at: touch.location(in: self)) else { continue }
            // Fast typing: the next finger lands before the last one lifts.
            for press in presses where press.key.typesOnRelease { onKey?(press.key) }
            presses.removeAll { $0.key.typesOnRelease }
            presses.append((touch, key))
            onTouchDown?()
            if !key.typesOnRelease { onKey?(key) }
            if key == .delete { startDeleting() }
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let index = presses.firstIndex(where: { $0.touch == touch }),
                let key = key(at: touch.location(in: self)), key != presses[index].key
            else { continue }
            if presses[index].key == .delete { stopDeleting() }
            // Sliding changes the letter. It never starts shift or delete.
            if presses[index].key.typesOnRelease, key.typesOnRelease {
                presses[index].key = key
                setNeedsDisplay()
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let index = presses.firstIndex(where: { $0.touch == touch }) else { continue }
            let key = presses.remove(at: index).key
            if key == .delete { stopDeleting() }
            if key.typesOnRelease { onKey?(key) }
        }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseAll()
    }

    private func releaseAll() {
        presses = []
        stopDeleting()
        setNeedsDisplay()
    }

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
            element.accessibilityLabel = label(for: slot.key)
            element.accessibilityIdentifier = identifier(for: slot.key)
            if slot.key == .shift, shift != .off { element.accessibilityTraits.insert(.selected) }
            element.activate = { [weak self] in self?.onKey?(slot.key) }
            return element
        }
    }

    private func label(for key: Key) -> String {
        switch key {
        case .shift: shift == .locked ? "Caps lock" : "Shift"
        case .delete: "Delete"
        case .globe: "Next keyboard"
        case .layer(.letters): "Letters"
        case .layer(.numbers): "Numbers"
        case .layer(.symbols): "Symbols"
        case .character, .space, .enter: title(for: key)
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
