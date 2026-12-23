/// A model as the downloader and the storage see it: files from one or more sources, each in a folder of its own.
public protocol DownloadableModel: Equatable, Sendable {
    /// Also the name of its folder, so no two models of any kind may share one.
    var id: String { get }
    var parts: [ModelPart] { get }
}

public struct ModelPart: Equatable, Sendable {
    public let folder: String
    public let source: ModelCatalog.Source

    public init(folder: String, source: ModelCatalog.Source) {
        self.folder = folder
        self.source = source
    }
}

extension DownloadableModel {
    public var downloadSize: Int64 {
        parts.reduce(0) { $0 + $1.source.files.reduce(0) { $0 + $1.size } }
    }
}

extension ModelCatalog.Model: DownloadableModel {
    public var parts: [ModelPart] {
        ModelCatalog.Part.allCases.map { ModelPart(folder: $0.rawValue, source: self[$0]) }
    }
}
