import EzraAudio
import EzraIPC
import Foundation

/// The recordings, as the package for the keyboard's files knows them. It knows nothing about sound.
public struct SavedSoundFiles: SavedSounds {
    private let folder: SoundFolder

    public init(_ folder: SoundFolder) { self.folder = folder }

    public func all() throws -> [SavedSound] {
        try folder.sounds().map {
            SavedSound(
                requestId: $0.requestId, changedAt: $0.changedAt, duration: $0.duration / .seconds(1),
                wasTried: $0.wasTried)
        }
    }

    public func delete(_ requestId: UUID) throws { try folder.delete(requestId) }
    public func setDate(_ date: Date, of requestId: UUID) throws {
        try folder.setDate(date, of: requestId)
    }
}

extension SoundWriter.Extent {
    /// As the keyboard hears of it.
    public var savesSound: Bool? {
        switch self {
        case .everything: true
        case .beginning: false
        case .nothing: nil
        }
    }
}
