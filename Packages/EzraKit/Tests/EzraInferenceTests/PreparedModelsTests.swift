import Foundation
import Testing

@testable import EzraInference

@Suite struct PreparedModelsTests {
    private let folder: TemporaryFolder
    private let caches: URL
    private let record: URL
    private let copy: URL

    init() throws {
        folder = try TemporaryFolder()
        caches = folder.url.appending(path: "Caches")
        record = folder.url.appending(path: "Support/installation.txt")
        copy = caches.appending(path: "some.app/com.apple.e5rt.e5bundlecache/24A1/ABC/weights")
        try prepare(copy)
    }

    private func prepare(_ file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("weights".utf8).write(to: file)
    }

    private func launch(installation: String) {
        PreparedModels(caches: caches, bundleID: "some.app", record: record, installation: installation)
            .removeThoseOfOldInstallations()
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Catches copies that pile up with every update, also with the first one that brings this code.
    @Test func anUpdateRemovesTheOldCopies() throws {
        launch(installation: "/first/Some.app")
        #expect(!exists(copy))

        try prepare(copy)
        launch(installation: "/second/Some.app")
        #expect(!exists(copy))
    }

    /// Catches a model that is prepared again at each launch, which takes a minute or more.
    @Test func theNextLaunchKeepsWhatWasPrepared() throws {
        launch(installation: "/first/Some.app")
        try prepare(copy)
        launch(installation: "/first/Some.app")
        #expect(exists(copy))
    }

    /// Catches a record that cannot be read and is taken for an update.
    @Test func aRecordThatIsClosedChangesNothing() throws {
        // A folder in its place cannot be read as a file, like a file before the first unlock.
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: true)
        launch(installation: "/first/Some.app")
        #expect(exists(copy))
    }

    /// Catches a deletion that reaches further than Core ML's folder.
    @Test func everythingElseStays() throws {
        let others = [
            caches.appending(path: "some.app/other"), caches.appending(path: "download"),
            record.deletingLastPathComponent().appending(path: "Models/installed/model"),
        ]
        for other in others { try prepare(other) }
        launch(installation: "/first/Some.app")
        #expect(others.allSatisfy(exists))
    }
}
