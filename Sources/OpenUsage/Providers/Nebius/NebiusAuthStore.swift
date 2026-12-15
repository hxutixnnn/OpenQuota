import Foundation

/// A Nebius Token Factory console session: cookies plus the CSRF token and tenant id the billing
/// gateway demands on every POST. Nebius exposes account balance only through the console's
/// session-authenticated billing gateway — the public inference API has no billing endpoint — so
/// the credential is a captured browser session, not an API key.
struct NebiusSession: Hashable, Sendable {
    var cookieHeader: String
    var csrfToken: String
    var tenantId: String
}

/// What the browser cookie jar can and cannot answer: the cookie header always, the CSRF token
/// when the double-submit cookie is present, and the tenant id when it is embedded in the signed
/// session payload.
struct NebiusBrowserCookies: Equatable {
    var cookieHeader: String
    var csrfToken: String?
    var tenantId: String?
}

enum NebiusSessionLoad: Equatable {
    /// No credential anywhere — the card shows the missing-capture guidance.
    case none
    /// A blob is present but is not a usable capture (no cookies, or missing CSRF/tenant).
    case invalid
    /// A browser has the session cookies but the user denied or hasn't yet allowed the Keychain
    /// read that decrypts them.
    case browserPermissionRequired
    /// Session cookies decrypted from a browser cookie store. The tenant id rides inside the
    /// signed session payload; the CSRF token comes from the double-submit cookie or, failing
    /// that, the console bootstrap page the client fetches with the same cookies.
    case browserCookies(NebiusBrowserCookies)
    case session(NebiusSession)
}

enum NebiusAuthError: Error, LocalizedError, Equatable {
    case missingCapture
    case invalidCapture
    case sessionExpired
    case browserPermissionRequired
    case saveFailed
    case deleteFailed

    init(_ failure: UserAPIKeyStore.Failure) {
        switch failure {
        case .missingKey: self = .missingCapture
        case .saveFailed: self = .saveFailed
        case .deleteFailed: self = .deleteFailed
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingCapture:
            return "No Nebius Token Factory console session. Sign in to tokenfactory.nebius.com in a Chromium browser, or copy a billing request as cURL and paste it under Customize ▸ Console Session."
        case .invalidCapture:
            return "Nebius Token Factory capture incomplete. Copy a billing request as cURL — it must carry the cookie, x-csrf-token, and x-tenant-id headers."
        case .sessionExpired:
            return "Nebius Token Factory session expired. Sign back in in your browser, or copy a fresh billing request as cURL from the console."
        case .browserPermissionRequired:
            return "Nebius Token Factory needs access to your browser's Safe Storage key to read the signed-in session. Choose Always Allow at the Keychain prompt, or paste a console capture instead."
        case .saveFailed:
            return "Couldn't save the Nebius Token Factory console session."
        case .deleteFailed:
            return "Couldn't remove the saved Nebius Token Factory console session."
        }
    }
}

/// Reads the pasted Nebius console capture the user has already placed on the machine. Nebius has
/// no companion CLI or app that stashes a credential, so the capture comes from an environment
/// variable or a small config file, shared through `UserAPIKeyStore` with the other key-style
/// providers — the store treats it as an opaque secret and parsing happens here, at the boundary.
struct NebiusAuthStore: Sendable {
    /// Config files checked in order; first readable capture wins. JSON (`apiKey` / `api_key` /
    /// `key`) or a plain-text file containing only the capture.
    static let configPaths = [
        "~/.config/openquota/nebius.json",
        "~/.config/nebius/key.json"
    ]
    /// Environment variables checked in order.
    static let environmentNames = ["NEBIUS_CONSOLE_SESSION"]

    static let consoleHost = "tokenfactory.nebius.com"
    static let sessionCookieName = "__Host-app_session"

    private let store: UserAPIKeyStore
    private let cookieStore: ChromiumCookieStore

    init(
        cookieStore: ChromiumCookieStore = ChromiumCookieStore(),
        files: TextFileAccessing = LocalTextFileAccessor(),
        environment: EnvironmentReading = ProcessEnvironmentReader()
    ) {
        store = UserAPIKeyStore(
            configPaths: Self.configPaths,
            environmentNames: Self.environmentNames,
            files: files,
            environment: environment,
            makeError: { NebiusAuthError($0) }
        )
        self.cookieStore = cookieStore
    }

    /// The session resolved at the boundary. Browser cookie stores win — they refresh themselves
    /// every time the user signs in again, while a pasted capture only goes stale. The paste stays
    /// as the fallback for browsers we can't read (Safari, Firefox) and headless setups.
    func loadSession(allowInteraction: Bool = true) -> NebiusSessionLoad {
        let profiles = cookieStore.profiles(host: Self.consoleHost, cookieName: Self.sessionCookieName)
        if let profile = profiles.first {
            do {
                let rows = try cookieStore.cookies(
                    profile: profile,
                    requestHost: Self.consoleHost,
                    domainSuffix: "nebius.com",
                    allowInteraction: allowInteraction
                )
                let header = ChromiumCookieStore.cookieHeader(rows: rows)
                if !header.isEmpty {
                    let csrfRow = rows.first(where: { $0.name == "__Host-psifi.x-csrf-token" })?.value
                    var csrf = csrfRow.flatMap { $0.removingPercentEncoding } ?? csrfRow
                    var tenant = NebiusUsageMapper.embeddedTenantId(inCookieValues: rows.map(\.value))
                    // The tenant is in no cookie, page, or tenantless API response — a pasted
                    // capture is the only source when the scan misses. The paste still pays off
                    // here: the tenant is stable across sessions, so one paste plus self-refreshing
                    // browser cookies means never pasting again.
                    if tenant == nil || csrf == nil,
                       let blob = store.loadKey(),
                       let capture = ConsoleSessionCapture.parse(blob) {
                        if tenant == nil { tenant = capture.tenantId }
                        if csrf == nil { csrf = capture.csrfToken }
                    }
                    return .browserCookies(NebiusBrowserCookies(cookieHeader: header, csrfToken: csrf, tenantId: tenant))
                }
            } catch ChromiumCookiesError.permissionRequired {
                // A paste the user left as a fallback still wins over a browser they won't unlock.
                if store.loadKey() == nil { return .browserPermissionRequired }
            } catch {
                // Decryption or database trouble: fall through to the paste path, which reports
                // precisely when nothing is there either.
            }
        }

        guard store.loadKey() != nil else { return .none }
        guard let session = loadPastedSession() else { return .invalid }
        return .session(session)
    }

    /// The complete pasted capture, ignoring the browser. The provider retries with this when the
    /// browser session is rejected, because a browser's stored cookies can outlive the server-side
    /// session while a fresh paste still works.
    func loadPastedSession() -> NebiusSession? {
        guard let blob = store.loadKey(),
              let capture = ConsoleSessionCapture.parse(blob),
              capture.complete(requiringTenant: true, requiringCSRF: true),
              let csrf = capture.csrfToken,
              let tenant = capture.tenantId
        else {
            return nil
        }
        return NebiusSession(cookieHeader: capture.cookieHeader, csrfToken: csrf, tenantId: tenant)
    }

    /// Prompt-free presence probe for first-run detection: browser rows or any non-empty blob count,
    /// exactly like the key it replaced — the refresh path reports precisely when it's unusable.
    func hasCaptureMaterial() -> Bool {
        if store.loadKey() != nil { return true }
        return !cookieStore.profiles(host: Self.consoleHost, cookieName: Self.sessionCookieName).isEmpty
    }

    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
