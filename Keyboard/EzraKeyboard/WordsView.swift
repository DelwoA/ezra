import EzraFormatting
import UIKit

/// The words in the listening sheet while the user speaks.
///
/// It draws only the lines that can be seen, in one picture. `LiveWords` says how each word stands there, and
/// `LineWindow` when the lines may move. The same words again cost nothing, and between two drafts nothing runs.
final class WordsView: UIView {
    /// How long a draft takes until its lines stand still and a corrected word has been seen.
    private static let rest = 0.3
    private static let slide: TimeInterval = 0.26

    /// Moves up with the lines, while the picture in it fades.
    private let strip = UIView()
    private let picture = WordsPicture()
    /// Stands where the first line will be.
    private let prompt = UILabel()
    private var words = LiveWords()
    private var lines = LineWindow()
    private var laidOutSize = CGSize.zero
    private var sliding: UIViewPropertyAnimator?
    private var followUp: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // A line that comes from below must not be over the waveform. Cutting a plain rectangle costs no extra drawing.
        clipsToBounds = true
        layer.allowsGroupOpacity = false
        prompt.text = String(localized: "Say something")
        prompt.textColor = Theme.mutedText
        prompt.adjustsFontSizeToFitWidth = true
        prompt.minimumScaleFactor = 0.7
        prompt.accessibilityIdentifier = "say-something"
        prompt.isHidden = true
        picture.isHidden = true
        strip.addSubview(picture)
        for view in [prompt, strip] { addSubview(view) }

        accessibilityLabel = String(localized: "Live words")
        // Not `updatesFrequently`: the phone would read the words into its own microphone.
        accessibilityTraits = .staticText
        let traits: [UITrait] = [
            UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self,
            UITraitLegibilityWeight.self, UITraitDisplayScale.self,
        ]
        registerForTraitChanges(traits) { (view: WordsView, _) in view.layOut() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// VoiceOver finds the words only while there are some, and then reads what stands there.
    override var isAccessibilityElement: Bool {
        get { !words.text.isEmpty }
        set {}
    }
    override var accessibilityValue: String? {
        get { words.text }
        set {}
    }
    /// UI tests also find views that VoiceOver does not. With a fixed name, they would find the words before there are
    /// any.
    override var accessibilityIdentifier: String? {
        get { words.text.isEmpty ? nil : "live-words" }
        set {}
    }

    // MARK: What the sheet shows

    /// - Parameter isSolid: after the tick, when nothing changes any more.
    func show(_ text: String, isSolid: Bool, animated: Bool) {
        guard words.show(text, isSolid: isSolid) else { return }
        update(animated: animated)
    }

    /// Nothing of the words stays, on screen or in memory.
    func clear(animated: Bool) { show("", isSolid: false, animated: animated) }

    /// "Say something", in the place of the first word.
    var isAsking = false {
        didSet {
            guard isAsking != oldValue else { return }
            if isAsking {
                prompt.alpha = 0
                prompt.isHidden = false
            }
            Motion.ease(0.2) { [self] in
                prompt.alpha = isAsking ? 1 : 0
            } completion: { [self] in
                prompt.isHidden = !isAsking
            }
        }
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        if laidOutSize != bounds.size { layOut() }
    }

    /// The size, the font or the colours are new. Then nothing moves.
    private func layOut() {
        laidOutSize = bounds.size
        picture.setFont(for: traitCollection)
        // One line more than can be seen, for the moment in which all lines move up.
        let height = CGFloat(capacity + 1) * picture.lineHeight
        stand()
        strip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
        picture.frame = strip.bounds
        prompt.font = picture.font
        prompt.frame = CGRect(x: 0, y: 0, width: bounds.width, height: picture.lineHeight)
        lines = LineWindow()
        update(animated: false)
    }

    private var capacity: Int { LineWindow.capacity(height: bounds.height, lineHeight: picture.lineHeight) }

    private func update(animated: Bool) {
        followUp?.cancel()
        // Until then there is no width to break the lines at.
        guard laidOutSize.width > 0 else { return }
        var change = lines.show(picture.write(words.text), capacity: capacity)
        let isSeen = animated && window != nil
        if !isSeen || Motion.isReduced {
            // The lines are in their new place at once.
            _ = lines.settle()
            change = isSeen ? .fade : .atOnce
        }

        if change == .atOnce {
            picture.layer.removeAnimation(forKey: kCATransition)
        } else {
            Motion.crossfade(picture.layer, words.isSolid ? 0.24 : 0.2)
        }
        if lines.offset == 0 { stand() }
        picture.isHidden = words.text.isEmpty
        picture.show(words, lines, capacity: capacity)
        if change == .slide {
            sliding = Motion.ease(Self.slide) { [self] in
                strip.transform = CGAffineTransform(translationX: 0, y: -picture.lineHeight)
            }
        }
        if lines.offset > 0 || !words.changed.isEmpty { comeToRest() }
    }

    /// The strip is where its lines begin.
    private func stand() {
        sliding?.stopAnimation(true)
        sliding = nil
        strip.transform = .identity
    }

    /// The next slide needs an empty line below, and a corrected word is orange for a moment only.
    private func comeToRest() {
        followUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.rest))
            guard !Task.isCancelled else { return }
            self?.settle()
            // The fade would otherwise begin with the picture before the last one.
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
            self?.unmark()
        }
    }

    /// Looks the same before and after.
    private func settle() {
        guard lines.settle() else { return }
        stand()
        picture.show(words, lines, capacity: capacity)
    }

    private func unmark() {
        guard !words.changed.isEmpty else { return }
        words.unmark()
        Motion.crossfade(picture.layer, 0.4)
        picture.show(words, lines, capacity: capacity)
    }
}

/// The lines themselves, drawn with TextKit. A label would also draw all the lines that nobody sees.
private final class WordsPicture: UIView {
    private static let size: CGFloat = 21
    /// Six lines fit upright, and four with the phone on its side.
    private static let lineSpacing = 1.35

    private struct Line {
        let characters: NSRange
        let top: CGFloat
    }

    private let storage = NSTextStorage()
    private let layout = NSLayoutManager()
    private let container = NSTextContainer(size: .zero)
    private var lines: [Line] = []
    private var visible = 0..<0
    /// The line at the top of the picture.
    private var base = 0
    private(set) var font = UIFont.systemFont(ofSize: size)
    private(set) var lineHeight: CGFloat = 0
    /// TextKit puts all the space between two lines above the letters. This half of it belongs below.
    private var spaceBelow: CGFloat = 0

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        contentMode = .redraw
        // Otherwise iOS may choose twice as many bytes on a screen with more colours.
        layer.contentsFormat = .RGBA8Uint
        container.lineFragmentPadding = 0
        layout.usesFontLeading = false
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setFont(for traits: UITraitCollection) {
        font = .keyboard(Self.size, max: 28, for: traits)
        // Whole pixels, so that every line is equally sharp and a slide ends on one.
        let scale = max(1, traits.displayScale)
        lineHeight = (font.pointSize * Self.lineSpacing * scale).rounded(.down) / scale
        spaceBelow = ((lineHeight - font.lineHeight) / 2 * scale).rounded() / scale
    }

    /// Breaks the text into lines, and returns what each of them says.
    func write(_ text: String) -> [String] {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        storage.setAttributedString(
            NSAttributedString(
                string: text,
                attributes: [.font: font, .paragraphStyle: style, .kern: -0.005 * font.pointSize]))
        container.size = CGSize(width: bounds.width, height: .greatestFiniteMagnitude)
        lines = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) {
            [self] rect, _, _, glyphs, _ in
            let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            lines.append(Line(characters: characters, top: rect.minY))
        }
        return lines.map { (text as NSString).substring(with: $0.characters) }
    }

    /// The colours of the words, and which lines are there. Lines above the window are gone while they move away.
    func show(_ words: LiveWords, _ window: LineWindow, capacity: Int) {
        base = window.base
        visible = window.first..<max(window.first, min(window.first + capacity, lines.count))
        storage.beginEditing()
        let all = NSRange(location: 0, length: storage.length)
        color(all, words.isSolid ? Theme.text : Theme.mutedText)
        if !words.isSolid, window.isCut, let top = visible.first {
            color(lines[top].characters, Theme.liveWordsSoft)
        }
        if let soft = words.soft { color(soft, Theme.liveWordsSoft) }
        for word in words.changed { color(word, Theme.accentText) }
        storage.endEditing()
        // Without words, no picture of the last ones stays in memory.
        if words.text.isEmpty { layer.contents = nil } else { setNeedsDisplay() }
    }

    private func color(_ range: NSRange, _ color: UIColor) {
        storage.addAttribute(.foregroundColor, value: color, range: range)
    }

    override func draw(_ rect: CGRect) {
        guard let first = visible.first, let last = visible.last else { return }
        let characters = NSUnionRange(lines[first].characters, lines[last].characters)
        let glyphs = layout.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: 0, y: -lines[base].top - spaceBelow))
    }
}
