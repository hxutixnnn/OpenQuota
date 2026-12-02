import Foundation

/// A stable, machine-readable bucket for a refresh failure, so telemetry can group "what kind of
/// errors happen" without sending the free-form (localized, user-facing) error message — which is not
/// groupable and risks leaking detail. Every provider error enum maps its cases to one of these via
/// `CategorizedError`; the raw values are the strings reported to telemetry, so keep them stable.
///
/// `notLoggedIn` is split out deliberately: a large share of refresh "failures" are simply providers
/// the user has not authenticated, which is expected noise rather than a bug — keeping it as its own
/// category lets analysis filter it out.
package enum ErrorCategory: String, Sendable, CaseIterable, Codable {
    case notLoggedIn = "not_logged_in"
    /// A previously-valid credential went bad (expired / revoked / conflicting session).
    case authExpired = "auth_expired"
    /// Auth is structurally wrong rather than stale (bad payload, misconfigured OAuth URL, unsupported key).
    case authInvalid = "auth_invalid"
    /// Local credential material exists, but its file, database, or Keychain entry could not be read.
    case credentialAccess = "credential_access"
    /// The request never completed (transport / connection failure).
    case network = "network"
    /// A response came back but could not be parsed / a required field was missing.
    case decoding = "decoding"
    case http4xx = "http_4xx"
    case http5xx = "http_5xx"
    case rateLimited = "rate_limited"
    /// Usage data is legitimately unavailable for this account/plan (no subscription, API-key-only, quota
    /// endpoint absent) — not a malfunction.
    case notAvailable = "not_available"
    case other = "other"

    /// Classify a non-2xx HTTP status. 429 is called out as rate limiting; everything else splits on the
    /// 4xx/5xx boundary.
    package static func http(_ statusCode: Int) -> ErrorCategory {
        switch statusCode {
        case 429: return .rateLimited
        case 400..<500: return .http4xx
        case 500..<600: return .http5xx
        default: return .other
        }
    }
}
