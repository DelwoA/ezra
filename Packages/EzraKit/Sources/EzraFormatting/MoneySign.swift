/// The sign on the key for money. It follows the region, as on Apple's keyboard.
public struct MoneySign: Equatable, Sendable {
    /// Only currencies with one sign that people write. All others get the dollar.
    private static let signs = [
        "EUR": "€", "GBP": "£", "JPY": "¥", "CNY": "¥", "KRW": "₩", "RUB": "₽", "INR": "₹", "TRY": "₺",
        "ILS": "₪", "VND": "₫", "UAH": "₴", "KZT": "₸", "NGN": "₦", "PHP": "₱",
    ]
    private static let dollar = "$"
    /// What Apple's dollar key offers.
    private static let others = ["₽", "¥", "€", "¢", "£", "₩"]
    /// The ones that also have a key on #+=.
    private static let onSymbols = ["€", "£", "¥"]

    let sign: String

    /// - Parameter currency: its code of three letters, such as "EUR".
    public init(currency: String? = nil) {
        sign = currency.flatMap { Self.signs[$0] } ?? Self.dollar
    }

    /// What holding the key offers. The dollar takes the place of the sign that is on the key.
    var menu: [String] {
        guard sign != Self.dollar else { return Self.others }
        return Self.others.contains(sign)
            ? Self.others.map { $0 == sign ? Self.dollar : $0 } : [Self.dollar] + Self.others
    }

    /// - Parameter character: as the US keyboard has it.
    func key(for character: Character) -> Key {
        let character = String(character)
        guard sign != Self.dollar else { return .character(character) }
        if character == Self.dollar { return .character(sign) }
        // The dollar stays one tap away: in place of the sign that has moved, or else of the last one.
        let place = Self.onSymbols.contains(sign) ? sign : Self.onSymbols.last
        return .character(character == place ? Self.dollar : character)
    }
}
