import Foundation

/// Keeps the glossary in one JSON file. The app is the only process that reads or writes it: replacement
/// runs in the app, so the keyboard never loads it.
///
/// The file has its own version and not the IPC version, because these are words the user typed in. An update
/// of the IPC files must not lose them.
public struct GlossaryStore: Sendable {
    public enum ReadError: Error, Equatable {
        /// Written by a newer version of the app. Saving would destroy it.
        case unknownVersion(Int)
    }

    private struct Header: Decodable {
        let v: Int
    }
    private struct File: Codable {
        var v = GlossaryStore.version
        let entries: [Glossary.Entry]
    }
    private static let version = 1

    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Returns no entries when nothing was saved yet.
    public func load() throws -> [Glossary.Entry] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        let version = try JSONDecoder().decode(Header.self, from: data).v
        guard version == Self.version else { throw ReadError.unknownVersion(version) }
        return try JSONDecoder().decode(File.self, from: data).entries
    }

    /// Saves only a list that works, and returns the glossary made from it.
    @discardableResult
    public func save(_ entries: [Glossary.Entry]) throws -> Glossary {
        let glossary = try Glossary(entries: entries)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(File(entries: entries)).write(to: url, options: .atomic)
        return glossary
    }
}
