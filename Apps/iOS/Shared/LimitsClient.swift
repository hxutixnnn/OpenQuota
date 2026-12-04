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
        return LoadedSnapshot(snapshot: snapshot, fetchedAt: .now, route: route)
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
