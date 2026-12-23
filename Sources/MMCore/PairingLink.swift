import Foundation

/// The content of a pairing QR code: `mm://pair?server=https://mac.tailnet.ts.net&code=...`
public struct PairingLink: Sendable, Equatable {
    public let server: URL
    public let code: String

    /// Returns nil unless the server is an HTTPS address inside a tailnet.
    public init?(server: URL, code: String) {
        guard server.scheme == "https", let host = server.host(), host.hasSuffix(".ts.net"),
            server.user() == nil, server.password() == nil,
            server.query() == nil, server.fragment() == nil,
            ["", "/"].contains(server.path()), !code.isEmpty
        else { return nil }
        self.server = server
        self.code = code
    }

    public init?(url: URL) {
        guard url.scheme == "mm", url.host() == "pair",
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            let server = items.first(where: { $0.name == "server" })?.value.flatMap(URL.init(string:)),
            let code = items.first(where: { $0.name == "code" })?.value
        else { return nil }
        self.init(server: server, code: code)
    }

    public var url: URL? {
        var components = URLComponents()
        components.scheme = "mm"
        components.host = "pair"
        components.queryItems = [
            URLQueryItem(name: "server", value: server.absoluteString),
            URLQueryItem(name: "code", value: code),
        ]
        return components.url
    }
}
