import Foundation

/// A web-console session captured from the user's browser, used when a provider exposes account
/// balance or credits only through its console's session-authenticated API rather than a public
/// API-key endpoint. Carries the pieces a console gateway needs: the cookie header, plus the
/// CSRF token and tenant id some gateways require on top.
struct ConsoleSession: Hashable, Sendable {
    var cookieHeader: String
    var csrfToken: String?
    var tenantId: String?

    /// True when the capture has cookies and every field `requires` names is present and non-empty.
    func complete(requiringTenant: Bool, requiringCSRF: Bool) -> Bool {
        guard !cookieHeader.isEmpty else { return false }
        if requiringCSRF, csrfToken?.isEmpty != false { return false }
        if requiringTenant, tenantId?.isEmpty != false { return false }
        return true
    }
}

/// Parses the credential blob a user pastes into the API-key field or a config file. Two accepted
/// shapes:
///
/// 1. **A `curl` command copied from browser devtools** ("Copy as cURL"). Line continuations,
///    extra flags, and quoting styles are normalized away; the `cookie` / `x-csrf-token` /
///    `x-tenant-id` headers and any `-b`/`--cookie` value are extracted.
/// 2. **A bare cookie header** (`name=value; name2=value2`) for consoles whose session needs nothing
///    else. Detected by shape: every `;`-separated segment carries an `=`.
///
/// Anything else returns `nil` so the caller can fail loudly with recapture guidance instead of
/// sending a garbage credential to the provider.
enum ConsoleSessionCapture {
    static func parse(_ blob: String) -> ConsoleSession? {
        let trimmed = blob.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.lowercased().hasPrefix("curl") {
            return parseCurl(trimmed)
        }
        return parseBareCookies(trimmed)
    }

    // MARK: - curl command

    private static func parseCurl(_ command: String) -> ConsoleSession? {
        // Join `\`-continued lines, then scan flag/value pairs. Shell quoting is honored only at the
        // level devtools emits it: single- or double-quoted values, or a bare non-space token.
        let joined = command.replacingOccurrences(of: "\\\r\n", with: " ")
            .replacingOccurrences(of: "\\\n", with: " ")

        var headers: [String: String] = [:]
        var cookieFlagValues: [String] = []

        for (flag, value) in scanFlags(joined) {
            switch flag {
            case "-H", "--header":
                guard let colon = value.firstIndex(of: ":") else { continue }
                let name = value[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let headerValue = value[value.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, !headerValue.isEmpty else { continue }
                headers[name] = headerValue
            case "-b", "--cookie":
                cookieFlagValues.append(value)
            default:
                continue
            }
        }

        let cookieHeader = [headers["cookie"], cookieFlagValues.nonEmpty]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")

        guard !cookieHeader.isEmpty else { return nil }
        return ConsoleSession(
            cookieHeader: cookieHeader,
            csrfToken: headers["x-csrf-token"],
            tenantId: headers["x-tenant-id"]
        )
    }

    /// Extract `(flag, value)` pairs for the flags we care about. Values may be single-quoted,
    /// double-quoted, or bare tokens; quotes may be absent when the value has no spaces.
    private static func scanFlags(_ command: String) -> [(String, String)] {
        let pattern = #"(--header|-H|--cookie|-b)[=\s]+("([^"]*)"|'([^']*)'|[^\s]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(command.startIndex..., in: command)
        return regex.matches(in: command, range: range).compactMap { match in
            guard let flagRange = Range(match.range(at: 1), in: command),
                  let valueRange = Range(match.range(at: 2), in: command)
            else {
                return nil
            }
            var value = String(command[valueRange])
            if value.count >= 2, value.hasPrefix("\"") || value.hasPrefix("'") {
                value = String(value.dropFirst().dropLast())
            }
            return (String(command[flagRange]), value)
        }
    }

    // MARK: - bare cookie header

    private static func parseBareCookies(_ blob: String) -> ConsoleSession? {
        // One line, every `;`-separated segment a `name=value` pair — otherwise this isn't a cookie
        // header and the capture is rejected.
        guard !blob.contains("\n") else { return nil }
        let segments = blob.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        guard segments.allSatisfy({ segment in
            guard let eq = segment.firstIndex(of: "=") else { return false }
            return !segment[..<eq].trimmingCharacters(in: .whitespaces).isEmpty
        }) else {
            return nil
        }
        return ConsoleSession(cookieHeader: blob, csrfToken: nil, tenantId: nil)
    }
}

private extension Array where Element == String {
    /// First element when non-empty — used to fold optional `-b` captures into the cookie header.
    var nonEmpty: String? {
        isEmpty ? nil : joined(separator: "; ")
    }
}
