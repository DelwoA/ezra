import Foundation

/// Up to build 6, a page for testing could download a language model of 530 MB. This deletes what it left on the phone.
///
/// Build 7 is the first one with this. It can go from the first build after March 2027 on, together with its key in
/// `AppSettings`: TestFlight lets nobody open build 6 for longer than 90 days.
public struct RemovedLanguageModel: Sendable {
    /// No speech model has this id. The two kinds shared the storage.
    static let id = "qwen3.5-0.8b-q4_k_m"

    private let storage: ModelStorage
    private let downloader: ModelDownloader
    private let folders: [URL]

    /// - Parameter support: the folder that also held the file of its load guard.
    public init(storage: ModelStorage, support: URL, downloader: ModelDownloader) {
        self.storage = storage
        self.downloader = downloader
        folders = [
            storage.stagingFolder(Self.id), storage.installedFolder(Self.id),
            support.appending(path: "LanguageModelLoadGuard"),
        ]
    }

    /// Call at each launch. Best effort, and it keeps no record: whatever is left after an error, a crash, or a
    /// download that iOS hands over late is deleted at the next launch.
    /// - Returns: false if there was nothing to delete.
    @concurrent public func delete() async -> Bool {
        guard folders.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            return false
        }
        // First, or the download would write into the folder again.
        await downloader.cancelTasks(under: "staging/\(Self.id)/")
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        return true
    }
}
