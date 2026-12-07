import Foundation

/// Where the Mac's LAN listener lives and the token that unlocks it.
struct Pairing: Codable, Equatable, Sendable {
    static let defaultPort = 6737

    var host: String
    var port: Int
    var token: String
    var remoteHost: String?

    var limitsURL: URL? { url(path: "/v1/limits") }

    /// The one write route: the phone sends the whole `LimitsLayout` back with its edits applied.
    var layoutURL: URL? { url(path: "/v1/layout") }

    /// The Tailscale fallback URLs: `host`, `host:port` or a full `http(s)://` address.
    var remoteLimitsURL: URL? { remoteURL(path: "/v1/limits") }
    var remoteLayoutURL: URL? { remoteURL(path: "/v1/layout") }

    init(host: String, port: Int = Pairing.defaultPort, token: String, remoteHost: String? = nil) {
        self.host = host
        self.port = port
        self.token = token
        let remote = remoteHost?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.remoteHost = remote?.isEmpty == false ? remote : nil
    }

    /// Parses `openquota://pair?host=&port=&token=[&remote=]`.
    init?(link: String) {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "openquota", url.host == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let host = items.first(where: { $0.name == "host" })?.value, !host.isEmpty,
              let token = items.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { return nil }
        let port = items.first(where: { $0.name == "port" })?.value.flatMap(Int.init) ?? Self.defaultPort
        let remote = items.first(where: { $0.name == "remote" })?.value
        self.init(host: host, port: port, token: token, remoteHost: remote)
    }

    private func url(path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        components.path = path
        return components.url
    }

    private func remoteURL(path: String) -> URL? {
        guard let remote = remoteHost?.trimmingCharacters(in: .whitespacesAndNewlines), !remote.isEmpty else { return nil }
        let hasScheme = remote.lowercased().hasPrefix("http://") || remote.lowercased().hasPrefix("https://")
        guard var components = URLComponents(string: hasScheme ? remote : "http://\(remote)"),
              components.host?.isEmpty == false else { return nil }
        if !hasScheme && components.port == nil { components.port = port }
        components.path = path
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
