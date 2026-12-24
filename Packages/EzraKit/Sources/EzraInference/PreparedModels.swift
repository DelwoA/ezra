import Foundation

/// What Core ML prepared for the phone's chip. It is several hundred megabytes for each speech model.
///
/// Core ML keeps it in the app's caches, apart for each installation of the app. After an update it prepares the model
/// again and never reads the old copy, which iOS deletes only when the phone runs out of storage.
public struct PreparedModels {
    private let cache: URL
    private let record: URL
    private let installation: String

    /// - Parameters:
    ///   - caches: the folder of the app for things that can be made again.
    ///   - bundleID: names the folder in it that belongs to iOS's own frameworks.
    ///   - record: a small file that says which installation the copies belong to.
    public init(
        caches: URL, bundleID: String, record: URL, installation: String = Bundle.main.bundlePath
    ) {
        // The name is Core ML's own. If it changes, nothing is found and nothing is deleted.
        cache = caches.appending(path: "\(bundleID)/com.apple.e5rt.e5bundlecache")
        self.record = record
        self.installation = installation
    }

    /// Call at launch, before any model is loaded, and again once the files are open if they were not. Best effort: the
    /// app works the same with the old copies.
    public func removeThoseOfOldInstallations() {
        do {
            guard try String(contentsOf: record, encoding: .utf8) != installation else { return }
        } catch CocoaError.fileReadNoSuchFile {
            // The first launch of a version that writes the record. The copies are from before the update.
        } catch {
            // The files are still closed after a restart of the phone. The copies may be the current ones, and the
            // caller comes back.
            return
        }
        try? FileManager.default.removeItem(at: cache)
        // Last: a crash before this line repeats a step that has nothing left to delete.
        try? FileManager.default.createDirectory(
            at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(installation.utf8).write(to: record, options: .atomic)
    }
}
