import CoreGraphics

/// "Recording saved" stands above the keys, beside suggested words. It is wider than one of the three places for words, and
/// on a small iPhone it is worth more than the second word.
public struct WideOffer: Equatable, Sendable {
    /// A narrower place would cut most words off.
    private static let narrowestWord: CGFloat = 56

    public let width: CGFloat
    /// One or two, all as wide as each other.
    public let wordCount: Int

    /// - Parameters:
    ///   - wanted: how wide the offer is with all of its text.
    ///   - space: between the clipboard and the microphone.
    public init(wanted: CGFloat, in space: CGFloat) {
        width = max(0, min(wanted, space - Self.narrowestWord))
        wordCount = space - width >= 2 * Self.narrowestWord ? 2 : 1
    }
}
