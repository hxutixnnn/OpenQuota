import Foundation

/// Where the Mac's LAN listener lives and the token that unlocks it.
struct Pairing: Codable, Equatable, Sendable {
    static let defaultPort = 6737

    var host: String
    var port: Int
    var token: String

    var limitsURL: URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        components.path = "/v1/limits"
        return components.url
    }

    init(host: String, port: Int = Pairing.defaultPort, token: String) {
        self.host = host
        self.port = port
        self.token = token
    }

    /// Parses `openquota://pair?host=&port=&token=`.
    init?(link: String) {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "openquota", url.host == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let host = items.first(where: { $0.name == "host" })?.value, !host.isEmpty,
              let token = items.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { return nil }
        let port = items.first(where: { $0.name == "port" })?.value.flatMap(Int.init) ?? Self.defaultPort
        self.init(host: host, port: port, token: token)
    }
}
