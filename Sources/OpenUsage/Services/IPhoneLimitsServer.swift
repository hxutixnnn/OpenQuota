import CryptoKit
import Foundation
import Network

@MainActor
final class IPhoneLimitsServer {
    nonisolated static let port: UInt16 = 6737
    static let serviceType = "_openquota._tcp"
    private static let headLimit = 8192
    private static let maxConnections = 16

    private let queue = DispatchQueue(label: "openquota.iphone-limits")
    private let state: @MainActor () -> LocalUsageAPI.State
    private let requestedPort: UInt16
    private let advertise: Bool
    private var listener: NWListener?
    private var generation = UUID()
    private var clients: [UUID: NWConnection] = [:]
    private var token: String?

    init(port: UInt16 = port, advertise: Bool = true, state: @escaping @MainActor () -> LocalUsageAPI.State) {
        requestedPort = port
        self.advertise = advertise
        self.state = state
    }

    func start(token: String, onState: @escaping @MainActor (NWListener.State) -> Void) throws {
        stop()
        let port = requestedPort == 0 ? .any : NWEndpoint.Port(integerLiteral: requestedPort)
        let listener = try NWListener(using: .tcp, on: port)
        if advertise {
            listener.service = .init(type: Self.serviceType, txtRecord: NWTXTRecord(["v": "1"]))
        }
        let generation = self.generation
        listener.stateUpdateHandler = { [weak self] status in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                onState(status)
                if case .failed = status { self.stop() }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                guard let self, self.generation == generation else { connection.cancel(); return }
                self.accept(connection)
            }
        }
        self.token = token
        self.listener = listener
        listener.start(queue: queue)
    }

    var boundPort: UInt16? { listener?.port?.rawValue }

    func replaceToken(_ token: String) {
        self.token = token
        closeClients()
    }

    func stop() {
        generation = UUID()
        listener?.cancel()
        listener = nil
        token = nil
        closeClients()
    }

    private func closeClients() {
        clients.values.forEach { $0.cancel() }
        clients.removeAll()
    }

    private func accept(_ connection: NWConnection) {
        guard clients.count < Self.maxConnections else { connection.cancel(); return }
        let id = UUID()
        clients[id] = connection
        connection.start(queue: queue)
        receive(connection, id: id, buffer: Data())
        Task { @MainActor [weak self] in
            try await Task.sleep(for: .seconds(5))
            self?.clients.removeValue(forKey: id)?.cancel()
        }
    }

    private func receive(_ connection: NWConnection, id: UUID, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.headLimit - buffer.count) {
            [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, self.clients[id] != nil, let token = self.token else { return }
                var buffer = buffer
                if let data { buffer.append(data) }
                if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                    let response = Self.respond(head: head, token: token, state: self.state)
                    connection.send(content: Self.httpBytes(response), completion: .contentProcessed { [weak self] _ in
                        Task { @MainActor in self?.clients.removeValue(forKey: id)?.cancel() }
                    })
                } else if complete || error != nil || buffer.count == Self.headLimit {
                    self.clients.removeValue(forKey: id)?.cancel()
                } else {
                    self.receive(connection, id: id, buffer: buffer)
                }
            }
        }
    }

    static func respond(head: String, token: String, state: () -> LocalUsageAPI.State) -> LocalUsageAPI.Response {
        let lines = head.components(separatedBy: "\r\n")
        let auth = lines.dropFirst().compactMap { line -> Substring? in
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].caseInsensitiveCompare("Authorization") == .orderedSame else { return nil }
            return line[line.index(after: colon)...]
        }
        guard auth.count == 1, matches(auth[0], token: token) else {
            return .init(status: 401, body: Data(#"{"error":"unauthorized"}"#.utf8))
        }
        let request = LocalUsageServer.parseRequestLine(head)
        guard request.method == "GET", request.path == "/v1/limits" else {
            return .init(status: 404, body: Data(#"{"error":"not_found"}"#.utf8))
        }
        return LocalUsageAPI.respond(method: request.method, path: request.path, state: state())
    }

    private static func matches(_ value: Substring, token: String) -> Bool {
        let parts = value.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 2, parts[0].caseInsensitiveCompare("Bearer") == .orderedSame else { return false }
        let actual = SHA256.hash(data: Data(parts[1].utf8))
        let expected = SHA256.hash(data: Data(token.utf8))
        return zip(actual, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func httpBytes(_ response: LocalUsageAPI.Response) -> Data {
        let reason: String = switch response.status {
        case 200: "OK"
        case 401: "Unauthorized"
        case 404: "Not Found"
        default: "Internal Server Error"
        }
        let body = response.body ?? Data()
        var head = "HTTP/1.1 \(response.status) \(reason)\r\nConnection: close\r\n"
        head += "Content-Type: application/json\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\n"
        if response.status == 401 { head += "WWW-Authenticate: Bearer\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}
