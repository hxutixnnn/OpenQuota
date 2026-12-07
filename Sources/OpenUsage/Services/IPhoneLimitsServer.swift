import CryptoKit
import Darwin
import Foundation

@MainActor
final class IPhoneLimitsServer: NSObject, @preconcurrency NetServiceDelegate {
    nonisolated static let port: UInt16 = 6737
    private static let serviceType = "_openquota._tcp."
    private static let headLimit = 8192
    /// Layout writes carry the whole layout back; a few providers of rows stay well under this.
    private static let bodyLimit = 65_536
    private static let maxConnections = 16
    private static let idleTimeout: DispatchTimeInterval = .seconds(5)
    private static let headTerminator = Data("\r\n\r\n".utf8)

    enum State {
        case ready
        case failed(Error)
        case discoveryFailed
    }

    private let queue = DispatchQueue.main
    private let state: @MainActor () -> LocalUsageAPI.State
    private let applyLayout: @MainActor (LimitsLayout) -> LocalUsageAPI.Response
    private let requestedPort: UInt16
    private let advertise: Bool
    private var listener: DispatchSourceRead?
    private var closingListener = false
    private var pendingStart: (() -> Void)?
    private var service: NetService?
    private var onState: ((State) -> Void)?
    private var clients: [Int32: Client] = [:]
    private var token: String?
    private(set) var boundPort: UInt16?

    init(
        port: UInt16 = port,
        advertise: Bool = true,
        state: @escaping @MainActor () -> LocalUsageAPI.State,
        applyLayout: @escaping @MainActor (LimitsLayout) -> LocalUsageAPI.Response
    ) {
        requestedPort = port
        self.advertise = advertise
        self.state = state
        self.applyLayout = applyLayout
    }

    isolated deinit {
        stop()
    }

    func start(token: String, onState: @escaping (State) -> Void) {
        stop()
        self.token = token
        if closingListener {
            pendingStart = { [weak self] in self?.open(onState: onState) }
        } else {
            open(onState: onState)
        }
    }

    private func open(onState: @escaping (State) -> Void) {
        do {
            let (fd, port) = try Self.openSocket(port: requestedPort)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.acceptClients(on: fd) }
            }
            source.setCancelHandler { [weak self] in
                Darwin.close(fd)
                MainActor.assumeIsolated { self?.listenerClosed() }
            }
            listener = source
            boundPort = port
            self.onState = onState
            source.activate()
            if advertise { publish(port: port) }
            onState(.ready)
        } catch {
            token = nil
            onState(.failed(error))
        }
    }

    private func listenerClosed() {
        closingListener = false
        let start = pendingStart
        pendingStart = nil
        start?()
    }

    func replaceToken(_ token: String) {
        self.token = token
        closeClients()
    }

    func stop() {
        pendingStart = nil
        service?.delegate = nil
        service?.stop()
        service = nil
        if let listener {
            closingListener = true
            listener.cancel()
            self.listener = nil
        }
        boundPort = nil
        token = nil
        onState = nil
        closeClients()
    }

    private func publish(port: UInt16) {
        let service = NetService(domain: "local.", type: Self.serviceType, name: "", port: Int32(port))
        service.delegate = self
        service.setTXTRecord(NetService.data(fromTXTRecord: ["v": Data("1".utf8)]))
        self.service = service
        service.publish()
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        guard sender === service else { return }
        AppLog.error(.localAPI, "iPhone sharing: Bonjour publication failed (\(errorDict))")
        onState?(.discoveryFailed)
    }

    private func closeClients() {
        for fd in Array(clients.keys) { closeClient(fd) }
    }

    private func acceptClients(on listener: Int32) {
        for _ in 0..<Self.maxConnections {
            let fd = Darwin.accept(listener, nil, nil)
            if fd < 0 {
                switch errno {
                case EINTR, ECONNABORTED, EPROTO: continue
                case EAGAIN: return
                default:
                    let error = Self.socketError("accept")
                    let callback = onState
                    stop()
                    callback?(.failed(error))
                    return
                }
            }
            guard clients.count < Self.maxConnections else {
                Darwin.close(fd)
                continue
            }
            do {
                try Self.configureNonblocking(fd)
                try Self.setOption(fd, SOL_SOCKET, SO_NOSIGPIPE, 1)
                watchClient(fd)
            } catch {
                Darwin.close(fd)
                AppLog.error(.localAPI, "iPhone sharing: \(error.localizedDescription)")
            }
        }
    }

    private func watchClient(_ fd: Int32) {
        let client = Client(
            read: DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue),
            timer: DispatchSource.makeTimerSource(queue: queue)
        )
        clients[fd] = client
        client.track(client.read)
        client.read.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.receive(from: fd) }
        }
        client.timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.closeClient(fd) }
        }
        client.resetTimeout()
        client.read.activate()
        client.timer.activate()
    }

    private func receive(from fd: Int32) {
        guard let client = clients[fd], let token else { return }
        let remaining = client.headText == nil ? Self.headLimit - client.head.count : Self.bodyLimit - client.body.count
        guard remaining > 0 else { return closeClient(fd) }
        var chunk = Data(count: remaining)
        let count = chunk.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress, $0.count, 0) }
        if count <= 0 {
            if count == 0 || (errno != EAGAIN && errno != EINTR) { closeClient(fd) }
            return
        }
        client.resetTimeout()
        let bytes = chunk.prefix(count)

        if client.headText == nil {
            client.head.append(bytes)
            guard let end = client.head.range(of: Self.headTerminator) else {
                if client.head.count == Self.headLimit { closeClient(fd) }
                return
            }
            let head = String(decoding: client.head[..<end.lowerBound], as: UTF8.self)
            client.headText = head
            // Only a PUT carries a body; anything else is answered as soon as its head arrives.
            let expectsBody = LocalUsageServer.parseRequestLine(head).method == "PUT"
            client.expectedBody = expectsBody ? Self.contentLength(in: head) : 0
            client.body = Data(client.head[end.upperBound...])
            client.head = Data()
            if client.body.count > Self.bodyLimit { return closeClient(fd) }
        } else {
            client.body.append(bytes)
            if client.body.count > Self.bodyLimit { return closeClient(fd) }
        }

        guard let head = client.headText, client.body.count >= (client.expectedBody ?? 0) else { return }
        client.response = Self.httpBytes(
            Self.respond(head: head, body: client.body, token: token, state: state, applyLayout: applyLayout)
        )
        let write = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
        client.write = write
        client.track(write)
        write.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.send(to: fd) }
        }
        client.read.cancel()
        write.activate()
    }

    /// The request's declared body length, clamped to the route's cap. A missing or malformed value
    /// means no body: the layout route then answers 400 instead of hanging.
    private static func contentLength(in head: String) -> Int {
        for line in head.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].caseInsensitiveCompare("Content-Length") == .orderedSame else { continue }
            return min(max(0, Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0), bodyLimit)
        }
        return 0
    }

    private func send(to fd: Int32) {
        guard let client = clients[fd] else { return }
        let count = client.response.withUnsafeBytes {
            Darwin.send(fd, $0.baseAddress?.advanced(by: client.sent), min($0.count - client.sent, 64 * 1024), 0)
        }
        if count <= 0 {
            if count == 0 || (errno != EAGAIN && errno != EINTR) { closeClient(fd) }
            return
        }
        client.sent += count
        if client.sent == client.response.count {
            closeClient(fd)
        } else {
            client.resetTimeout()
        }
    }

    private func closeClient(_ fd: Int32) {
        guard let client = clients.removeValue(forKey: fd) else { return }
        client.timer.cancel()
        client.read.cancel()
        client.write?.cancel()
        // Both socket sources must release the descriptor before it closes.
        client.sources.notify(queue: queue) { Darwin.close(fd) }
    }

    private final class Client {
        let read: DispatchSourceRead
        let timer: DispatchSourceTimer
        let sources = DispatchGroup()
        var write: DispatchSourceWrite?
        var head = Data()
        var headText: String?
        var body = Data()
        var expectedBody: Int?
        var response = Data()
        var sent = 0

        init(read: DispatchSourceRead, timer: DispatchSourceTimer) {
            self.read = read
            self.timer = timer
        }

        func track(_ source: any DispatchSourceProtocol) {
            let sources = sources
            sources.enter()
            source.setCancelHandler { sources.leave() }
        }

        @MainActor
        func resetTimeout() {
            timer.schedule(deadline: .now() + IPhoneLimitsServer.idleTimeout)
        }
    }

    private static func openSocket(port: UInt16) throws -> (Int32, UInt16) {
        let ipv6 = Darwin.socket(AF_INET6, SOCK_STREAM, IPPROTO_TCP)
        let fd = ipv6 >= 0 ? ipv6 : Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw socketError("socket") }
        do {
            try configureNonblocking(fd)
            try setOption(fd, SOL_SOCKET, SO_REUSEADDR, 1)
            let boundPort: UInt16
            if ipv6 >= 0 {
                try setOption(fd, IPPROTO_IPV6, IPV6_V6ONLY, 0)
                var address = sockaddr_in6()
                address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
                address.sin6_family = sa_family_t(AF_INET6)
                address.sin6_addr = in6addr_any
                address.sin6_port = port.bigEndian
                try bind(fd, to: &address)
                boundPort = UInt16(bigEndian: address.sin6_port)
            } else {
                var address = sockaddr_in()
                address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                address.sin_family = sa_family_t(AF_INET)
                address.sin_addr = in_addr(s_addr: INADDR_ANY)
                address.sin_port = port.bigEndian
                try bind(fd, to: &address)
                boundPort = UInt16(bigEndian: address.sin_port)
            }
            guard Darwin.listen(fd, Int32(maxConnections)) == 0 else { throw socketError("listen") }
            return (fd, boundPort)
        } catch {
            Darwin.close(fd)
            throw error
        }
    }

    private static func bind<Address>(_ fd: Int32, to address: inout Address) throws {
        var size = socklen_t(MemoryLayout<Address>.size)
        try withUnsafeMutablePointer(to: &address) { address in
            try address.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                guard Darwin.bind(fd, $0, size) == 0 else { throw socketError("bind") }
                guard getsockname(fd, $0, &size) == 0 else { throw socketError("getsockname") }
            }
        }
    }

    private static func configureNonblocking(_ fd: Int32) throws {
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0,
              fcntl(fd, F_SETFL, flags | O_NONBLOCK) >= 0,
              fcntl(fd, F_SETFD, FD_CLOEXEC) >= 0 else { throw socketError("fcntl") }
    }

    private static func setOption(_ fd: Int32, _ level: Int32, _ option: Int32, _ value: Int32) throws {
        var value = value
        guard setsockopt(fd, level, option, &value, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw socketError("setsockopt")
        }
    }

    private static func socketError(_ operation: String) -> NSError {
        let code = errno
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
            NSLocalizedDescriptionKey: "\(operation): \(String(cString: strerror(code)))"
        ])
    }

    static func respond(
        head: String,
        body: Data,
        token: String,
        state: () -> LocalUsageAPI.State,
        applyLayout: (LimitsLayout) -> LocalUsageAPI.Response
    ) -> LocalUsageAPI.Response {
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
        switch (request.method, request.path) {
        case ("GET", "/v1/limits"):
            return LocalUsageAPI.respond(method: request.method, path: request.path, state: state())
        case ("PUT", "/v1/layout"):
            return LocalUsageAPI.respondLayoutWrite(body: body, apply: applyLayout)
        default:
            return .init(status: 404, body: Data(#"{"error":"not_found"}"#.utf8))
        }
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
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 409: "Conflict"
        case 422: "Unprocessable Entity"
        default: "Internal Server Error"
        }
        let body = response.body ?? Data()
        var head = "HTTP/1.1 \(response.status) \(reason)\r\nConnection: close\r\n"
        head += "Content-Type: application/json\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\n"
        if response.status == 401 { head += "WWW-Authenticate: Bearer\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}
