import Foundation

/// What the keyboard may do with a result.
public enum DeliveryDecision: Equatable, Sendable {
    case insertAutomatically
    /// Show "Insert last dictation" and let the user decide. `mayBeInserted` is true if a keyboard stopped in the middle
    /// of inserting it.
    case offer(mayBeInserted: Bool)
    case nothing

    /// Never inserts twice. A receipt without `deliveredAt` means a keyboard stopped somewhere around the
    /// insertion, so the text may already be in the document and only the user can tell.
    ///
    /// - Parameter askedAt: when the user took the last step of this dictation.
    public static func decide(
        result: ResultRecord?, receipt: ReceiptRecord?, isSameField: Bool, askedAt: Date, now: Date
    ) -> DeliveryDecision {
        guard let result, !result.isExpired(at: now) else { return .nothing }
        if let receipt {
            return receipt.deliveredAt == nil ? .offer(mayBeInserted: true) : .nothing
        }
        // The text of a recording that was cut off can come long after it, and the user has done something else since.
        let isLate = result.keepUntil != nil && abs(now.timeIntervalSince(askedAt)) >= ResultRecord.lifetime
        return isSameField && !isLate ? .insertAutomatically : .offer(mayBeInserted: false)
    }
}
