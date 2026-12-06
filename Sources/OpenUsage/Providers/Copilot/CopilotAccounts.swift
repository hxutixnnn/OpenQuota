import Foundation

enum CopilotHost {
    static let dotCom = "github.com"

    /// github.com and the data-resident `*.ghe.com` hosts expose the Copilot usage endpoint; other
    /// hosts (self-hosted GitHub Enterprise Server) don't, so their tokens are never used.
    static func isSupported(_ host: String) -> Bool {
        host == dotCom || (host.hasSuffix(".ghe.com") && host.count > ".ghe.com".count)
    }

    static func apiBase(for host: String) -> String {
        host == dotCom ? "https://api.github.com" : "https://api.\(host)"
    }
}

/// Which GitHub account a Copilot card belongs to — never its token.
struct CopilotAccountIdentity: Hashable, Sendable {
    let host: String
    let login: String

    /// Stable registry identity: `github.com/octocat`.
    var key: String { "\(host)/\(login)".lowercased() }
    var label: String { host == CopilotHost.dotCom ? login : "\(login) (\(host))" }
}

struct CopilotAccountCard: Equatable, Sendable {
    let id: String
    let identity: CopilotAccountIdentity
    let displayName: String
}

/// The accounts in `~/.config/gh/hosts.yml`. `gh` writes one block per host: an optional `user:` (the
/// active login), an `oauth_token:` that belongs to that active login only, and a `users:` map whose
/// entries carry their own `oauth_token` or are empty when the token lives in the system keyring.
struct GhHostsFile {
    struct Host {
        var name: String
        var activeUser: String?
        var activeToken: String?
        var users: [(login: String, token: String?)]
    }

    final class Node {
        let key: String
        let value: String
        let indent: Int
        var children: [Node] = []

        init(key: String, value: String, indent: Int) {
            self.key = key
            self.value = value
            self.indent = indent
        }
    }

    static func parse(_ text: String) -> [Host] {
        var roots: [Node] = []
        var stack: [Node] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let colon = trimmed.firstIndex(of: ":") else { continue }
            let indent = line.prefix { $0 == " " }.count
            let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: colon)...]
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            let node = Node(key: key, value: value, indent: indent)
            while let top = stack.last, top.indent >= indent { stack.removeLast() }
            if let parent = stack.last { parent.children.append(node) } else { roots.append(node) }
            stack.append(node)
        }
        return roots.filter { $0.value.isEmpty }.map { root in
            let users = root.children.first { $0.key == "users" }?.children.map { user in
                (login: user.key, token: user.children.first { $0.key == "oauth_token" }?.value.nilIfEmpty)
            } ?? []
            return Host(
                name: root.key,
                activeUser: root.children.first { $0.key == "user" }?.value.nilIfEmpty,
                activeToken: root.children.first { $0.key == "oauth_token" }?.value.nilIfEmpty,
                users: users
            )
        }
    }
}

extension CopilotAuthStore {
    /// A token source before any Keychain read: the inline token when the file carries one.
    private struct Candidate {
        var host: String
        var login: String?
        var token: String?
        /// `gh` keeps this account's token in the system keyring (service `gh:<host>`).
        var keyringBacked: Bool
    }

    /// Every GitHub account with a Copilot-capable token on this machine: editor config entries first
    /// (the established single-account source, so its account keeps the primary card), then `gh`
    /// accounts with the active user first. One entry per `(host, login)`; a nameless token already
    /// seen under a name is merged into that name. Blocking (Keychain) — call off the main actor.
    func discoverAccounts() -> [CopilotToken] {
        var accounts: [CopilotToken] = []
        for candidate in candidates() {
            guard let token = resolve(candidate) else { continue }
            let entry = CopilotToken(value: token, host: candidate.host, login: candidate.login)
            if let index = accounts.firstIndex(where: { Self.sameAccount($0, entry) }) {
                if accounts[index].login == nil { accounts[index].login = entry.login }
            } else {
                accounts.append(entry)
            }
        }
        return accounts
    }

    /// The token for one account, reading only that account's sources.
    func loadToken(for identity: CopilotAccountIdentity) -> CopilotToken? {
        for candidate in candidates() where candidate.host == identity.host
            && candidate.login?.lowercased() == identity.login.lowercased() {
            if let token = resolve(candidate) {
                return CopilotToken(value: token, host: candidate.host, login: candidate.login)
            }
        }
        return nil
    }

    private static func sameAccount(_ lhs: CopilotToken, _ rhs: CopilotToken) -> Bool {
        if lhs.value == rhs.value { return true }
        guard let l = lhs.login, let r = rhs.login else { return false }
        return lhs.host == rhs.host && l.lowercased() == r.lowercased()
    }

    private func candidates() -> [Candidate] {
        editorCandidates() + ghCandidates()
    }

    private func editorCandidates() -> [Candidate] {
        var result: [Candidate] = []
        for path in [Self.editorAppsPath, Self.editorHostsPath] {
            guard files.exists(path), let text = try? files.readText(path),
                  let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            for (key, value) in object.sorted(by: { $0.key < $1.key }) {
                let host = key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? key
                guard CopilotHost.isSupported(host), let entry = value as? [String: Any],
                      let token = (entry["oauth_token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !token.isEmpty
                else { continue }
                let login = (entry["user"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                result.append(Candidate(host: host, login: login, token: token, keyringBacked: false))
            }
        }
        // github.com first so the established account keeps the primary card.
        return result.sorted { ($0.host == CopilotHost.dotCom ? 0 : 1) < ($1.host == CopilotHost.dotCom ? 0 : 1) }
    }

    private func ghCandidates() -> [Candidate] {
        guard files.exists(Self.ghHostsPath), let text = try? files.readText(Self.ghHostsPath) else { return [] }
        var result: [Candidate] = []
        let hosts = GhHostsFile.parse(text).filter { CopilotHost.isSupported($0.name) }
        for host in hosts.sorted(by: { ($0.name == CopilotHost.dotCom ? 0 : 1) < ($1.name == CopilotHost.dotCom ? 0 : 1) }) {
            var users = host.users
            if let active = host.activeUser, !users.contains(where: { $0.login == active }) {
                users.append((login: active, token: nil))
            }
            if let active = host.activeUser, let index = users.firstIndex(where: { $0.login == active }), index != 0 {
                users.insert(users.remove(at: index), at: 0)
            }
            if users.isEmpty {
                // No login recorded: the host-level token (or the service-only keyring item) is all there is.
                result.append(Candidate(host: host.name, login: nil, token: host.activeToken, keyringBacked: host.activeToken == nil))
                continue
            }
            for user in users {
                // The host-level `oauth_token` belongs to the active user only, never to another login.
                let inline = user.token ?? (user.login == host.activeUser ? host.activeToken : nil)
                result.append(Candidate(host: host.name, login: user.login, token: inline, keyringBacked: inline == nil))
            }
        }
        return result
    }

    private func resolve(_ candidate: Candidate) -> String? {
        if let token = candidate.token { return token }
        guard candidate.keyringBacked else { return nil }
        let service = "gh:\(candidate.host)"
        let raw: String?
        if let login = candidate.login {
            raw = try? keychain.readGenericPassword(service: service, account: login)
        } else {
            raw = try? keychain.readGenericPassword(service: service)
        }
        return raw.flatMap(ProviderParse.unwrapGoKeyring)
    }
}
