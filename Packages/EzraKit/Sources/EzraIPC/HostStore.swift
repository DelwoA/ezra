import Foundation

/// The host app's side of the IPC folder. The host is the only writer of the status and the results.
public struct HostStore: Sendable {
    private let files: IPCFiles

    public init(directory: URL) {
        files = IPCFiles(root: directory)
    }

    /// Makes the folder if needed. Call at launch.
    public func excludeFromBackup() throws {
        try files.excludeFromBackup()
    }

    // MARK: Files the host owns

    public func writeStatus(_ status: StatusRecord) throws {
        try files.write(status, to: files.status, through: files.unfinishedStatus)
    }

    /// The host reads its own status once at launch, to find work an earlier process left unfinished.
    public func readStatus() throws -> StatusRecord? {
        try files.read(StatusRecord.self, at: files.status)
    }

    public func writeResult(_ result: ResultRecord) throws {
        try files.write(result, to: files.result(result.requestId))
    }

    public func readResult(_ requestId: UUID) throws -> ResultRecord? {
        try files.read(ResultRecord.self, at: files.result(requestId))
    }

    public func deleteResult(_ requestId: UUID) throws {
        try files.delete(files.result(requestId))
    }

    public func writeMeter(_ level: Float) throws {
        try files.writeMeter(level)
    }

    func readMeter() throws -> MeterReading? {
        try files.readMeter()
    }

    /// Deletes every result that was delivered, has expired, is damaged, or was written by an incompatible
    /// version. One file that cannot be read does not keep the others.
    ///
    /// A result that is kept for a day goes at once when nobody can insert it any more.
    ///
    /// - Parameters:
    ///   - saved: the requests whose recording is still there. Without its result, a recording would become the same text
    ///     again.
    ///   - learn: gets each text that `deleteDelivered` returns.
    public func deleteFinishedResults(
        now: Date, except saved: Set<UUID> = [], learn: (String) -> Void = { _ in }
    ) throws {
        // Nil while iOS keeps the files closed. Then nobody knows what the user wants, and everything stays.
        let intent = (try? readIntent()) ?? nil
        for id in try files.requestIds(in: files.results) where !saved.contains(id) {
            let result: ResultRecord?
            do {
                result = try files.read(ResultRecord.self, at: files.result(id))
            } catch is DecodingError {
                result = nil
            } catch {
                // After a restart iOS keeps files closed until the first unlock. Try again later.
                continue
            }
            let receipt = (try? readReceipt(id)) ?? nil
            let isWanted = intent.map { $0.requestId == id && $0.desired != .cancel } ?? true
            let isUseless = result?.keepUntil != nil && !isWanted
            if receipt?.deliveredAt != nil {
                if let text = try deleteDelivered(id) { learn(text) }
            } else if isUseless || result?.isExpired(at: now) ?? true {
                try files.delete(files.result(id))
            }
        }
    }

    /// Deletes a result whose receipt shows delivery, and returns its text if its words may be counted.
    ///
    /// The file goes first, so counting can never delay that, and if this process dies in between, the words are not
    /// counted and never counted twice. If the file stays, nobody gets the text, and the next call tries again.
    func deleteDelivered(_ requestId: UUID) throws -> String? {
        let result = (try? readResult(requestId)) ?? nil
        let receipt = (try? readReceipt(requestId)) ?? nil
        try files.delete(files.result(requestId))
        return receipt?.deliveredAt != nil && receipt?.mayLearn == true ? result?.text : nil
    }

    /// Deletes what an earlier process was still writing when it ended. Such a file can hold dictated text.
    /// Call only at launch: during a write, the unfinished file is a normal one.
    public func deleteUnfinishedResults() throws {
        try files.deleteEverythingButRecords(in: files.results)
    }

    // MARK: Files the keyboard owns

    public func readIntent() throws -> IntentRecord? {
        try files.read(IntentRecord.self, at: files.intent)
    }

    public func readReceipt(_ requestId: UUID) throws -> ReceiptRecord? {
        try files.read(ReceiptRecord.self, at: files.receipt(requestId))
    }

    public func readKeyboardSeen() throws -> KeyboardSeenRecord? {
        try files.read(KeyboardSeenRecord.self, at: files.keyboardSeen)
    }
}
