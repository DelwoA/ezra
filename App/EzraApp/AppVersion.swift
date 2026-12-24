import Foundation

enum AppVersion {
    static let short = value("CFBundleShortVersionString")
    static let build = value("CFBundleVersion")
    /// Such as "0.1.0 (5)".
    static let full = "\(short) (\(build))"

    private static func value(_ key: String) -> String {
        Bundle.main.infoDictionary?[key] as? String ?? ""
    }
}
