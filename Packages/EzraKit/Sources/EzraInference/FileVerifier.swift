import CryptoKit
import Foundation

public enum ModelFileError: Error, Equatable {
    case missing(path: String)
    case wrongSize(path: String, expected: Int64, actual: Int64)
    case wrongHash(path: String)
}

enum FileVerifier {
    /// Checks that a file has the size and content the manifest promises.
    static func verify(_ url: URL, against file: ModelCatalog.File) throws {
        try verifySize(of: url, against: file)
        guard try sha256(of: url) == file.sha256 else { throw ModelFileError.wrongHash(path: file.path) }
    }

    static func verifySize(of url: URL, against file: ModelCatalog.File) throws {
        // Not `resourceValues`: a URL can answer from its cache after the file changed.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            attributes[.type] as? FileAttributeType == .typeRegular,
            let size = attributes[.size] as? Int64
        else { throw ModelFileError.missing(path: file.path) }
        guard size == file.size else {
            throw ModelFileError.wrongSize(path: file.path, expected: file.size, actual: size)
        }
    }

    /// Reads in pieces, because a model file can be larger than the memory iOS gives the app.
    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try handle.read(upToCount: 1 << 20), !data.isEmpty else { return false }
            hash.update(data: data)
            return true
        }) {
            try Task.checkCancellation()
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

extension InstalledModel {
    /// Must pass before every load. WhisperKit downloads the tokenizer when the local one is missing or
    /// cannot be read, so the tokenizer's content is checked each time. The weights are checked by size:
    /// their content was verified at installation, and hashing them would slow down every start.
    public func preflight() throws {
        for file in model.tokenizer.files {
            try FileVerifier.verify(tokenizerFolder.appending(path: file.path), against: file)
        }
        for file in model.weights.files {
            try FileVerifier.verifySize(of: modelFolder.appending(path: file.path), against: file)
        }
    }
}
