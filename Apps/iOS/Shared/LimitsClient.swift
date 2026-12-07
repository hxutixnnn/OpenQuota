import Foundation
import OpenQuotaCore

enum LimitsError: Error, Equatable {
    case notPaired
    case unauthorized
    case unreachable
    case invalidResponse

    var symbol: String {
        switch self {
        case .unauthorized: "key.slash"
        case .notPaired: "qrcode.viewfinder"
        case .unreachable: "wifi.exclamationmark"
        case .invalidResponse: "exclamationmark.triangle"
        }
    }

    var title: String {
        switch self {
        case .unauthorized: "Pairing Rejected"
        case .notPaired: "Not Paired"
        case .unreachable: "Can't Reach Your Mac"
        case .invalidResponse: "Unexpected Response"
        }
    }

    var message: String {
        switch self {
        case .notPaired: "Not paired with a Mac"
        case .unauthorized: "The token was rejected. Pair again."
        case .unreachable: "Can't reach your Mac over Wi-Fi or Tailscale. Is it awake with OpenQuota running?"
        case .invalidResponse: "Your Mac sent something unexpected."
        }
    }
}

/// How a snapshot reached the phone.
enum FetchRoute: String, Sendable {
    case wifi, tailscale, cached

    var label: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .tailscale: "Tailscale"
        case .cached: "Offline"
        }
    }

    var symbol: String {
        switch self {
        case .wifi: "wifi"
        case .tailscale: "network"
        case .cached: "wifi.slash"
        }
    }
}

/// Why a `PUT /v1/layout` did not stick. `staleRevision` is the Mac's 409: the phone's snapshot is
/// older than the Mac's layout, so the phone must refetch instead of retrying the same body.
enum LayoutWriteError: Error, Equatable {
    case unauthorized
    case unreachable
    case staleRevision
    case rejected(String)
    case invalidResponse

    var message: String {
        switch self {
        case .unauthorized: "The token was rejected. Pair again."
        case .unreachable: "Can't reach your Mac, so that change wasn't saved."
        case .staleRevision: "The Mac changed; pulled the latest."
        case .rejected(let reason): Self.rejection(reason)
        case .invalidResponse: "Your Mac sent something unexpected."
        }
    }

    private static func rejection(_ reason: String) -> String {
        switch reason {
        case "too_many_pins": "The Mac allows up to 2 stars per provider."
        case "unknown_metric": "The Mac doesn't know one of those metrics."
        case "unknown_setting": "The Mac rejected a display setting."
        default: "The Mac refused that change (\(reason))."
        }
    }
}

/// A snapshot plus whether it came live from the Mac or from the on-device cache.
struct LoadedSnapshot: Sendable {
    let snapshot: LimitsSnapshot
    let fetchedAt: Date
    let route: FetchRoute

    var isCached: Bool { route == .cached }

    /// "Wi-Fi · Live" while fresh, otherwise "Offline · 12m ago".
    var statusText: String { isCached ? "\(route.label) · \(fetchedAt.shortAgo)" : "\(route.label) · Live" }

    /// "Wi-Fi · 2m ago", for places that never show "Live".
    var freshnessText: String { "\(route.label) · \(fetchedAt.shortAgo)" }
}

extension Date {
    var shortAgo: String {
        let minutes = Int(Date.now.timeIntervalSince(self) / 60)
        switch minutes {
        case ..<1: return "just now"
        case 1..<60: return "\(minutes)m ago"
        case 60..<(24 * 60): return "\(minutes / 60)h ago"
        default: return "\(minutes / (24 * 60))d ago"
        }
    }
}

enum LimitsClient {
    static func fetch(_ pairing: Pairing) async throws -> LoadedSnapshot {
        guard let url = pairing.limitsURL else { throw LimitsError.invalidResponse }
        guard let remote = pairing.remoteLimitsURL else {
            return try await fetch(url, token: pairing.token, timeout: 8, route: .wifi)
        }
        do {
            return try await fetch(url, token: pairing.token, timeout: 3, route: .wifi)
        } catch LimitsError.unreachable {
            return try await fetch(remote, token: pairing.token, timeout: 8, route: .tailscale)
        }
    }

    private static func fetch(_ url: URL, token: String, timeout: TimeInterval, route: FetchRoute) async throws -> LoadedSnapshot {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LimitsError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw LimitsError.invalidResponse }
        if http.statusCode == 401 { throw LimitsError.unauthorized }
        guard http.statusCode == 200, let snapshot = try? LimitsSnapshot.decode(from: data) else {
            throw LimitsError.invalidResponse
        }
        SharedStore.cache(data, route: route)
        if let layout = snapshot.layout { SharedStore.cacheLayout(layout) }
        return LoadedSnapshot(snapshot: snapshot, fetchedAt: .now, route: route)
    }

    /// Sends the whole layout with the user's edit applied. The Mac owns the revision: a 409 means our
    /// snapshot predates its layout and the caller must refetch rather than retry this body.
    static func writeLayout(_ layout: LimitsLayout, pairing: Pairing) async throws -> LimitsLayout {
        guard let url = pairing.layoutURL else { throw LayoutWriteError.invalidResponse }
        guard let remote = pairing.remoteLayoutURL else {
            return try await put(layout, to: url, token: pairing.token, timeout: 8)
        }
        do {
            return try await put(layout, to: url, token: pairing.token, timeout: 3)
        } catch LayoutWriteError.unreachable {
            return try await put(layout, to: remote, token: pairing.token, timeout: 8)
        }
    }

    private static func put(
        _ layout: LimitsLayout, to url: URL, token: String, timeout: TimeInterval
    ) async throws -> LimitsLayout {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "PUT"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(layout)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LayoutWriteError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw LayoutWriteError.invalidResponse }
        switch http.statusCode {
        case 200:
            guard let updated = try? JSONDecoder().decode(LimitsLayout.self, from: data) else {
                throw LayoutWriteError.invalidResponse
            }
            SharedStore.cacheLayout(updated)
            return updated
        case 401: throw LayoutWriteError.unauthorized
        case 409: throw LayoutWriteError.staleRevision
        case 422:
            let code = (try? JSONDecoder().decode(WireError.self, from: data))?.error ?? "refused"
            throw LayoutWriteError.rejected(code)
        default: throw LayoutWriteError.invalidResponse
        }
    }

    private struct WireError: Decodable {
        let error: String
    }

    static func cached() -> LoadedSnapshot? {
        guard let cache = SharedStore.cachedSnapshotData,
              let snapshot = try? LimitsSnapshot.decode(from: cache.data) else { return nil }
        return LoadedSnapshot(snapshot: snapshot, fetchedAt: cache.fetchedAt, route: .cached)
    }

    /// Live data when the Mac answers, otherwise the last cached snapshot together with the failure.
    static func loadPreferringLive() async -> (LoadedSnapshot?, LimitsError?) {
        guard let pairing = SharedStore.pairing else { return (nil, .notPaired) }
        do {
            return (try await fetch(pairing), nil)
        } catch let error as LimitsError {
            return (cached(), error)
        } catch {
            return (cached(), .invalidResponse)
        }
    }
}
