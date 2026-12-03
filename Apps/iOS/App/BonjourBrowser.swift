import Network
import Observation

struct DiscoveredMac: Identifiable, Hashable {
    let name: String
    let result: NWBrowser.Result
    var id: String { name }
}

@MainActor
@Observable
final class BonjourBrowser {
    private(set) var macs: [DiscoveredMac] = []
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_openquota._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let macs = results.compactMap { result -> DiscoveredMac? in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                return DiscoveredMac(name: name, result: result)
            }
            Task { @MainActor in self?.macs = macs.sorted { $0.name < $1.name } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    /// Resolves a Bonjour service to a concrete host and port by opening a short-lived connection.
    func resolve(_ mac: DiscoveredMac) async -> (host: String, port: Int)? {
        let connection = NWConnection(to: mac.result.endpoint, using: .tcp)
        return await withCheckedContinuation { continuation in
            let box = ResumeOnce(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
                        let text = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                        box.resume((text, Int(port.rawValue)))
                    } else {
                        box.resume(nil)
                    }
                    connection.cancel()
                case .failed, .cancelled:
                    box.resume(nil)
                default: break
                }
            }
            connection.start(queue: .main)
        }
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private var continuation: CheckedContinuation<(host: String, port: Int)?, Never>?
    init(_ continuation: CheckedContinuation<(host: String, port: Int)?, Never>) { self.continuation = continuation }
    func resume(_ value: (host: String, port: Int)?) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}
