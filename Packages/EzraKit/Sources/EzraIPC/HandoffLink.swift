import Foundation

/// The link that opens the app for one request: `<scheme>://dictate?id=<requestId>`.
///
/// Only `DictationClient` can make one, and only while `EzraFeatureFlags.coldHandoffEnabled` is true. The
/// keyboard's launcher accepts nothing else, so with the flag off there is no way to open the app.
public struct HandoffLink: Equatable, Sendable {
    private static let host = "dictate"

    public let url: URL

    init?(requestId: UUID, scheme: String, isEnabled: Bool) {
        guard isEnabled else { return nil }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = Self.host
        parts.queryItems = [URLQueryItem(name: "id", value: requestId.uuidString)]
        guard let url = parts.url else { return nil }
        self.url = url
    }

    /// The request a link asks for. Any app can open such a link, so the host must also find a matching
    /// intent before it starts.
    public static func requestId(in url: URL, scheme: String) -> UUID? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme?.lowercased() == scheme.lowercased(), parts.host == host
        else { return nil }
        return parts.queryItems?.first { $0.name == "id" }?.value.flatMap(UUID.init)
    }
}
