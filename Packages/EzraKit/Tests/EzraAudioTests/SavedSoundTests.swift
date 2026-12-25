import Foundation
import Synchronization
import Testing

@testable import EzraAudio

/// The recording that outlives the app.
struct SavedSoundTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "sound-\(UUID().uuidString)")
    private let id = UUID()
    private var folder: SoundFolder { SoundFolder(directory.appending(path: "Recordings")) }
    private var file: URL { directory.appending(path: "Recordings/\(id.uuidString).pcm") }

    private func tone(_ count: Int, from first: Int = 0) -> [Float] {
        (first..<first + count).map { Float(sin(Double($0) / 7)) * 0.8 }
    }

    private func size() throws -> Int { try Data(contentsOf: file).count }

    /// What a new process of the app finds, with the time of the last write left out.
    private func found() throws -> (duration: Duration, wasTried: Bool)? {
        try folder.sounds().first { $0.requestId == id }.map { ($0.duration, $0.wasTried) }
    }

    // Bug: the text of a recovered dictation differs from what was said, because samples are lost, doubled, out of
    // order, or read with another loudness.
    @Test func theSoundComesBackAsItWas() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = folder.writer(for: id)
        #expect(writer.extent == .nothing)
        let said = tone(4_800)
        for start in stride(from: 0, to: said.count, by: 1_600) {
            writer.append(Array(said[start..<start + 1_600]))
            #expect(writer.extent == .everything)
        }
        // The app dies here: nobody closes the file.
        let read = try folder.samples(of: id).samples
        #expect(read.count == said.count)
        #expect(zip(read, said).allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(try found()?.duration == .milliseconds(300))
        writer.close()
    }

    // Bug: one sample that is no number, or louder than the format allows, ends the app in the middle of a dictation.
    @Test func strangeSamplesEndNothing() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = folder.writer(for: id)
        writer.append([.nan, .infinity, -.infinity, 1.5, -1.5, 0])
        #expect(try folder.samples(of: id).samples == [0, 1, -1, 1, -1, 0])
    }

    // Bug: the app dies inside a write, and the half sample at the end makes the recording unreadable.
    @Test func halfASampleAtTheEndIsLeftOut() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = folder.writer(for: id)
        writer.append(tone(1_600))
        writer.close()
        let whole = try Data(contentsOf: file)
        try whole.dropLast(1).write(to: file)
        #expect(try folder.samples(of: id).samples.count == 1_599)
        try Data([7]).write(to: file)
        #expect(try folder.samples(of: id).samples.isEmpty)
        #expect(try found()?.duration == .zero)
    }

    /// `write(2)` on an iPhone with room for this many bytes.
    private func disk(withRoomFor bytes: Int) -> @Sendable (Int32, UnsafeRawBufferPointer) -> Int {
        let room = SharedRoom(bytes)
        return { descriptor, piece in
            let count = room.take(piece.count)
            guard count > 0 else {
                errno = ENOSPC
                return -1
            }
            return Darwin.write(descriptor, piece.baseAddress, count)
        }
    }

    private final class SharedRoom: Sendable {
        private let left: Mutex<Int>
        init(_ bytes: Int) { left = Mutex(bytes) }
        func take(_ count: Int) -> Int {
            left.withLock { left in
                let taken = min(left, count)
                left -= taken
                return taken
            }
        }
    }

    // Bug: "saved" without a file on a full iPhone, or a file that holds a tenth of a second and looks like a dictation.
    @Test(arguments: [0, 1_000]) func aFullDiskAtTheStartSavesNothing(room: Int) throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = SoundWriter(folder: folder, requestId: id, write: disk(withRoomFor: room))
        writer.append(tone(1_600))
        writer.append(tone(1_600))
        #expect(writer.extent == .nothing)
        #expect(try folder.sounds().isEmpty)
    }

    // Bug: a disk that is full in the middle takes the good beginning too, or leaves a hole when there is room again.
    @Test func aFullDiskLaterKeepsTheBeginning() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let isFull = Mutex(false)
        let writer = SoundWriter(folder: folder, requestId: id) { descriptor, piece in
            guard !isFull.withLock({ $0 }) else {
                errno = ENOSPC
                return -1
            }
            return Darwin.write(descriptor, piece.baseAddress, piece.count)
        }
        writer.append(tone(1_600))
        isFull.withLock { $0 = true }
        writer.append(tone(1_600))
        #expect(writer.extent == .beginning)
        isFull.withLock { $0 = false }
        writer.append(tone(1_600))
        #expect(writer.extent == .beginning)
        #expect(try found()?.duration == .milliseconds(100))
    }

    // Bug: what iOS writes only in part is taken as a failure, or as done.
    @Test func aPieceThatIsWrittenInPartsIsWhole() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = SoundWriter(folder: folder, requestId: id) { descriptor, piece in
            Darwin.write(descriptor, piece.baseAddress, min(piece.count, 700))
        }
        writer.append(tone(1_600))
        #expect(writer.extent == .everything)
        #expect(try size() == 3_200)
    }

    // Bug: X while the microphone still delivers brings back the file that was just deleted.
    @Test func aDeletedSoundStaysDeleted() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = folder.writer(for: id)
        writer.append(tone(1_600))
        try folder.delete(id)
        writer.append(tone(1_600))
        #expect(try folder.sounds().isEmpty)

        // The same before the first sound: a piece that is on its way finds the dictation over.
        let other = folder.writer(for: UUID())
        other.close()
        other.append(tone(1_600))
        #expect(try folder.sounds().isEmpty)
        #expect(other.extent == .nothing)
    }

    // Bug: a second dictation with the same request writes over what was said first.
    @Test func nothingWritesOverASound() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        folder.writer(for: id).append(tone(3_200))
        let second = folder.writer(for: id)
        second.append(tone(1_600))
        #expect(second.extent == .nothing)
        #expect(try found()?.duration == .milliseconds(200))
    }

    /// A keyboard that iOS had paused may come too late. Catches a mark that nobody would ever delete.
    @Test func aRecordingThatIsGoneGetsNoMark() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        let folder = SoundFolder(place)
        let id = UUID()
        folder.writer(for: id).append([0.5])
        try folder.delete(id)
        #expect(throws: (any Error).self) { try folder.markAsTried(id) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).isEmpty)
    }

    // Bug: a mark that stays after its recording, or a deletion that fails because there never was a mark.
    @Test func theMarkOfAnAttemptComesAndGoes() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(try folder.sounds().isEmpty, "no folder is no recording, and no error")
        try folder.delete(id)
        folder.writer(for: id).append(tone(1_600))
        #expect(try found()?.wasTried == false)
        try folder.markAsTried(id)
        #expect(try found()?.wasTried == true)
        try folder.removeMark(of: id)
        #expect(try found()?.wasTried == false)
        try folder.markAsTried(id)
        try folder.delete(id)
        let left = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        #expect(left.isEmpty)
    }

    // Bug: a recording from the future is never a day old, and stays for ever.
    @Test func theDateCanBeSetRight() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        folder.writer(for: id).append(tone(1_600))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try folder.setDate(date, of: id)
        #expect(try folder.sounds().map(\.changedAt) == [date])
    }

    // Bug: after a clock was set back, a keyboard waits for an hour until the recording is complete.
    @Test func aRecordingGrowsOnlyForAMoment() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        folder.writer(for: id).append(tone(1_600))
        #expect(try folder.hasGrown(id, within: .seconds(60)))
        for hour in [-3_600.0, 3_600] {
            try folder.setDate(.now + hour, of: id)
            #expect(try !folder.hasGrown(id, within: .seconds(60)))
        }
    }

    // Bug: a private recording ends up in a backup of the iPhone.
    @Test func theSoundIsInNoBackup() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        folder.writer(for: id).append(tone(1_600))
        let values = try file.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    /// Whether this Mac keeps the class that iOS uses for protection. Not every one does.
    private static let macKeepsProtection: Bool = {
        let probe = FileManager.default.temporaryDirectory.appending(path: "probe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: probe) }
        try? Data().write(to: probe, options: .completeFileProtection)
        return protection(of: probe) == .complete
    }()

    private static func protection(of url: URL) -> FileProtectionType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.protectionKey] as? FileProtectionType
    }

    // Bug: anybody with the locked iPhone in hand can read what was said, or the recording ends when the screen locks,
    // because the stronger class closes an open file too.
    @Test(.enabled(if: macKeepsProtection, "this Mac has no protection classes"))
    func theSoundIsProtected() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        folder.writer(for: id).append(tone(1_600))
        #expect(Self.protection(of: file) == .completeUnlessOpen)
        #expect(Self.protection(of: file.deletingLastPathComponent()) == .completeUnlessOpen)
    }
}
