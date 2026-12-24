import Foundation

/// A page of the app that the keyboard can open.
public enum AppPage: String, Sendable {
    case setup
    case models
    case customize
    case glossary
    case clipboard
}

/// A link that opens the app: `<scheme>://dictate?id=<requestId>` for one request, or `<scheme>://open?page=<page>`.
///
/// Only `DictationClient` can make one, and only while `EzraFeatureFlags.coldHandoffEnabled` is true. The
/// keyboard's launcher accepts nothing else, so with the flag off there is no way to open the app.
public struct HandoffLink: Equatable, Sendable {
    private static let requestHost = "dictate"
    private static let pageHost = "open"

    public let url: URL

    init?(requestId: UUID, scheme: String, isEnabled: Bool) {
        self.init(
            Self.requestHost, URLQueryItem(name: "id", value: requestId.uuidString), scheme: scheme,
            isEnabled: isEnabled)
    }

    init?(page: AppPage, scheme: String, isEnabled: Bool) {
        self.init(
            Self.pageHost, URLQueryItem(name: "page", value: page.rawValue), scheme: scheme,
            isEnabled: isEnabled)
    }

    private init?(_ host: String, _ item: URLQueryItem, scheme: String, isEnabled: Bool) {
        guard isEnabled else { return nil }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.queryItems = [item]
        guard let url = parts.url else { return nil }
        self.url = url
    }

    /// The request a link asks for. Any app can open such a link, so the host must also find a matching
    /// intent before it starts.
    public static func requestId(in url: URL, scheme: String) -> UUID? {
        value(of: "id", in: url, scheme: scheme, host: requestHost).flatMap(UUID.init)
    }

    /// The page a link asks for. It only changes what the app shows, so it does no harm from another app.
    public static func page(in url: URL, scheme: String) -> AppPage? {
        value(of: "page", in: url, scheme: scheme, host: pageHost).flatMap(AppPage.init)
    }

    private static func value(of name: String, in url: URL, scheme: String, host: String) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme?.lowercased() == scheme.lowercased(), parts.host == host
        else { return nil }
        return parts.queryItems?.first { $0.name == name }?.value
    }
}
