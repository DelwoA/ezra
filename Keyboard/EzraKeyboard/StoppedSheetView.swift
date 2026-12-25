import EzraFormatting
import EzraIPC
import UIKit

/// The sheet in place of the keys that says that a dictation has stopped, what is safe of it, and what can be done.
///
/// `StoppedSheet` decides what it shows, and `StoppedSheetLayout` where. Like the listening sheet, it has no background of
/// its own.
final class StoppedSheetView: UIView, UIGestureRecognizerDelegate {
    /// A finger landed somewhere on the sheet, also beside the buttons. Returns whether it counts.
    var onLanding: () -> Bool = { true } {
        didSet { for button in buttons { button.acceptsTouch = onLanding } }
    }
    /// It landed on a button, and counts.
    var onTouchDown: ((KeyboardFeedback.Event) -> Void)?
    var onTap: ((StoppedSheet.Place) -> Void)?

    private let globe: UIControl?
    private let appName: String
    /// Everything but the words, which can leave in their own way.
    private let rest = UIView()
    /// What changes with the question.
    private let head = UIView()
    private let title = UILabel()
    private let fact = UILabel()
    /// Behind the fact, where the clock of the listening sheet arrives.
    private let clock = UILabel()
    private let introduction = UILabel()
    private let words = UILabel()
    private let hint = UILabel()
    private let writing = WritingView()
    private let left = SheetButton(.throwAway)
    private let second = SheetButton(.later)
    private let main = SheetButton(.insert)
    private var buttons: [SheetButton] { [left, second, main] }

    private var page: StoppedSheet.Page?
    private var text: StoppedSheetText?
    private var spokenWords = ""
    /// What was cut to size last, because that takes a while.
    private var excerpt: (source: String, part: Excerpt.Part, size: CGSize, result: String)?
    /// What the words say is in the text field now.
    private var isInserted = false

    init(globe: UIControl?, appName: String) {
        self.globe = globe
        self.appName = appName
        super.init(frame: .zero)
        for button in buttons { button.alpha = 0 }
        // The keys behind it stay out of reach for VoiceOver too.
        accessibilityViewIsModal = true
        // Without this, the fade would draw the whole sheet into a second layer first.
        layer.allowsGroupOpacity = false
        rest.layer.allowsGroupOpacity = false
        maximumContentSizeCategory = .extraExtraExtraLarge

        title.accessibilityTraits = .header
        title.accessibilityIdentifier = "stopped-title"
        title.textColor = Theme.text
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        fact.accessibilityIdentifier = "stopped-fact"
        clock.isAccessibilityElement = false
        clock.textColor = Theme.secondaryText
        introduction.textColor = Theme.secondaryText
        words.accessibilityIdentifier = "stopped-words"
        hint.textColor = Theme.secondaryText
        hint.textAlignment = .center
        hint.text = String(localized: "Tap to show the keys")
        hint.accessibilityTraits = .button
        hint.accessibilityIdentifier = "stopped-close"
        for label in [fact, words] { label.numberOfLines = 0 }
        for view in [title, fact, clock, introduction] { head.addSubview(view) }
        for view in [head, hint, writing] + buttons + [globe].compactMap(\.self) { rest.addSubview(view) }
        // The words are above it, but no finger can land on them.
        for view in [rest, words] { addSubview(view) }

        for (button, place) in zip(buttons, [StoppedSheet.Place.left, .second, .main]) {
            button.onTouchDown { [weak self] in
                guard let self else { return }
                onTouchDown?(feel(of: place))
            }
            button.addAction(UIAction { [weak self] _ in self?.onTap?(place) }, for: .touchUpInside)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapElsewhere))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self,
        ]) { (view: StoppedSheetView, _) in
            view.excerpt = nil
            view.setNeedsLayout()
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Where VoiceOver goes when the sheet opens.
    var firstElement: UIView { title }
    /// What VoiceOver says of it.
    var spoken: String? { text?.spoken }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        _ = onLanding()
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl) && onLanding()
    }

    @objc private func tapElsewhere() { onTap?(.elsewhere) }

    override func accessibilityPerformEscape() -> Bool {
        onTap?(.escape)
        return true
    }

    private func feel(of place: StoppedSheet.Place) -> KeyboardFeedback.Event {
        switch (page?.dock, place) {
        case (.question, .main): .cancel
        case (.lost, .main), (.failed, .main): .recordingStart
        default: .functionKey
        }
    }

    // MARK: Content

    /// - Parameter words: of the kind that the page asks for.
    func show(_ newPage: StoppedSheet.Page, words newWords: String?, animated: Bool) {
        let newWords = newWords ?? ""
        // The keyboard looks at the files all the time.
        guard newPage != page || newWords != spokenWords else { return }
        let old = page
        page = newPage
        spokenWords = newWords
        let newText = StoppedSheetText(newPage, appName: appName)
        if old != nil, animated {
            // A question takes the place of the state, and back.
            if newText != text { Motion.crossfade(head.layer, 0.2) }
            if newPage.words != old?.words { Motion.crossfade(words.layer, 0.24) }
        }
        text = newText
        updateFaces(for: newPage.dock)
        setNeedsLayout()
        guard old != nil, animated, old?.dock != newPage.dock else { return }
        if Motion.isReduced { return Motion.crossfade(rest.layer, 0.1) }
        Motion.spring(0.34, bounce: 0.2) { self.layoutIfNeeded() }
    }

    private func updateFaces(for dock: StoppedSheet.Dock) {
        switch dock {
        case .writing: (left.face, second.face) = (.throwAway, .later)
        case .full(let action):
            (left.face, second.face) = (.throwAway, .later)
            main.face =
                switch action {
                case .getText(let opensApp): .getText(opening: opensApp ? appName : nil)
                case .insert: .insert
                }
        case .byHand: (left.face, main.face) = (.throwAway, .wideLater)
        case .lost: (left.face, main.face) = (.close, .startAgain)
        case .failed: (left.face, main.face) = (.close, .tryAgain)
        case .question: (left.face, main.face) = (.keep, .confirm)
        case .none: break
        }
    }

    /// The keyboard goes. What was said must not stand there when it comes back in another app.
    func forgetWords() {
        spokenWords = ""
        excerpt = nil
        words.attributedText = nil
        words.accessibilityLabel = nil
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        rest.frame = bounds
        head.frame = bounds
        globe?.frame = CGRect(x: 3, y: 2, width: 44, height: 44)
        guard let page, let text, bounds.width > 0 else { return }
        let layout = StoppedSheetLayout(size: bounds.size, row: page.dock.row, hasGlobe: globe != nil)
        place(left, layout.left)
        place(second, layout.second)
        place(main, layout.main)
        let closesAnywhere = page.dock.row == .empty
        hint.alpha = closesAnywhere ? 1 : 0
        hint.isAccessibilityElement = closesAnywhere
        // Only the buttons move from one case to the next. Texts fade.
        UIView.performWithoutAnimation {
            writing.isHidden = layout.progress == nil
            if let progress = layout.progress { writing.frame = progress }
            hint.font = .label(.systemFont(ofSize: 15, weight: .medium), max: 19)
            hint.frame = CGRect(x: 0, y: layout.middle - 25, width: bounds.width, height: 50)
            arrange(text, page, layout)
        }
    }

    /// A button without a place fades where it was, and one that had none does not come from anywhere.
    private func place(_ button: SheetButton, _ frame: CGRect?) {
        button.isAccessibilityElement = frame != nil
        if let frame {
            if button.alpha == 0 {
                UIView.performWithoutAnimation { button.place(frame) }
            } else {
                button.place(frame)
            }
        }
        button.alpha = frame == nil ? 0 : 1
    }

    private func arrange(_ text: StoppedSheetText, _ page: StoppedSheet.Page, _ layout: StoppedSheetLayout) {
        title.font = .label(.systemFont(ofSize: 25, weight: .semibold), max: 30)
        title.text = text.title
        introduction.font = .label(.systemFont(ofSize: 13, weight: .medium), max: 16)
        introduction.text = text.introduction
        let (factHeight, clockFrame) = arrangeFact(text, width: layout.textWidth)
        let line = Self.lineHeight(23, of: wordFont, designed: 17)
        let hasWords = !spokenWords.isEmpty
        let places = layout.text(
            .init(
                title: title.font.lineHeight.rounded(.up), fact: factHeight,
                factLine: Self.lineHeight(21, of: factFont, designed: 16),
                introduction: text.introduction == nil || !hasWords
                    ? nil : introduction.font.lineHeight.rounded(.up),
                word: line))
        Self.place(title, places.title)
        Self.place(fact, places.fact)
        clock.isHidden = clockFrame == nil
        if let clockFrame {
            Self.place(clock, clockFrame.offsetBy(dx: places.fact.minX, dy: places.fact.minY))
        }
        introduction.isHidden = places.introduction == nil
        if let frame = places.introduction { Self.place(introduction, frame) }

        let cut = cutWords(page, to: places.words.size)
        words.attributedText = cut
        words.accessibilityLabel = spokenWords
        words.isAccessibilityElement = !cut.string.isEmpty
        // No higher than its text, which would stand in the middle otherwise.
        Self.place(
            words, CGRect(origin: places.words.origin, size: Self.size(of: cut, width: layout.textWidth)))
    }

    /// Not `frame`, which means nothing while the view is on its way.
    private static func place(_ view: UIView, _ frame: CGRect) {
        view.bounds.size = frame.size
        view.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    private var factFont: UIFont { .label(.systemFont(ofSize: 16), max: 20) }
    private var wordFont: UIFont { .label(.systemFont(ofSize: 17), max: 21) }

    /// The length stands behind the first line, as a label of its own. Where it has no room, it is a part of the text.
    /// - Returns: the height of all lines, and where the length stands beside them.
    private func arrangeFact(_ text: StoppedSheetText, width: CGFloat) -> (CGFloat, clock: CGRect?) {
        let line = Self.lineHeight(21, of: factFont, designed: 16)
        let strong = UIFont.label(.systemFont(ofSize: 16, weight: .semibold), max: 20)
        func styled(_ string: String, isStrong: Bool) -> NSAttributedString {
            Self.paragraph(
                string, font: isStrong ? strong : factFont,
                color: isStrong ? Theme.text : Theme.secondaryText,
                line: line)
        }
        let whole = NSMutableAttributedString()
        var clockFrame: CGRect?
        for (index, part) in text.lines.enumerated() {
            if index > 0 { whole.append(styled("\n", isStrong: false)) }
            whole.append(styled(part.text, isStrong: part.isStrong))
            guard let length = part.length else { continue }
            let time = styled("(\(length.clock))", isStrong: false)
            let start = whole.size().width + 4.5
            let timeWidth = time.size().width.rounded(.up)
            if index == 0, start + timeWidth <= width {
                clock.attributedText = time
                clockFrame = CGRect(x: start, y: 0, width: timeWidth, height: line)
            } else {
                whole.append(styled(" ", isStrong: false))
                whole.append(time)
            }
        }
        fact.attributedText = whole
        fact.accessibilityLabel = text.spokenLines
        return (Self.size(of: whole, width: width).height, clockFrame)
    }

    /// The last words of what was heard, or the first ones of a text.
    private func cutWords(_ page: StoppedSheet.Page, to size: CGSize) -> NSAttributedString {
        let part: Excerpt.Part = page.words == .waitingText ? .beginning : .end
        let isHeard = if case .heard = page.words { true } else { false }
        let font = wordFont
        let line = Self.lineHeight(23, of: font, designed: 17)
        func styled(_ string: String) -> NSAttributedString {
            // What is only heard is grey, as on the listening sheet. A text is solid.
            Self.paragraph(
                string, font: font, color: isHeard && !isInserted ? Theme.mutedText : Theme.text, line: line)
        }
        if let excerpt, excerpt.source == spokenWords, excerpt.part == part, excerpt.size == size {
            return styled(excerpt.result)
        }
        let result =
            size.height <= 0
            ? ""
            : Excerpt.of(spokenWords, part) {
                Self.size(of: styled($0), width: size.width).height <= size.height + 0.5
            }
        excerpt = (spokenWords, part, size, result)
        return styled(result)
    }

    private static func lineHeight(_ height: CGFloat, of font: UIFont, designed: CGFloat) -> CGFloat {
        (height * font.pointSize / designed).rounded()
    }

    private static func paragraph(
        _ string: String, font: UIFont, color: UIColor, line: CGFloat
    ) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = line
        style.maximumLineHeight = line
        return NSAttributedString(
            string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private static func size(of string: NSAttributedString, width: CGFloat) -> CGSize {
        guard string.length > 0 else { return .zero }
        let limit = CGSize(width: width, height: .greatestFiniteMagnitude)
        let rect = string.boundingRect(
            with: limit, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return CGSize(width: width, height: rect.height.rounded(.up))
    }

    // MARK: Coming and going

    /// The listening sheet becomes this one: its X the bin, its check mark the main button, and its clock moves up to the
    /// recording that it belongs to.
    func takeOver(from sheet: ListeningSheetView) {
        layoutIfNeeded()
        for (view, delay) in [(words, 0.12), (hint, 0), (writing, 0), (second, 0)] as [(UIView, TimeInterval)]
        where view.alpha > 0 {
            view.alpha = 0
            Motion.ease(0.24, after: delay) { view.alpha = 1 }
        }
        for view in [title, fact, introduction] {
            view.alpha = 0
            if view == title, !Motion.isReduced { view.transform = CGAffineTransform(translationX: 0, y: 6) }
            Motion.ease(0.2) {
                view.alpha = 1
                view.transform = .identity
            }
        }
        if left.alpha > 0 { left.change(from: "xmark", size: 18) }
        if main.alpha > 0 { main.grow(from: sheet.doneFrame(in: rest)) }
        guard !clock.isHidden, !Motion.isReduced, let start = sheet.timeFrame(in: head) else { return }
        clock.transform = CGAffineTransform(
            translationX: start.midX - clock.frame.midX, y: start.midY - clock.frame.midY)
        Motion.ease(0.38) { self.clock.transform = .identity }
    }

    /// The text that the user has asked for is in the field now, so it is what leaves the sheet.
    func showInserted(_ text: String) {
        isInserted = true
        spokenWords = text
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// Steps back for the keys. Words that were inserted go up instead, to where the text is.
    func leave(completion: @escaping () -> Void) {
        let animator = Motion.stepBack(isInserted ? rest : self)
        guard isInserted else { return animator.addCompletion { _ in completion() } }
        Motion.rise(words, completion: completion)
    }
}

extension StoppedSheet.Dock {
    fileprivate var row: StoppedSheetLayout.Row {
        switch self {
        case .writing: .working
        case .full: .three
        case .byHand, .lost, .failed: .two
        case .question: .question
        case .none: .empty
        }
    }
}

extension SheetButton.Face {
    fileprivate static let throwAway = Self(
        symbol: "trash", name: String(localized: "Throw away"), label: String(localized: "Throw away"),
        hint: String(localized: "Asks once more"), identifier: "sheet-throw-away")
    fileprivate static let later = Self(
        symbol: "keyboard", name: String(localized: "Later"), label: String(localized: "Later"),
        hint: String(localized: "Shows the keys. Nothing is lost."), identifier: "sheet-later")
    fileprivate static let wideLater = Self(
        title: String(localized: "Later"), before: "keyboard", label: String(localized: "Later"),
        hint: later.hint, identifier: "sheet-later")
    fileprivate static let keep = Self(
        look: .bright, title: String(localized: "Keep"), label: String(localized: "Keep"),
        identifier: "sheet-keep")
    fileprivate static let confirm = Self(
        title: String(localized: "Throw away"), isDestructive: true, label: String(localized: "Throw away"),
        identifier: "sheet-confirm")
    fileprivate static let close = Self(
        symbol: "xmark", name: String(localized: "Close"), label: String(localized: "Close"),
        identifier: "sheet-close")
    fileprivate static let startAgain = Self(
        look: .main(glows: false), title: String(localized: "Start again"), before: "mic.fill",
        label: String(localized: "Start again"), hint: String(localized: "Starts recording"),
        identifier: "sheet-start-again")
    fileprivate static let tryAgain = Self(
        look: .main(glows: false), title: String(localized: "Try again"), before: "mic.fill",
        label: String(localized: "Try again"), hint: String(localized: "Starts recording"),
        identifier: "sheet-try-again")
    fileprivate static let insert = Self(
        look: .main(glows: true), title: String(localized: "Insert"), label: String(localized: "Insert"),
        hint: String(localized: "Types the waiting text at the cursor"), identifier: "sheet-insert")

    /// - Parameter app: its name if it has to open first.
    fileprivate static func getText(opening app: String?) -> Self {
        let opens = app.map { String(localized: "Opens \($0)") }
        return Self(
            look: .main(glows: true), title: String(localized: "Get the text"),
            after: app == nil ? nil : "chevron.right", name: opens, label: String(localized: "Get the text"),
            hint: opens, identifier: "sheet-get-text")
    }
}
