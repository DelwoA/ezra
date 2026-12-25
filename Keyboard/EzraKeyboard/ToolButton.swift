import UIKit

/// A symbol at the top of the keyboard. It has no background until a finger lands on it, and what reacts is as high as
/// the row it is in.
final class ToolButton: UIButton {
    // What is drawn.
    private static let size: CGFloat = 38
    private static let radius: CGFloat = 11
    private static let width: CGFloat = 44

    /// The name of an SF Symbol.
    var symbol: String { didSet { if symbol != oldValue { showSymbol() } } }
    private let symbolSize: CGFloat

    init(
        _ symbol: String, label: String, identifier: String, symbolSize: CGFloat = 18,
        color: UIColor = Theme.secondaryText
    ) {
        self.symbol = symbol
        self.symbolSize = symbolSize
        super.init(frame: .zero)
        configuration = .plain()
        showSymbol()
        configuration?.baseForegroundColor = color
        setFill(.clear, pressed: Theme.tool)
        accessibilityLabel = label
        accessibilityIdentifier = identifier
        // With only a symbol it would be 20 points wide. Not required, because a row makes a hidden button 0 points
        // wide.
        let width = widthAnchor.constraint(equalToConstant: Self.width)
        width.priority = .required - 1
        width.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func showSymbol() { configuration?.image = .symbol(symbol, size: symbolSize, weight: .medium) }

    /// - Parameter height: of the row.
    func use(height: CGFloat) {
        setShape(
            cornerRadius: Self.radius, inset: (height - Self.size) / 2,
            sideInset: (Self.width - Self.size) / 2)
    }
}
