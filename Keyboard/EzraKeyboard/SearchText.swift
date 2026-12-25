import EzraFormatting
import UIKit

/// What stands in a search field, and where the keys write. Nobody else knows the text or the cursor.
protocol SearchText: UIView {
    /// The text may have changed: through a key, or through something that iOS offers, such as Paste.
    var onChange: (() -> Void)? { get set }
    var written: String { get }
    var cursor: CursorContext { get }
    /// Whether the user can move the cursor.
    var hasCursor: Bool { get }

    func open()
    /// Nothing of the text stays.
    func close()
    func write(_ edit: OwnField.Edit)
    func empty()
    /// - Returns: false if the cursor cannot go further.
    func moveCursor(by characters: Int) -> Bool
}

/// A text field of iOS, with all that it can do: cursor, loupe, selection and edit menu.
///
/// iOS brings no second keyboard for it, and gives it nothing of what a keyboard types: `textDocumentProxy` still means
/// the app. So the keys write in here by themselves.
///
/// Only with Full Access. Without it, a keyboard has crashed on some versions of iOS as soon as a text field in it got the
/// focus.
final class SearchTextField: UITextField, SearchText, UITextFieldDelegate {
    var onChange: (() -> Void)?
    var written: String { text ?? "" }
    let hasCursor = true
    /// Everything reacts, also what is to the left of the text.
    private let textStart: CGFloat

    init(name: String, identifier: String, textStart: CGFloat) {
        self.textStart = textStart
        super.init(frame: .zero)
        delegate = self
        font = .searchField
        adjustsFontForContentSizeCategory = true
        textColor = Theme.text
        attributedPlaceholder = NSAttributedString(
            string: name, attributes: [.foregroundColor: Theme.mutedText])
        accessibilityLabel = name
        accessibilityIdentifier = identifier

        autocapitalizationType = .none
        autocorrectionType = .no
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inlinePredictionType = .no
        mathExpressionCompletionType = .no
        writingToolsBehavior = .none

        // The first tap is for the view behind it, which opens the search.
        isUserInteractionEnabled = false
        addAction(UIAction { [weak self] _ in self?.onChange?() }, for: .editingChanged)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func open() {
        isUserInteractionEnabled = true
        becomeFirstResponder()
    }

    func close() {
        resignFirstResponder()
        isUserInteractionEnabled = false
        text = nil
    }

    // MARK: The keys

    var cursor: CursorContext {
        // Without the focus there is no cursor. It comes back at the end.
        guard isFirstResponder, let selection = selectedTextRange else {
            return CursorContext(before: written, after: nil, field: nil)
        }
        return CursorContext(
            before: textRange(from: beginningOfDocument, to: selection.start).flatMap(text(in:)),
            after: textRange(from: selection.end, to: endOfDocument).flatMap(text(in:)),
            hasSelection: !selection.isEmpty, field: nil)
    }

    func write(_ edit: OwnField.Edit) {
        let cursor = cursor
        guard takeFocus(), let selection = selectedTextRange else {
            text = cursor.before.dropLast(edit.deletions) + edit.insertion
            onChange?()
            return
        }
        if edit.deletions > 0 {
            select(from: selection.start, by: cursor.distance(passing: -edit.deletions), to: selection.end)
        }
        if edit.insertion.isEmpty { deleteBackward() } else { insertText(edit.insertion) }
        onChange?()
    }

    func empty() {
        text = nil
        onChange?()
    }

    func moveCursor(by characters: Int) -> Bool {
        guard takeFocus(), let selection = selectedTextRange else { return false }
        let distance = cursor.distance(passing: characters)
        // It leaves a selection on the side to which the finger goes.
        guard distance != 0 || !selection.isEmpty else { return false }
        select(from: characters < 0 ? selection.start : selection.end, by: distance)
        return true
    }

    /// iOS can take the focus away while the search is open. The next key brings it back, so that it writes where the user
    /// sees it.
    private func takeFocus() -> Bool {
        guard !isFirstResponder else { return true }
        guard becomeFirstResponder() else { return false }
        select(from: endOfDocument, by: 0)
        return true
    }

    /// - Parameter end: nil for a cursor without a selection.
    private func select(from place: UITextPosition, by distance: Int, to end: UITextPosition? = nil) {
        guard let start = position(from: place, offset: distance) else { return }
        selectedTextRange = textRange(from: start, to: end ?? start)
    }

    // MARK: What iOS writes and offers

    /// Paste, above all. What does not fit as it is goes in as far as it fits.
    func textField(
        _ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
    ) -> Bool {
        let text = written as NSString
        let place = CursorContext(
            before: text.substring(to: range.location), after: text.substring(from: NSMaxRange(range)),
            field: nil)
        let fitting = OwnField.fitting(string, at: place)
        guard fitting != string else { return true }
        if !fitting.isEmpty, let start = position(from: beginningOfDocument, offset: range.location) {
            select(from: start, by: 0, to: position(from: start, offset: range.length))
            insertText(fitting)
            onChange?()
        }
        return false
    }

    /// Cut, Copy, Paste, Select and Select All. The others, such as Translate and AutoFill, bring up pages for which a
    /// keyboard has no room.
    func textField(
        _ textField: UITextField, editMenuForCharactersIn range: NSRange, suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        let edit = suggestedActions.filter { ($0 as? UIMenu)?.identifier == .standardEdit }
        // Nil is the whole menu of iOS, which is better than none.
        return edit.isEmpty ? nil : UIMenu(children: edit)
    }

    /// VoiceOver says "search field" after the name.
    override var accessibilityTraits: UIAccessibilityTraits {
        get { super.accessibilityTraits.union(.searchField) }
        set { super.accessibilityTraits = newValue }
    }

    // MARK: Layout

    private func textPlace(in bounds: CGRect) -> CGRect {
        CGRect(x: textStart, y: 0, width: max(0, bounds.width - textStart), height: bounds.height)
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect { textPlace(in: bounds) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { textPlace(in: bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { textPlace(in: bounds) }
}

/// The same without Full Access, only drawn. It never gets the focus, and everything happens at the end of the text.
final class DrawnSearchText: UIView, SearchText {
    var onChange: (() -> Void)?
    private(set) var written = ""
    var cursor: CursorContext { CursorContext(before: written, after: nil, field: nil) }
    let hasCursor = false

    private let name: String
    private let textStart: CGFloat
    private let label = UILabel()
    private let caret = UIView()
    private static let caretWidth: CGFloat = 2

    init(name: String, textStart: CGFloat) {
        self.name = name
        self.textStart = textStart
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        label.font = .searchField
        label.adjustsFontForContentSizeCategory = true
        // The end is what the user has just typed.
        label.lineBreakMode = .byTruncatingHead
        caret.backgroundColor = Theme.accent
        caret.layer.cornerRadius = Self.caretWidth / 2
        caret.isHidden = true
        for view in [label, caret] { addSubview(view) }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self]) {
            (view: DrawnSearchText, _) in view.setNeedsLayout()
        }
        update()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func open() {
        caret.isHidden = false
        blink()
    }

    func close() {
        caret.isHidden = true
        caret.layer.removeAllAnimations()
        written = ""
        update()
    }

    func write(_ edit: OwnField.Edit) { change(to: written.dropLast(edit.deletions) + edit.insertion) }
    func empty() { change(to: "") }
    func moveCursor(by characters: Int) -> Bool { false }

    private func change(to new: String) {
        written = new
        update()
        blink()
        onChange?()
    }

    private func update() {
        label.text = written.isEmpty ? name : written
        label.textColor = written.isEmpty ? Theme.mutedText : Theme.text
        setNeedsLayout()
    }

    /// Starts again with each letter, so the caret is there while somebody types.
    private func blink() {
        guard !Motion.isReduced else { return }
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0, 1]
        blink.keyTimes = [0, 0.5, 0.6, 0.9, 1]
        blink.duration = 1.1
        blink.repeatCount = .infinity
        // iOS ends it when the keyboard goes, and the search ends then too.
        caret.layer.add(blink, forKey: "blink")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = CGRect(
            x: textStart, y: 0, width: max(0, bounds.width - textStart - Self.caretWidth),
            height: bounds.height)
        // A label ends before a space at its end, and the caret has to move with it.
        let width = (written as NSString).size(withAttributes: [.font: label.font as Any]).width
        let line = label.font.lineHeight
        caret.frame = CGRect(
            x: textStart + min(width, label.frame.width), y: (bounds.height - line) / 2,
            width: Self.caretWidth, height: line)
    }
}

extension UIFont {
    /// One row. Larger text would push the cross out.
    fileprivate static var searchField: UIFont { .label(.systemFont(ofSize: 17), max: 20) }
}
