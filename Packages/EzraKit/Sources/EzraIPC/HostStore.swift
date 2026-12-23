import Foundation

/// The host app's side of the IPC folder. The host is the only writer of the status and the results.
public struct HostStore: Sendable {
    private let files: IPCFiles

    public init(directory: URL) {
        files = IPCFiles(root: directory)
    }

    // MARK: Files the host owns

    public func writeStatus(_ status: StatusRecord) throws {
        try files.write(status, to: files.status)
    }

    /// The host reads its own status once at launch, to find work an earlier process left unfinished.
    public func readStatus() throws -> StatusRecord? {
        try files.read(StatusRecord.self, at: files.status)
    }

    public func writeResult(_ result: ResultRecord) throws {
        try files.write(result, to: files.result(result.requestId))
    }

    public func deleteResult(_ requestId: UUID) throws {
        try files.delete(files.result(requestId))
    }

    public func writeMeter(_ level: Float) throws {
        try files.writeMeter(level)
    }

    /// Deletes every result that was delivered, has expired, or was written by an incompatible version.
    public func deleteFinishedResults(now: Date) throws {
        for id in try files.requestIds(in: files.results) {
            let result = try files.read(ResultRecord.self, at: files.result(id))
            let isDelivered = try files.read(ReceiptRecord.self, at: files.receipt(id))?.deliveredAt != nil
            if isDelivered || result?.isExpired(at: now) ?? true {
                try files.delete(files.result(id))
            }
        }
    }

    // MARK: Files the keyboard owns

    public func readIntent() throws -> IntentRecord? {
        try files.read(IntentRecord.self, at: files.intent)
    }

    public func readKeyboardSeen() throws -> KeyboardSeenRecord? {
        try files.read(KeyboardSeenRecord.self, at: files.keyboardSeen)
    }
}
