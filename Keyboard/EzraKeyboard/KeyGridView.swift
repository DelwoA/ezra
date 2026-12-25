import EzraFormatting
import UIKit

/// Draws the keys of one layout and finds touches itself. One view instead of thirty keeps memory low.
///
/// A key press draws only that key again. The rest of the picture stays.
final class KeyGridView: UIView {
    var onKey: ((Key) -> Void)?
    /// The finger that landed on shift has lifted. Not a tap if it slid to a letter, or if iOS took it away.
    var onShiftLift: ((_ isTap: Bool) -> Void)?
    /// The keys from before 123, #+= or ABC come back. `isDone` is false if nothing was meant to come of it.
    var onGoBack: ((_ layer: KeyLayer, _ isDone: Bool) -> Void)?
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
    /// VoiceOver's gesture for going back. Returns false if there is nothing to go back from.
    var onEscape: (() -> Bool)?

    /// False while the keys write into a field that has no cursor. A held space bar then types a space when it lifts.
    var hasTrackpad = true

    var layout: KeyLayout { didSet { rebuild() } }
    var shift = ShiftState.Mode.off {
        didSet {
            guard shift != oldValue else { return }
            rebuild()
            // A letter that is above a finger now changes too.
            if !fingers.presses.isEmpty { pressesChanged() }
        }
    }
    var returnTitle = "return" { didSet { if returnTitle != oldValue { rebuild() } } }
    /// Return sends, searches or goes somewhere, so it stands out.
    var isReturnAccented = false { didSet { if isReturnAccented != oldValue { setNeedsDisplay() } } }
    /// False where the app wants no Return in an empty field. The key is then grey, and the finger feels nothing.
    var isReturnEnabled = true {
        didSet {
            guard isReturnEnabled != oldValue else { return }
            // No key moves, and an open Row stays.
            accessibilityElements = makeAccessibilityElements()
            setNeedsDisplay(.init(.enter))
        }
    }
    var metrics = KeyboardMetrics.upright {
        didSet {
            guard metrics != oldValue else { return }
            // Not at once: when the phone turns, the size changes too, and the keys then move once and not twice.
            laidOutSize = .zero
            setNeedsLayout()
        }
    }
    /// Printed on the space bar, but not on two of them. VoiceOver still says "space".
    private let spaceTitle: String

    /// A real control on top of its key, because iOS wants its touches. Hidden when iOS shows its own globe.
    private let globeControl: UIControl?
    /// Where a held key shows what else it types.
    private let holdRow: HoldRowView
    private var slots: [KeyLayout.Slot] = []
    /// Whether the keys are in two halves now, so that there are two space bars.
    private var isSplit = false

    /// What the touches mean. Everything about more than one finger is decided there.
    private var fingers = Fingers<UITouch>()
    /// How often all fingers were let go at once.
    private var releases = 0
    /// The keys that are drawn as pressed.
    private var pressedPlaces: Set<KeyLayout.Place> = []
    private var deleteTimer: Timer?
    /// Runs while the newest finger may be about to hold its key.
    private var holdTimer: Timer?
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
                UIAction { [weak self] _ in self?.setPressed(.init(.globe), true) }, for: .touchDown)
            globeControl.addAction(
                UIAction { [weak self] _ in self?.setPressed(.init(.globe), false) },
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
        slots = slots(of: layout)
        isSplit = slots.contains { $0.place.isSecond }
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

    private func slot(at place: KeyLayout.Place) -> KeyLayout.Slot? { slots.first { $0.place == place } }

    private func setNeedsDisplay(_ place: KeyLayout.Place) {
        guard let slot = slot(at: place) else { return }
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
        let look = look(of: slot.key, isPressed: pressedPlaces.contains(slot.place))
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
        let isTrackpad = fingers.trackpad != nil
        let ink = isTrackpad ? look.ink.withAlphaComponent(0.14) : look.ink
        if let name = symbolName(for: slot.key) {
            drawSymbol(name, color: ink, in: slot.frame)
        } else if slot.key == .space {
            guard let title = spaceText(at: slot.place) else { return }
            drawText(
                title, font: .keyboard(13, max: 19, weight: .medium, for: traitCollection),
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

    /// Two space bars are empty, except for the one that is the trackpad.
    private func spaceText(at place: KeyLayout.Place) -> String? {
        guard let trackpad = fingers.trackpad else { return isSplit ? nil : spaceTitle }
        // If the phone has turned meanwhile, the only one that is left says it.
        return isSplit && trackpad.place != place ? nil : String(localized: "Slide to move")
    }

    private func isAccented(_ key: Key) -> Bool {
        key == .enter && isReturnAccented && isReturnEnabled
    }

    private func isDisabled(_ key: Key) -> Bool { key == .enter && !isReturnEnabled }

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
        let ink = isDisabled(key) ? Theme.text.withAlphaComponent(0.3) : Theme.text
        return (fill, Theme.functionKeyEdge, ink)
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
        case .shift, .delete, .layer(.emoji), .globe: ""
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
        case .layer(.emoji): "face.smiling"
        // Only beside the space bar there is room for a word.
        case .enter: layout.keys.contains(.space) ? nil : "return.left"
        case .character, .space, .layer, .globe: nil
        }
    }

    // MARK: Touches

    private func place(at point: CGPoint) -> KeyLayout.Place? { place(at: point, in: slots) }

    /// - Parameter layer: the keys that will be there in a moment, once the steps are done.
    private func place(at point: CGPoint, on layer: KeyLayer?) -> KeyLayout.Place? {
        guard let layer, layer != layout.layer else { return place(at: point) }
        return place(at: point, in: slots(of: layout.showing(layer)))
    }

    private func place(at point: CGPoint, in slots: [KeyLayout.Slot]) -> KeyLayout.Place? {
        // A finger that slid just outside still counts for the nearest key.
        let inside = CGPoint(
            x: min(max(point.x, 0), bounds.width - 0.5), y: min(max(point.y, 0), bounds.height - 0.5))
        return slots.first { $0.touchFrame.contains(inside) }?.place
    }

    private func slots(of layout: KeyLayout) -> [KeyLayout.Slot] {
        layout.slots(
            in: bounds.size, lineSpacing: metrics.rowGap, margin: metrics.margin, isSplit: metrics.isSplit)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // There are no keys yet.
        guard !slots.isEmpty else { return }
        let landings = touches.map {
            Fingers.Landing($0, at: $0.location(in: self), time: $0.timestamp)
        }
        let chosen = takeFromRow()
        let steps = fingers.land(landings, chosenInRow: chosen, on: layout.layer) { point, layer in
            place(at: point, on: layer)
        }
        perform(steps)
        pressesChanged(hasLanded: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if fingers.rowFinger == touch {
                holdRow.slide(to: touch.location(in: holdRow))
                continue
            }
            let point = touch.location(in: self)
            perform(fingers.move(touch, to: point, on: place(at: point), at: touch.timestamp))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { perform(fingers.lift(touch)) }
        pressesChanged()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { perform(fingers.cancel(touch)) }
        pressesChanged()
    }

    private func perform(_ steps: [FingerStep]) {
        let releases = releases
        for step in steps {
            // One of them can change what the keys write into, such as Return in a search. The others were meant for
            // what is gone, and must not go to the app.
            guard releases == self.releases else { return }
            switch step {
            case .feel(let key): if !isDisabled(key) { onTouchDown?(key) }
            case .type(let key): onKey?(key)
            case .liftShift(let isTap): onShiftLift?(isTap)
            case .goBack(let layer, let isDone): onGoBack?(layer, isDone)
            case .startDeleting: startDeleting()
            case .stopDeleting: stopDeleting()
            case .deleteWord: onDeleteWord?()
            case .waitForHold(let key, let hasLanded): waitForHold(on: key, hasLanded: hasLanded)
            case .showPressed: pressesChanged()
            case .moveCursor(let characters): onCursorMove?(characters)
            case .endTrackpad: setNeedsDisplay()
            case .letGoInRow: holdRow.letGo()
            // Not if another finger chooses there by now.
            case .closeRow: _ = holdRow.take()
            }
        }
    }

    /// The fingers that are down mean nothing any more. The controller calls this when the keys are about to go, or to
    /// write somewhere else: a held delete must not go on in another text.
    func releaseAll() {
        releases += 1
        if fingers.trackpad != nil { setNeedsDisplay() }
        fingers = Fingers()
        stopDeleting()
        holdRow.close()
        pressesChanged()
    }

    /// - Parameter hasLanded: false for a finger that slid to another key or lifted.
    private func pressesChanged(hasLanded: Bool = false) {
        if fingers.holdable == nil { stopWaiting() }
        // Under a finger that has just changed the keys is another one now, for example ABC in the place of 123.
        let places = Set(
            fingers.presses.compactMap { press in
                slot(at: press.place) == nil ? place(at: press.finger.location(in: self)) : press.place
            })
        for place in places.symmetricDifference(pressedPlaces) where place.key != .globe {
            setPressed(place, places.contains(place))
        }
        guard let place = fingers.presses.last?.place, place.key.isCharacter, let slot = slot(at: place)
        else {
            popup?.isHidden = true
            return
        }
        let popup = popup ?? KeyPopup()
        if self.popup == nil {
            addSubview(popup)
            self.popup = popup
        }
        let frame = KeyLayout.popupFrame(
            above: slot.frame, size: CGSize(width: KeyPopup.width, height: metrics.popupHeight),
            width: bounds.width)
        popup.show(
            title(for: place.key), in: frame, font: .keyboard(31, max: 36, for: traitCollection),
            grows: hasLanded)
    }

    private func setPressed(_ place: KeyLayout.Place, _ isPressed: Bool) {
        guard pressedPlaces.contains(place) != isPressed, !isPressed || !isDisabled(place.key) else { return }
        if isPressed {
            pressedPlaces.insert(place)
        } else {
            pressedPlaces.remove(place)
            showRelease(at: place)
        }
        setNeedsDisplay(place)
    }

    /// A key that was let go is a little brighter for a moment. One plain layer, gone right after.
    private func showRelease(at place: KeyLayout.Place) {
        guard window != nil, !Motion.isReduced, let slot = slot(at: place) else { return }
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
        if key == .space, hasLanded, hasTrackpad {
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
        guard let press = fingers.holdable else { return }
        if press.key == .space { return startTrackpad(with: press) }
        // 123 has a Row only among the letters. They come back behind it.
        guard press.hasActed || layout.menu(for: press.key) != nil else { return }
        perform(fingers.moveToRow())
        // The key and its popup are done.
        pressesChanged()
        guard let menu = layout.menu(for: press.key), let slot = slot(at: press.place) else { return }
        open(menu, above: slot.frame, under: press.finger)
    }

    private func startTrackpad(with press: Fingers<UITouch>.Press) {
        let x = press.finger.location(in: self).x
        fingers.startTrackpad(at: x, time: press.finger.timestamp)
        pressesChanged()
        setNeedsDisplay()
        if !Motion.isReduced, let slot = slot(at: press.place) {
            layer.showPulse(at: CGPoint(x: x, y: slot.frame.midY), for: traitCollection)
        }
        onCursorStart?()
    }

    private func open(_ menu: KeyMenu, above frame: CGRect, under touch: UITouch) {
        holdRow.open(
            menu, above: frame, of: self, finger: touch.location(in: holdRow), metrics: metrics,
            title: shift.apply(to:)
        ) { [weak self] in
            self?.onKey?(.character($0))
        }
    }

    /// Closes a Row that is under a finger. Returns what the finger had chosen, which it would have typed.
    private func takeFromRow() -> Key? {
        guard fingers.rowFinger != nil else { return nil }
        return holdRow.take().map { .character($0) }
    }

    /// The keys change or move, for example because the phone turns. A finger in the Row then goes on as a finger on
    /// a key: it types one character when it lifts, which is what it had chosen only if it has not moved to another
    /// key since. Returns true if there is one.
    private func closeRow() -> Bool {
        // It may also stand open without a finger.
        defer { holdRow.close() }
        // Not open yet: the letters come back behind the Row of 123 right before it opens, under the same finger.
        guard holdRow.isOpen, let touch = fingers.rowFinger else { return false }
        let key = takeFromRow()
        fingers.leaveRow(for: key, at: touch.location(in: self))
        return key != nil
    }

    // MARK: Delete

    private func startDeleting() {
        stopDeleting()
        let timer = Timer(
            fire: .now + DeleteRepeat.delay, interval: DeleteRepeat.interval, repeats: true
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.repeatDelete() }
        }
        RunLoop.main.add(timer, forMode: .common)
        deleteTimer = timer
    }

    private func repeatDelete() {
        guard let tick = fingers.repeatDelete() else { return stopDeleting() }
        onDeleteRepeat?(tick)
    }

    /// A dictation goes in now. What still rests on delete is a drop of water, or it would take the text away.
    func giveUpDelete() { perform(fingers.stopDeleting()) }

    private func stopDeleting() {
        deleteTimer?.invalidate()
        deleteTimer = nil
    }

    // MARK: Accessibility

    override func accessibilityPerformEscape() -> Bool { onEscape?() ?? false }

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
            element.accessibilityIdentifier =
                identifier(for: slot.key) + (slot.place.isSecond ? "-right" : "")
            if slot.key == .shift, shift != .off { element.accessibilityTraits.insert(.selected) }
            if isDisabled(slot.key) { element.accessibilityTraits.insert(.notEnabled) }
            element.activate = { [weak self] in
                guard let self, !isDisabled(slot.key) else { return }
                onTouchDown?(slot.key)
                onKey?(slot.key)
                // VoiceOver has no finger on the key.
                if slot.key == .shift { onShiftLift?(true) }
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
        case .layer(.emoji): String(localized: "Emoji")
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
        case .layer(.letters), .layer(.numbers), .layer(.symbols): String(localized: "Shows other keys")
        case .character, .space, .enter, .layer(.emoji), .globe: nil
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
        case .layer(.emoji): "key-emoji"
        }
    }
}

/// The letter above the finger. One small view for all keys.
private final class KeyPopup: UIView {
    static let width: CGFloat = 50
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

    func show(_ text: String, in place: CGRect, font: UIFont, grows: Bool) {
        transform = .identity
        frame = place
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
