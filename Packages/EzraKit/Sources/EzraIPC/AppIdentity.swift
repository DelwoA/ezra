import Foundation

/// The app's names and identifiers, read from Info.plist.
///
/// The values come from `Config/AppIdentity.xcconfig`. No source file may repeat them.
public struct AppIdentity: Equatable, Sendable {
    public enum InfoKey {
        public static let displayName = "CFBundleDisplayName"
        public static let bundleIDBase = "AppBundleIDBase"
        public static let appGroupID = "AppGroupID"
        public static let urlScheme = "AppURLScheme"
    }

    public enum ReadError: Error, Equatable {
        case missing(key: String)
        /// The build did not replace a `$(SETTING)` placeholder.
        case unresolved(key: String, value: String)
    }

    public let displayName: String
    public let bundleIDBase: String
    public let appGroupID: String
    public let urlScheme: String

    public init(infoDictionary: [String: Any]) throws(ReadError) {
        displayName = try Self.value(InfoKey.displayName, in: infoDictionary)
        bundleIDBase = try Self.value(InfoKey.bundleIDBase, in: infoDictionary)
        appGroupID = try Self.value(InfoKey.appGroupID, in: infoDictionary)
        urlScheme = try Self.value(InfoKey.urlScheme, in: infoDictionary)
    }

    public init(bundle: Bundle = .main) throws(ReadError) {
        try self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    private static func value(_ key: String, in info: [String: Any]) throws(ReadError) -> String {
        guard let value = info[key] as? String, !value.isEmpty else { throw .missing(key: key) }
        guard !value.contains("$(") else { throw .unresolved(key: key, value: value) }
        return value
    }
}
