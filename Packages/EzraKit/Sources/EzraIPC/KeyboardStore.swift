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

    /// A new keyboard process continues the request of the last one.
    public func readIntent() throws -> IntentRecord? {
        try files.read(IntentRecord.self, at: files.intent)
    }

    public func writeSeen(at now: Date) throws {
        try files.write(KeyboardSeenRecord(lastSeenAt: now), to: files.keyboardSeen)
    }

    /// Call this before inserting a result. Returns true for exactly one caller, even if two keyboard
    /// processes see the same result. Insert automatically only if it returns true, and read the result again
    /// first: if it is gone, another keyboard has delivered it.
    public func claim(_ requestId: UUID, at now: Date) throws -> Bool {
        try files.create(ReceiptRecord(requestId: requestId, claimedAt: now), at: files.receipt(requestId))
    }

    /// Call this after inserting. Without an earlier claim, `now` is also used as the claim time.
    ///
    /// - Parameter mayLearn: whether the app may count the words of this text. See `ReceiptRecord`.
    public func markDelivered(_ requestId: UUID, at now: Date, mayLearn: Bool = false) throws {
        let claimedAt = try readReceipt(requestId)?.claimedAt ?? now
        try files.write(
            ReceiptRecord(
                requestId: requestId, claimedAt: claimedAt, deliveredAt: now, mayLearn: mayLearn ? true : nil),
            to: files.receipt(requestId))
    }

    public func readReceipt(_ requestId: UUID) throws -> ReceiptRecord? {
        try files.read(ReceiptRecord.self, at: files.receipt(requestId))
    }

    /// Deletes receipts whose result is gone. A receipt must outlive its result, or the result could be
    /// inserted again.
    ///
    /// The order matters. A receipt in the list was written while its result existed, so a result that is
    /// missing afterwards was deleted by the host and never comes back. Listing the results first could miss
    /// one that is just being written, and delete its receipt.
    public func deleteOrphanedReceipts() throws {
        try deleteOrphanedReceipts(betweenLists: {})
    }

    /// Tests use `betweenLists` to let other processes act at the worst moment.
    func deleteOrphanedReceipts(betweenLists: () throws -> Void) throws {
        let receipts = try files.requestIds(in: files.receipts)
        try betweenLists()
        let results = Set(try files.requestIds(in: files.results))
        for id in receipts where !results.contains(id) {
            try files.delete(files.receipt(id))
        }
    }

    // MARK: Files the host owns

    public func readStatus() throws -> StatusRecord? {
        try files.read(StatusRecord.self, at: files.status)
    }

    public func readMeter() throws -> MeterReading? {
        try files.readMeter()
    }

    public func readResult(_ requestId: UUID) throws -> ResultRecord? {
        try files.read(ResultRecord.self, at: files.result(requestId))
    }
}
