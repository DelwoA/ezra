import Foundation
import Synchronization

public enum DownloadError: Error, Equatable {
    case http(status: Int)
}

/// The only code in the app that uses the network. scripts/check-boundaries.sh enforces it.
///
/// With a background configuration, iOS continues the downloads while the app is suspended or closed. Each
/// task carries its `FileRequest`, so a later launch can still put a finished file in its place.
public final class ModelDownloader: NSObject, FileTransport, URLSessionDownloadDelegate {
    public static let server = URL(string: "https://huggingface.co")!

    private struct Waiter {
        let continuation: CheckedContinuation<Void, any Error>
        let progress: @Sendable (Int64) -> Void
    }

    private struct State {
        var session: URLSession?
        var waiters: [Int: Waiter] = [:]
        /// Set when the file arrived but cannot be used. The task itself ends without an error then.
        var failures: [Int: any Error] = [:]
        /// Tasks that ended before anyone waited for them.
        var unclaimed: [Int: Result<Void, any Error>] = [:]
        var eventsHandler: (@Sendable () -> Void)?
    }

    private let root: URL
    private let server: URL
    private let state = Mutex(State())

    /// - Parameters:
    ///   - root: the storage root that requests are relative to.
    ///   - configuration: a background configuration in the app.
    public init(root: URL, configuration: URLSessionConfiguration, server: URL = ModelDownloader.server) {
        self.root = root
        self.server = server
        super.init()
        // Created now, not at the first download: iOS then delivers what finished while the app was closed.
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        state.withLock { $0.session = session }
    }

    /// A downloader whose transfers continue while the app is suspended or closed.
    /// - Parameter identifier: must stay the same between launches, and only one downloader may use it.
    public static func background(root: URL, identifier: String) -> ModelDownloader {
        ModelDownloader(root: root, configuration: .background(withIdentifier: identifier))
    }

    /// The app passes on iOS's completion handler. It is called once every waiting event was handled.
    public func setBackgroundEventsHandler(_ handler: @escaping @Sendable () -> Void) {
        state.withLock { $0.eventsHandler = handler }
    }

    /// True if iOS is still downloading files from an earlier launch.
    public func hasRunningTasks(under folder: String) async -> Bool {
        await !tasks(under: folder).isEmpty
    }

    /// Stops these downloads and keeps nothing to continue them.
    func cancelTasks(under folder: String) async {
        for task in await tasks(under: folder) { task.cancel() }
    }

    private func tasks(under folder: String) async -> [URLSessionDownloadTask] {
        await tasks().filter { Self.request(of: $0)?.destination.hasPrefix(folder) == true }
    }

    public func download(_ request: FileRequest, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let resumeFile = root.appending(path: request.resumeData)
        let resumeData = try? Data(contentsOf: resumeFile)
        do {
            try await run(request, resumeData: resumeData, progress: progress)
        } catch  where resumeData != nil && !(error is CancellationError) && !Task.isCancelled {
            // The saved address may have expired, or the data may be unusable. Start this file again, once.
            try? FileManager.default.removeItem(at: resumeFile)
            try await run(request, resumeData: nil, progress: progress)
        }
        try? FileManager.default.removeItem(at: resumeFile)
    }

    private func run(
        _ request: FileRequest, resumeData: Data?, progress: @escaping @Sendable (Int64) -> Void
    ) async throws {
        try Task.checkCancellation()
        let running = await tasks().first { Self.request(of: $0) == request && $0.state == .running }
        let task = try running ?? makeTask(request, resumeData: resumeData)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let ended = state.withLock { state in
                    let ended = state.unclaimed.removeValue(forKey: task.taskIdentifier)
                    if ended == nil {
                        state.waiters[task.taskIdentifier] = Waiter(
                            continuation: continuation, progress: progress)
                    }
                    return ended
                }
                if let ended { return continuation.resume(with: ended) }
                task.resume()
                // The handler below did nothing if the cancellation came before the waiter was stored.
                if Task.isCancelled { task.cancel(byProducingResumeData: { _ in }) }
            }
        } onCancel: {
            let isWaiting = state.withLock { $0.waiters[task.taskIdentifier] != nil }
            // The resume data also arrives with the task's error, which is where it is saved.
            if isWaiting { task.cancel(byProducingResumeData: { _ in }) }
        }
    }

    private func makeTask(_ request: FileRequest, resumeData: Data?) throws -> URLSessionDownloadTask {
        let description = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        let session = state.withLock { $0.session! }
        let task =
            resumeData.map(session.downloadTask(withResumeData:))
            ?? session.downloadTask(with: server.appending(path: request.remotePath))
        task.taskDescription = description
        return task
    }

    private func tasks() async -> [URLSessionDownloadTask] {
        let session = state.withLock { $0.session! }
        return await session.allTasks.compactMap { $0 as? URLSessionDownloadTask }
    }

    private static func request(of task: URLSessionTask) -> FileRequest? {
        task.taskDescription.flatMap { try? JSONDecoder().decode(FileRequest.self, from: Data($0.utf8)) }
    }

    // MARK: URLSessionDownloadDelegate

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        state.withLock { $0.waiters[downloadTask.taskIdentifier]?.progress }?(totalBytesWritten)
    }

    public func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        do {
            // A 404 page is also a successful download.
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 || status == 206 else { throw DownloadError.http(status: status) }
            guard let request = Self.request(of: downloadTask) else { throw CocoaError(.fileNoSuchFile) }
            // The file must move before this method returns.
            try place(location, at: root.appending(path: request.destination))
        } catch {
            state.withLock { $0.failures[downloadTask.taskIdentifier] = error }
        }
    }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
    ) {
        if let error { saveResumeData(from: error, of: task) }
        let waiter = state.withLock { state -> (Waiter, Result<Void, any Error>)? in
            let failure = state.failures.removeValue(forKey: task.taskIdentifier)
            let result: Result<Void, any Error> =
                if (error as? URLError)?.code == .cancelled {
                    .failure(CancellationError())
                } else if let error = error ?? failure {
                    .failure(error)
                } else {
                    .success(())
                }
            if let waiter = state.waiters.removeValue(forKey: task.taskIdentifier) { return (waiter, result) }
            state.unclaimed[task.taskIdentifier] = result
            return nil
        }
        if let (waiter, result) = waiter { waiter.continuation.resume(with: result) }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let handler = state.withLock { state in
            defer { state.eventsHandler = nil }
            return state.eventsHandler
        }
        handler?()
    }

    // MARK: Files

    private func place(_ file: URL, at destination: URL) throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    /// Saving is best effort. Without the data, the file starts from the beginning.
    private func saveResumeData(from error: any Error, of task: URLSessionTask) {
        guard let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data,
            let request = Self.request(of: task)
        else { return }
        let file = root.appending(path: request.resumeData)
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
