import Foundation

/// What the keyboard may do with a result.
public enum DeliveryDecision: Equatable, Sendable {
    case insertAutomatically
    /// Show "Insert last dictation" and let the user decide.
    case offer
    case nothing

    /// Never inserts twice. A receipt without `deliveredAt` means a keyboard stopped somewhere around the
    /// insertion, so the text may already be in the document and only the user can tell.
    public static func decide(
        result: ResultRecord?, receipt: ReceiptRecord?, isSameField: Bool, now: Date
    ) -> DeliveryDecision {
        guard let result, !result.isExpired(at: now) else { return .nothing }
        if let receipt {
            return receipt.deliveredAt == nil ? .offer : .nothing
        }
        return isSameField ? .insertAutomatically : .offer
    }
}
