import Foundation

/// The keyboard's side of the IPC folder. The keyboard is the only writer of the intent, the receipts and
/// the keyboard-seen marker. Every write needs Full Access.
public struct KeyboardStore: Sendable {
    private let files: IPCFiles

    public init(directory: URL) {
        files = IPCFiles(root: directory)
    }

    // MARK: Files the keyboard owns

    public func writeIntent(_ intent: IntentRecord) throws {
        try files.write(intent, to: files.intent)
    }

    public func writeSeen(at now: Date) throws {
        try files.write(KeyboardSeenRecord(lastSeenAt: now), to: files.keyboardSeen)
    }

    /// Call this before inserting a result. Returns true for exactly one caller, even if two keyboard
    /// processes see the same result. Insert automatically only if it returns true.
    public func claim(_ requestId: UUID, at now: Date) throws -> Bool {
        try files.create(ReceiptRecord(requestId: requestId, claimedAt: now), at: files.receipt(requestId))
    }

    /// Call this after inserting. Without an earlier claim, `now` is also used as the claim time.
    public func markDelivered(_ requestId: UUID, at now: Date) throws {
        let claimedAt = try readReceipt(requestId)?.claimedAt ?? now
        try files.write(
            ReceiptRecord(requestId: requestId, claimedAt: claimedAt, deliveredAt: now),
            to: files.receipt(requestId))
    }

    public func readReceipt(_ requestId: UUID) throws -> ReceiptRecord? {
        try files.read(ReceiptRecord.self, at: files.receipt(requestId))
    }

    /// Deletes receipts whose result is gone. A receipt must outlive its result, or the result could be
    /// inserted again.
    public func deleteOrphanedReceipts() throws {
        let results = Set(try files.requestIds(in: files.results))
        for id in try files.requestIds(in: files.receipts) where !results.contains(id) {
            try files.delete(files.receipt(id))
        }
    }

    // MARK: Files the host owns

    public func readStatus() throws -> StatusRecord? {
        try files.read(StatusRecord.self, at: files.status)
    }

    public func readResult(_ requestId: UUID) throws -> ResultRecord? {
        try files.read(ResultRecord.self, at: files.result(requestId))
    }
}
