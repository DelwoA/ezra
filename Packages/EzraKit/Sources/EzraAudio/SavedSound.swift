import Foundation
import Synchronization

/// The recordings whose text is not written yet, so that a dictation outlives the app.
///
///     <folder>/<requestId>.pcm      16 kHz, mono, 16 bit, without a header, because a crash would leave a wrong one
///     <folder>/<requestId>.tried    empty: writing its text has started, and has not ended
///
/// This only reads and writes. `HostSession` decides which recording stays. The folder must be in the app's own
/// container, where the keyboard cannot look.
public struct SoundFolder: Sendable {
    public struct Sound: Equatable, Sendable {
        public let requestId: UUID
        /// When the last of it was written.
        public let changedAt: Date
        public let duration: Duration
        /// Writing its text has started before. It may be what ended the app.
        public let wasTried: Bool
    }

    private static let sampleSize = MemoryLayout<Int16>.size
    private static let loudest = Float(Int16.max)
    /// A file can be written while the iPhone is locked if it was open before. Once it is closed, nobody can open it
    /// until the unlock.
    private static let protection: [FileAttributeKey: any Sendable] = [
        .protectionKey: FileProtectionType.completeUnlessOpen
    ]

    private let url: URL

    public init(_ url: URL) {
        self.url = url
    }

    private func file(of requestId: UUID) -> URL { url.appending(path: "\(requestId.uuidString).pcm") }
    private func mark(of requestId: UUID) -> URL { url.appending(path: "\(requestId.uuidString).tried") }

    /// Needs only what iOS tells about a locked iPhone's files too. Throws if a part of the answer is missing.
    public func sounds() throws -> [Sound] {
        let names: Set<String>
        do {
            names = Set(try FileManager.default.contentsOfDirectory(atPath: url.path))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try names.compactMap { name in
            guard name.hasSuffix(".pcm"), let id = UUID(uuidString: String(name.dropLast(".pcm".count)))
            else { return nil }
            let facts: [FileAttributeKey: Any]
            do {
                facts = try FileManager.default.attributesOfItem(atPath: file(of: id).path)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
            guard let changedAt = facts[.modificationDate] as? Date, let size = facts[.size] as? Int
            else { throw CocoaError(.fileReadUnknown) }
            return Sound(
                requestId: id, changedAt: changedAt,
                duration: PCM16kMono.duration(ofSamples: size / Self.sampleSize),
                wasTried: names.contains(mark(of: id).lastPathComponent))
        }
    }

    /// Reads the whole recording, so not on the main actor. The last byte of a write that never ended is left out.
    public func samples(of requestId: UUID) throws -> PCM16kMono {
        PCM16kMono(samples: Self.samples(in: try Data(contentsOf: file(of: requestId))))
    }

    /// The same, a part at a time, for a process that has no room for a long recording. Fewer at the end, and none after it.
    public func samples(of requestId: UUID, from first: Int, count: Int) throws -> [Float] {
        let handle = try FileHandle(forReadingFrom: file(of: requestId))
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(first * Self.sampleSize))
        return Self.samples(in: try handle.read(upToCount: count * Self.sampleSize) ?? Data())
    }

    /// Whether a part of it was written less than so long ago. Another process may still be recording it.
    public func hasGrown(_ requestId: UUID, within time: Duration) throws -> Bool {
        let facts = try FileManager.default.attributesOfItem(atPath: file(of: requestId).path)
        guard let changedAt = facts[.modificationDate] as? Date else { throw CocoaError(.fileReadUnknown) }
        // Not negative, or a clock that was set back would make somebody wait for hours.
        return abs(changedAt.timeIntervalSinceNow) < time / .seconds(1)
    }

    private static func samples(in data: Data) -> [Float] {
        data.withUnsafeBytes { bytes in
            (0..<bytes.count / sampleSize).map { index in
                let sample = bytes.loadUnaligned(fromByteOffset: index * sampleSize, as: Int16.self)
                return Float(Int16(littleEndian: sample)) / loudest
            }
        }
    }

    /// The mark first, so that none is ever left alone. Deleting what is gone is not an error.
    public func delete(_ requestId: UUID) throws {
        try removeMark(of: requestId)
        try Self.remove(file(of: requestId))
    }

    /// For a recording from the future, whose age nobody knows.
    public func setDate(_ date: Date, of requestId: UUID) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: date], ofItemAtPath: file(of: requestId).path)
    }

    /// Call before its text is written. If that ends the app, the next launch does not try again by itself. Fails if the
    /// recording is gone, so that no mark is ever left alone.
    public func markAsTried(_ requestId: UUID) throws {
        guard FileManager.default.fileExists(atPath: file(of: requestId).path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try Data().write(to: mark(of: requestId))
    }

    /// Call after every outcome.
    public func removeMark(of requestId: UUID) throws {
        try Self.remove(mark(of: requestId))
    }

    private static func remove(_ url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    // MARK: Writing

    public func writer(for requestId: UUID) -> SoundWriter {
        SoundWriter(folder: self, requestId: requestId)
    }

    /// Makes the file and leaves it open. Fails if iOS does not protect it, or could put it into a backup.
    fileprivate func create(_ requestId: UUID) throws -> Int32 {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Self.protect(url.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = url
        try folder.setResourceValues(values)

        let path = file(of: requestId).path
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_APPEND, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        do {
            try Self.protect(path)
        } catch {
            close(descriptor)
            unlink(path)
            throw error
        }
        return descriptor
    }

    /// The tests run on a Mac, and not every Mac can protect a file like this. Without it, nothing is saved on an iPhone.
    private static func protect(_ path: String) throws {
        do {
            try FileManager.default.setAttributes(protection, ofItemAtPath: path)
        } catch {
            #if os(iOS)
                throw error
            #endif
        }
    }

    fileprivate static func bytes(of samples: [Float]) -> [Int16] {
        samples.map { sample in
            // A number that is none would end the app here.
            Int16((sample.isNaN ? 0 : min(max(sample, -1), 1)) * loudest).littleEndian
        }
    }
}

/// Appends one dictation to its file while it is recorded. The dictation goes on in memory whatever happens here.
///
/// Call it on the task that records, and never in the tap of the microphone or on the main actor.
public final class SoundWriter: Sendable {
    public enum Extent: Equatable, Sendable {
        /// Everything so far.
        case everything
        /// The iPhone is full. What was said before that is there.
        case beginning
        case nothing
    }

    private enum File {
        /// Nothing was said yet.
        case none
        case open(Int32)
        case closed
    }

    private let folder: SoundFolder
    private let requestId: UUID
    private let state = Mutex<(file: File, extent: Extent)>((.none, .nothing))
    /// `write(2)`. Tests fill the disk here.
    private let write: @Sendable (Int32, UnsafeRawBufferPointer) -> Int

    init(
        folder: SoundFolder, requestId: UUID,
        write: @escaping @Sendable (Int32, UnsafeRawBufferPointer) -> Int = {
            Darwin.write($0, $1.baseAddress, $1.count)
        }
    ) {
        self.folder = folder
        self.requestId = requestId
        self.write = write
    }

    deinit { close() }

    /// How much of the dictation is in the file.
    public var extent: Extent { state.withLock { $0.extent } }

    /// There is no `fsync`: what was written outlives the app, and only a dead battery can take the last seconds.
    public func append(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        state.withLock { state in
            if case .none = state.file {
                state.file = (try? folder.create(requestId)).map(File.open) ?? .closed
            }
            guard case .open(let descriptor) = state.file else { return }
            guard writeAll(samples, to: descriptor) else {
                // Also if there is room again later: a recording with a hole in it says something else.
                Darwin.close(descriptor)
                state.file = .closed
                if state.extent == .everything {
                    state.extent = .beginning
                } else {
                    try? folder.delete(requestId)
                }
                return
            }
            state.extent = .everything
        }
    }

    /// Call when the recording ends. From here on, nothing is written, and a file that was deleted never comes back.
    public func close() {
        state.withLock { state in
            if case .open(let descriptor) = state.file { Darwin.close(descriptor) }
            state.file = .closed
        }
    }

    private func writeAll(_ samples: [Float], to descriptor: Int32) -> Bool {
        SoundFolder.bytes(of: samples).withUnsafeBytes { bytes in
            var rest = bytes
            while !rest.isEmpty {
                let count = write(descriptor, rest)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                rest = UnsafeRawBufferPointer(rebasing: rest.dropFirst(count))
            }
            return true
        }
    }
}
