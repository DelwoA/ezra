/// Which keys a field gets, besides the letters. The keyboard finds out from what the app says about the field.
public enum FieldKind: Equatable, Sendable {
    case text
    /// A web address. It has no space bar.
    case address
    /// One field for an address or a search, as in a browser.
    case webSearch
    case mail
    /// For names with "@" and tags with "#".
    case social
    /// Numbers and signs. It opens with 123 and has no emoji.
    case numbers
    /// Nothing but digits, on a pad of large keys.
    ///
    /// - Parameter sign: what else such a number can have: a decimal sign, or the "+" of a phone number.
    case digits(sign: String?)

    /// The keys that a field opens with, and that come back from the others.
    public var home: KeyLayer {
        switch self {
        case .text, .address, .webSearch, .mail, .social: .letters
        case .numbers, .digits: .numbers
        }
    }

    public var hasEmoji: Bool { home == .letters }

    /// Curly quotes would break an address or a number.
    public var isProse: Bool {
        switch self {
        case .text, .webSearch, .social: true
        case .address, .mail, .numbers, .digits: false
        }
    }
}

/// The endings of web addresses that a held ".com" offers.
public struct WebEndings: Equatable, Sendable {
    static let com = ".com"
    /// The United Kingdom is the only region whose ending is not its code.
    private static let exceptions = ["GB": "uk"]
    /// Regions whose code is no ending that anybody can register.
    private static let without: Set<String> = ["BL", "BQ", "BV", "EH", "MF", "SJ", "UM", "XK"]

    /// Without ".com", in the order of Apple's keyboard: that of the region first.
    let others: [String]

    /// - Parameter region: its code of two letters, such as "LK".
    public init(region: String? = nil) {
        let common = [".us", ".edu", ".org", ".net"]
        // "419" is Latin America.
        guard let region, region.count == 2, !Self.without.contains(region) else {
            others = common
            return
        }
        let own = "." + (Self.exceptions[region] ?? region.lowercased())
        others = [own] + common.filter { $0 != own }
    }
}
