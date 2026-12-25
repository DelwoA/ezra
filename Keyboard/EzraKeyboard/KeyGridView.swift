import EzraFormatting
import UIKit

/// Draws the keys of one layout and finds touches itself. One view instead of thirty keeps memory low.
///
/// A key press draws only that key again. The rest of the picture stays.
final class KeyGridView: UIView {
    var onKey: ((Key) -> Void)?
    /// What stands above a held key by itself was chosen there. It is typed as it looks, so a straight quote stays straight.
    var onExact: ((String) -> Void)?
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

    /// Whether the keys for quotes type curly ones here. They look like it then.
    var hasSmartQuotes = false { didSet { if hasSmartQuotes != oldValue { setNeedsDisplay() } } }

    /// False while the keys write into a field whose cursor cannot move. A held space bar then types a space when it
    /// lifts.
    var hasTrackpad = true

    var layout: KeyLayout {
        didSet {
            fingers.home = layout.field.home
            rebuild()
        }
    }
    var shift = ShiftState.Mode.off {
        didSet {
            guard shift != oldValue else { return }
            rebuild()
            // A letter that is above a finger now changes too.
            if !fingers.presses.isEmpty { pressesChanged() }
        }
    }
    /// What Return does in this field.
    var returnKey = UIReturnKeyType.default { didSet { if returnKey != oldValue { rebuild() } } }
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
    /// A real control on top of its key, because iOS wants its touches. Hidden when iOS shows its own globe.
    private let globeControl: UIButton?
    /// Where a held key shows what else it types.
    private let holdRow: HoldRowView
    private var slots: [KeyLayout.Slot] = []

    /// What the touches mean. Everything about more than one finger is decided there.
    private var fingers: Fingers<UITouch>
    /// How often all fingers were let go at once.
    private var releases = 0
    /// The keys that are drawn as pressed.
    private var pressedPlaces: Set<KeyLayout.Place> = []
    private var deleteTimer: Timer?
    /// Runs while the newest finger may be about to hold its key.
    private var holdTimer: Timer?
    /// What the open Row types as it shows it: the straight one among curly quotes.
    private var exactInRow: Key?
    /// Made with the first key that needs it, and moved from key to key.
    private var popup: KeyPopup?
    private var laidOutSize = CGSize.zero

    init(layout: KeyLayout, globeControl: UIButton?, holdRow: HoldRowView) {
        self.layout = layout
        self.globeControl = globeControl
        self.holdRow = holdRow
        fingers = Fingers(home: layout.field.home)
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
        placeGlobe()
        accessibilityElements = makeAccessibilityElements()
        setNeedsDisplay()
        if hasFinger { pressesChanged() }
    }

    private func placeGlobe() {
        let slot = slots.first { $0.key == .globe }
        // A button draws its symbol even in an empty frame, so without a globe key it has to be hidden.
        globeControl?.isHidden = slot == nil
        globeControl?.frame = slot?.touchFrame ?? .zero
        guard let slot else { return }
        // The symbol belongs in the middle of the key, and the button is as large as what a finger can hit.
        let right = 2 * (slot.frame.midX - slot.touchFrame.midX)
        let down = 2 * (slot.frame.midY - slot.touchFrame.midY)
        globeControl?.configuration?.contentInsets = .init(
            top: max(0, down), leading: max(0, right), bottom: max(0, -down), trailing: max(0, -right))
    }

    // MARK: Drawing

    /// Graphite. Signs without a shape look the same on both surfaces.
    private func hasDepth(_ key: Key) -> Bool { metrics.hasDepth && layout.hasShape(key) }

    /// How far the shadow of a key goes.
    private static let shadowReach: CGFloat = 10

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let slots = slots.filter { reach(of: $0).intersects(rect) }
        let raised = slots.filter { hasDepth($0.key) }
        if !raised.isEmpty { drawShadows(of: raised, in: context) }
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

    /// Behind a sign without a shape, while a finger is on it: as high as the mark of the group beside it.
    private func ground(of slot: KeyLayout.Slot) -> CGRect {
        guard !layout.hasShapes else { return slot.frame }
        return slot.frame.insetBy(dx: 0, dy: max(0, (slot.frame.height - EmojiLayout.mark) / 2))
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
        let isPressed = pressedPlaces.contains(slot.place)
        let hasDepth = hasDepth(slot.key)
        let look =
            hasDepth
            ? look(of: slot.key, isPressed: isPressed) : flatLook(of: slot.key, isPressed: isPressed)
        if hasDepth {
            context.saveGState()
            path([slot.frame]).addClip()
            let colors = look.fill.colors(for: traitCollection)
            if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
                context.drawLinearGradient(
                    gradient, start: slot.frame.origin,
                    end: CGPoint(x: slot.frame.minX, y: slot.frame.maxY), options: [])
            }
            context.restoreGState()
            look.edge.setFill()
            UIBezierPath.topEdge(of: slot.frame, cornerRadius: metrics.cornerRadius, thickness: 0.75).fill()
        } else {
            look.fill.top.setFill()
            path([ground(of: slot)]).fill()
        }

        let prints = metrics.prints
        switch slot.key {
        case .space:
            guard isTrackpad(slot.place) else { return }
            let print = KeyPrint(size: 13, max: 19, drop: 4.5)
            drawText(String(localized: "Slide to move"), print, color: Theme.accentText, in: slot.frame)
        case .globe: break
        case .layer(.emoji): drawFace(color: look.ink, in: slot.frame)
        case .shift, .delete:
            let print =
                layout.isPad
                ? KeyPrints.padDelete : layout.hasShapes ? prints.symbol : KeyPrints.deleteBelowEmoji
            drawSymbol(
                symbolName(for: slot.key, isPressed: isPressed), print, color: look.ink, in: slot.frame)
        case .enter:
            let print = returnKey.hasArrowBack ? prints.returnArrow : prints.returnSymbol
            drawSymbol(returnKey.symbolName, print, color: look.ink, in: slot.frame)
        case .character, .layer:
            let title = drawnTitle(for: slot.key)
            drawText(title, keyPrint(for: title, on: slot.key), color: look.ink, in: slot.frame)
            if layout.isPad, let letters = Self.letters[title] {
                drawText(
                    letters, KeyPrints.padLetters, weight: .medium, letterSpace: KeyPrints.padLetterSpace,
                    color: look.ink, in: slot.frame)
            }
        }
    }

    /// Below the digits of the pad, as on every phone. They are only to be seen.
    private static let letters = [
        "2": "ABC", "3": "DEF", "4": "GHI", "5": "JKL", "6": "MNO", "7": "PQRS", "8": "TUV", "9": "WXYZ",
    ]

    /// A quote looks as slanted as what it types. VoiceOver says its name, which is that of the straight one.
    private func drawnTitle(for key: Key) -> String {
        switch key {
        case .character("\"") where hasSmartQuotes: "”"
        case .character("'") where hasSmartQuotes: "’"
        default: title(for: key)
        }
    }

    /// Of two space bars, only the one with the finger says so.
    private func isTrackpad(_ place: KeyLayout.Place) -> Bool {
        guard let trackpad = fingers.trackpad else { return false }
        // If the phone has turned meanwhile, the only one that is left says it.
        return trackpad.place == place || !slots.contains { $0.place == trackpad.place }
    }

    private func keyPrint(for title: String, on key: Key) -> KeyPrint {
        let prints = metrics.prints
        guard case .layer(let target) = key else {
            if layout.isPad { return layout.hasShape(key) ? KeyPrints.padDigit : KeyPrints.padSign }
            if title.count > 1 { return prints.dotCom }
            return title.first?.isLowercase == true ? prints.smallLetter : prints.other(title)
        }
        guard layout.hasShapes else { return KeyPrints.abcBelowEmoji }
        return switch target {
        case .symbols: prints.toSymbols
        // It stands in the third row where the letters are two steps away.
        case .numbers where layout.layer == .symbols: prints.backToNumbers
        default: prints.layer
        }
    }

    private func isAccented(_ key: Key) -> Bool { key == .enter && returnKey.isAccented && isReturnEnabled }

    private func isDisabled(_ key: Key) -> Bool { key == .enter && !isReturnEnabled }

    private typealias Look = (fill: Theme.Fill, edge: UIColor, ink: UIColor)

    /// Graphite.
    private func look(of key: Key, isPressed: Bool) -> Look {
        // The letters step back while the space bar is a trackpad.
        func ink(_ color: UIColor) -> UIColor {
            fingers.trackpad == nil ? color : color.withAlphaComponent(0.14)
        }
        if isAccented(key) {
            let color = isPressed ? Theme.accentPressed : Theme.accent
            return (.init(color), Theme.functionKeyEdge, ink(Theme.onAccent))
        }
        if key.isCharacter || key == .space {
            return (isPressed ? .init(Theme.keyPressed) : Theme.key, Theme.keyEdge, ink(Theme.text))
        }
        if key == .shift, shift != .off, !isPressed {
            return (.init(Theme.shiftOn), Theme.functionKeyEdge, ink(Theme.onShift))
        }
        let fill = isPressed ? .init(Theme.functionKeyPressed) : Theme.functionKey
        return (
            fill, Theme.functionKeyEdge,
            ink(isDisabled(key) ? Theme.text.withAlphaComponent(0.3) : Theme.text)
        )
    }

    /// Nearly every key has one colour, and shift differs only by its symbol.
    private func flatLook(of key: Key, isPressed: Bool) -> Look {
        // Like the buttons of the bar at the top, it has a ground only under a finger.
        guard layout.hasShape(key) else {
            let ink = layout.isPad ? Theme.flatText : Theme.flatSign
            return (.init(isPressed ? Theme.tool : .clear), .clear, ink)
        }
        let isResting = fingers.trackpad != nil
        if isAccented(key) {
            let color = isPressed ? Theme.accentPressed : Theme.accent
            let opacity = isResting ? 0.32 : 1
            return (
                .init(color.withAlphaComponent(opacity)), .clear, Theme.onAccent.withAlphaComponent(opacity)
            )
        }
        if isResting { return (Theme.flatKeyResting, .clear, Theme.flatTextResting) }
        if isDisabled(key) { return (Theme.flatKeyDisabled, .clear, Theme.flatTextDisabled) }
        let pressed = key.isCharacter || key == .space ? Theme.flatKeyPressed : Theme.flatFunctionKeyPressed
        return (isPressed ? pressed : Theme.flatKey, .clear, Theme.flatText)
    }

    private func font(_ print: KeyPrint, weight: UIFont.Weight = .regular) -> UIFont {
        let font = UIFont.keyboard(print.size, max: print.max, weight: weight, for: traitCollection)
        return print.hasCapitalForms ? font.withCapitalForms : font
    }

    private func drawSymbol(_ name: String, _ print: KeyPrint, color: UIColor, in frame: CGRect) {
        // The number and not the font, because a symbol made from the font grows with the text size a second time.
        let configuration = UIImage.SymbolConfiguration(
            pointSize: font(print).pointSize,
            weight: traitCollection.legibilityWeight == .bold ? .semibold : .regular)
        guard
            let image = UIImage(systemName: name, withConfiguration: configuration)?
                .withTintColor(color, renderingMode: .alwaysOriginal)
        else { return }
        image.draw(
            at: CGPoint(
                x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2 + print.drop))
    }

    /// Solid on dark keys and a ring on white ones, as on Apple's keyboard.
    private func drawFace(color: UIColor, in frame: CGRect) {
        let print = metrics.prints.face
        color.setFill()
        UIBezierPath.face(
            center: CGPoint(x: frame.midX, y: frame.midY + print.drop), diameter: font(print).pointSize,
            isSolid: traitCollection.userInterfaceStyle == .dark
        ).fill()
    }

    private func drawText(
        _ text: String, _ print: KeyPrint, weight: UIFont.Weight = .regular, letterSpace: CGFloat = 0,
        color: UIColor, in frame: CGRect
    ) {
        // The star of a text is small and high. On a key it is large, as on Apple's.
        let text = text == "*" ? "\u{2217}" : text
        let font = font(print, weight: weight)
        let width = text.size(withAttributes: [.font: font, .kern: letterSpace]).width
        // Keys keep their size, so what is too wide shrinks until it fits.
        let scale = min(1, (frame.width - 4) / width)
        let fitting = scale < 1 ? font.withSize(font.pointSize * scale) : font
        // Larger text stands lower, so that it stays in the middle of its key.
        let line = frame.midY + print.drop * fitting.pointSize / print.size
        text.draw(
            at: CGPoint(x: frame.midX - width * scale / 2, y: line - fitting.ascender),
            withAttributes: [.font: fitting, .foregroundColor: color, .kern: letterSpace])
    }

    private func title(for key: Key) -> String {
        switch key {
        case .character(let text): shift.apply(to: text)
        case .space: String(localized: "space")
        case .enter: returnKey.title
        case .layer(.letters): String(localized: "ABC")
        case .layer(.numbers): "123"
        case .layer(.symbols): "#+="
        case .shift, .delete, .layer(.emoji), .globe: ""
        }
    }

    /// Of shift and delete.
    private func symbolName(for key: Key, isPressed: Bool) -> String {
        guard key == .shift else { return isPressed ? "delete.left.fill" : "delete.left" }
        return switch shift {
        case .off: "shift"
        case .nextLetter: "shift.fill"
        case .locked: "capslock.fill"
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
            in: bounds.size, lineSpacing: metrics.rowGap, margin: metrics.margin,
            lift: layout.hasShapes ? metrics.lift : -EmojiLayout.signDrop,
            isSplit: metrics.isSplit)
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
        perform(steps, exact: chosen == exactInRow ? chosen : nil)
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

    /// - Parameter exact: a key among them that types what the Row showed.
    private func perform(_ steps: [FingerStep], exact: Key? = nil) {
        let releases = releases
        for step in steps {
            // One of them can change what the keys write into, such as Return in a search. The others were meant for
            // what is gone, and must not go to the app.
            guard releases == self.releases else { return }
            switch step {
            case .feel(let key): if !isDisabled(key) { onTouchDown?(key) }
            case .type(.character(let text)) where exact == .character(text): onExact?(text)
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
        fingers = Fingers(home: layout.field.home)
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
        guard let place = fingers.presses.last?.place, layout.hasPopup(place.key), let slot = slot(at: place)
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
            drawnTitle(for: place.key),
            in: KeyLayout.popupFrame(above: slot.frame, width: bounds.width, room: metrics.topBar),
            font: .keyboard(37, max: 42, for: traitCollection), hasDepth: metrics.hasDepth, grows: hasLanded)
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

    /// A key that was let go is a little brighter for a moment. One plain layer, gone right after. Not on flat keys.
    private func showRelease(at place: KeyLayout.Place) {
        guard hasDepth(place.key), window != nil, !Motion.isReduced, let slot = slot(at: place) else {
            return
        }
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

    /// The space bar becomes a trackpad, in an address the full stop, and some keys open a Row. The others wait for nothing.
    ///
    /// - Parameter hasLanded: false for a finger that slid here from another key.
    private func waitForHold(on key: Key, hasLanded: Bool) {
        stopWaiting()
        let delay: TimeInterval
        if layout.isTrackpad(key), hasLanded, hasTrackpad {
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
        if layout.isTrackpad(press.key) { return startTrackpad(with: press) }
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
        exactInRow = menu.plain.map { .character($0) }
        holdRow.open(
            menu, above: frame, of: self, finger: touch.location(in: holdRow), metrics: metrics,
            // The items of 123 type what their keys type.
            title: { menu.plain == nil ? self.drawnTitle(for: .character($0)) : self.shift.apply(to: $0) },
            pick: { [weak self] in self?.choose($0, in: menu) })
    }

    private func choose(_ item: String, in menu: KeyMenu) {
        if item == menu.plain { onExact?(item) } else { onKey?(.character(item)) }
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
        guard let menu = layout.menu(for: key) else { return [] }
        // A tap types the plain one, but not where it types a curly quote.
        let isPlain = drawnTitle(for: key) == title(for: key)
        let tapped: String? = if isPlain, case .character(let text) = key { text } else { nil }
        return menu.items(besides: tapped).map { item in
            UIAccessibilityCustomAction(attributedName: .spokenCharacter(shift.apply(to: item))) {
                [weak self] _ in
                self?.onTouchDown?(.character(item))
                self?.choose(item, in: menu)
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

extension UIReturnKeyType {
    /// It sends, searches or goes somewhere, so the key stands out.
    fileprivate var isAccented: Bool {
        switch self {
        case .send, .search, .google, .yahoo, .go, .done, .route, .join, .emergencyCall: true
        default: false
        }
    }

    /// The same symbols as on Apple's keyboard.
    fileprivate var symbolName: String {
        switch self {
        case .go, .join, .route: "arrow.right"
        case .search, .google, .yahoo: "magnifyingglass"
        case .send: "arrow.up"
        case .done: "checkmark"
        case .next, .continue: "chevron.right"
        case .emergencyCall: "phone"
        case .default: "return.left"
        @unknown default: "return.left"
        }
    }

    fileprivate var hasArrowBack: Bool { symbolName == "return.left" }

    /// What VoiceOver says.
    fileprivate var title: String {
        switch self {
        case .go: String(localized: "go", comment: "Return key")
        case .google, .yahoo, .search: String(localized: "search", comment: "Return key")
        case .join: String(localized: "join", comment: "Return key")
        case .next: String(localized: "next", comment: "Return key")
        case .route: String(localized: "route", comment: "Return key")
        case .send: String(localized: "send", comment: "Return key")
        case .done: String(localized: "done", comment: "Return key")
        case .emergencyCall: String(localized: "call", comment: "Return key")
        case .continue: String(localized: "continue", comment: "Return key")
        case .default: String(localized: "return", comment: "Return key")
        @unknown default: String(localized: "return", comment: "Return key")
        }
    }
}

/// The letter above the finger. One small view for all keys.
private final class KeyPopup: UIView {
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
        label.textAlignment = .center
        layer.addSublayer(edge)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ text: String, in place: CGRect, font: UIFont, hasDepth: Bool, grows: Bool) {
        transform = .identity
        frame = place
        label.frame = self.bounds
        label.font = font
        label.text = text
        label.textColor = hasDepth ? Theme.text : Theme.flatText

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = (hasDepth ? Theme.popup : Theme.flatPopup).colors(for: traitCollection)
        layer.shadowColor = Theme.popupShadow.resolvedColor(with: traitCollection).cgColor
        // With a path, iOS does not have to look at the pixels to know the shape of the shadow.
        layer.shadowPath = UIBezierPath(roundedRect: self.bounds, cornerRadius: Self.cornerRadius).cgPath
        edge.path =
            UIBezierPath.topEdge(of: self.bounds, cornerRadius: Self.cornerRadius, thickness: 0.75).cgPath
        edge.fillColor = Theme.keyEdge.resolvedColor(with: traitCollection).cgColor
        edge.isHidden = !hasDepth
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
