import Combine
import Foundation
import Network
import Security

/// Validated notification payload accepted by the loopback-only Developer API.
struct DeveloperAPINotification: Equatable, Sendable {
    let title: String
    let subtitle: String?
    let symbol: String
    let duration: TimeInterval

    init(
        title: String,
        subtitle: String? = nil,
        symbol: String = "sparkles",
        duration: TimeInterval = LocalDeveloperAPI.defaultDurationSeconds
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.duration = duration
    }
}

/// Optional, off-by-default loopback-only (`127.0.0.1`) HTTP/1.1 notification API
/// backed by `Network.NWListener`.
///
/// Security invariants:
/// - Never starts automatically on `init`.
/// - Strictly binds `NWEndpoint.Host.ipv4(.loopback)` with `acceptLocalOnly = true`.
/// - Protects `POST /v1/notify` with a 32-byte cryptographically random bearer token
///   compared in constant time.
/// - Enforces bounded header/body reads (`8 KB` body max), idle socket timeouts,
///   connection limit, SF Symbol allowlist, and a `5 req/s` notification rate limit.
@MainActor
final class LocalDeveloperAPI: ObservableObject {
    nonisolated static let defaultPort: UInt16 = 41920
    nonisolated static let minPort: UInt16 = 1024
    nonisolated static let maxPort: UInt16 = 65535
    nonisolated static let maxHeaderBytes: Int = 8192
    nonisolated static let maxBodyBytes: Int = 8192
    nonisolated static let maxRequestBytes: Int = maxHeaderBytes + maxBodyBytes
    nonisolated static let maxTitleChars: Int = 120
    nonisolated static let maxSubtitleChars: Int = 160
    nonisolated static let maxSymbolLength: Int = 48
    nonisolated static let minDurationSeconds: TimeInterval = 0.8
    nonisolated static let maxDurationSeconds: TimeInterval = 10.0
    nonisolated static let defaultDurationSeconds: TimeInterval = 3.0
    nonisolated static let maxNotificationsPerSecond: Int = 5
    nonisolated static let maxConcurrentConnections: Int = 8

    private static let enabledDefaultsKey = "developerAPI.enabled"
    private static let portDefaultsKey = "developerAPI.port"
    private static let tokenDefaultsKey = "developerAPI.token"

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isRunning: Bool = false
    @Published var port: UInt16 {
        didSet {
            let clamped = Self.clampedPort(port)
            if clamped != port {
                port = clamped
                return
            }
            guard oldValue != port else { return }
            defaults?.set(Int(port), forKey: Self.portDefaultsKey)
            if isRunning || listener != nil {
                stop()
                if isEnabled {
                    start()
                }
            }
        }
    }
    @Published private(set) var bearerToken: String
    @Published private(set) var lastError: String?
    @Published private(set) var requestCount: Int = 0

    var onNotification: ((DeveloperAPINotification) -> Void)?

    private let defaults: UserDefaults?
    private let listenerQueue = DispatchQueue(label: "com.dev.NotchIsland.DeveloperAPI", qos: .utility)
    private let connectionRegistry = ConnectionRegistry(limit: LocalDeveloperAPI.maxConcurrentConnections)
    private var notificationTimestamps: [TimeInterval] = []
    private var activeListenerID: ObjectIdentifier?
    nonisolated(unsafe) private var listener: NWListener?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults?.bool(forKey: Self.enabledDefaultsKey) ?? false

        if let rawPort = defaults?.object(forKey: Self.portDefaultsKey) as? Int,
           rawPort >= Int(UInt16.min), rawPort <= Int(UInt16.max) {
            self.port = Self.clampedPort(UInt16(rawPort))
        } else {
            self.port = Self.defaultPort
        }

        if let savedToken = defaults?.string(forKey: Self.tokenDefaultsKey),
           Self.isValidTokenFormat(savedToken) {
            self.bearerToken = savedToken
        } else {
            let fresh = Self.generateToken()
            self.bearerToken = fresh
            defaults?.set(fresh, forKey: Self.tokenDefaultsKey)
        }
    }

    deinit {
        let active = listener
        listener = nil
        active?.cancel()
        connectionRegistry.cancelAll()
    }

    // MARK: - Lifecycle

    func setEnabled(_ enabled: Bool) {
        if isEnabled != enabled {
            isEnabled = enabled
        }
        defaults?.set(enabled, forKey: Self.enabledDefaultsKey)
        if enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        if listener != nil, isRunning {
            return
        }
        stop()

        let resolvedPort = Self.clampedPort(port)
        guard let nwPort = NWEndpoint.Port(rawValue: resolvedPort) else {
            lastError = "Invalid port \(resolvedPort)"
            return
        }

        let parameters = NWParameters.tcp
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: .ipv4(.loopback),
            port: nwPort
        )

        do {
            let newListener = try NWListener(using: parameters)
            let listenerID = ObjectIdentifier(newListener)
            listener = newListener
            activeListenerID = listenerID

            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.activeListenerID == listenerID else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                    case .failed(let error):
                        self.lastError = error.localizedDescription
                        self.isRunning = false
                        self.activeListenerID = nil
                        let failed = self.listener
                        self.listener = nil
                        failed?.cancel()
                    case .waiting(let error):
                        self.lastError = error.localizedDescription
                        self.isRunning = false
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            let queue = listenerQueue
            let registry = connectionRegistry
            newListener.newConnectionHandler = { [weak self] connection in
                guard Self.isLoopbackEndpoint(connection.endpoint) else {
                    connection.cancel()
                    return
                }
                let handler = HTTPConnectionHandler(
                    connection: connection,
                    queue: queue,
                    routeHandler: { [weak self] method, path, authHeader, body in
                        await MainActor.run {
                            guard let self else {
                                return (503, #"{"error":"unavailable"}"#)
                            }
                            return self.handleRequest(
                                method: method,
                                path: path,
                                authHeader: authHeader,
                                body: body
                            )
                        }
                    }
                )
                guard registry.register(handler) else {
                    connection.cancel()
                    return
                }
                let handlerID = ObjectIdentifier(handler)
                handler.setReleaseCallback {
                    registry.release(handlerID)
                }
                handler.start()
            }

            newListener.start(queue: queue)
        } catch {
            lastError = error.localizedDescription
            isRunning = false
            activeListenerID = nil
            listener = nil
        }
    }

    func stop() {
        let active = listener
        listener = nil
        activeListenerID = nil
        active?.cancel()
        connectionRegistry.cancelAll()
        if isRunning {
            isRunning = false
        }
    }

    func regenerateToken() {
        let fresh = Self.generateToken()
        bearerToken = fresh
        defaults?.set(fresh, forKey: Self.tokenDefaultsKey)
    }

    // MARK: - Request Handling

    private func handleRequest(
        method: String,
        path: String,
        authHeader: String?,
        body: Data
    ) -> (status: Int, jsonBody: String) {
        let result = Self.routeHTTPRequest(
            method: method,
            path: path,
            authHeader: authHeader,
            body: body,
            expectedToken: bearerToken
        )

        if let notification = result.notification {
            let now = ProcessInfo.processInfo.systemUptime
            notificationTimestamps.removeAll { now - $0 >= 1.0 }
            if notificationTimestamps.count >= Self.maxNotificationsPerSecond {
                return (429, #"{"error":"rate_limited"}"#)
            }
            notificationTimestamps.append(now)
            requestCount &+= 1
            onNotification?(notification)
            return (result.status, result.jsonBody)
        }

        if result.status == 200 {
            requestCount &+= 1
        }
        return (result.status, result.jsonBody)
    }

    // MARK: - Pure Security & Routing Helpers

    nonisolated static func clampedPort(_ port: UInt16) -> UInt16 {
        min(max(port, minPort), maxPort)
    }

    nonisolated static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let lhs = Array(a.utf8)
        let rhs = Array(b.utf8)
        let maxLen = max(lhs.count, rhs.count)
        var diff: UInt8 = lhs.count == rhs.count ? 0 : 1
        for index in 0..<maxLen {
            let x = index < lhs.count ? lhs[index] : 0
            let y = index < rhs.count ? rhs[index] : 0
            diff |= x ^ y
        }
        return diff == 0
    }

    nonisolated static func sanitizedSymbol(_ raw: String?) -> String {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.count <= maxSymbolLength else {
            return "sparkles"
        }
        let allowed = trimmed.utf8.allSatisfy { byte in
            (byte >= 0x41 && byte <= 0x5A) ||
            (byte >= 0x61 && byte <= 0x7A) ||
            (byte >= 0x30 && byte <= 0x39) ||
            byte == 0x2E ||
            byte == 0x5F
        }
        return allowed ? trimmed : "sparkles"
    }

    private struct RawNotificationPayload: Decodable {
        let title: String?
        let subtitle: String?
        let symbol: String?
        let duration: Double?
    }

    nonisolated static func parseNotificationJSON(_ data: Data) -> DeveloperAPINotification? {
        guard !data.isEmpty, data.count <= maxBodyBytes else {
            return nil
        }
        guard let payload = try? JSONDecoder().decode(RawNotificationPayload.self, from: data),
              let rawTitle = payload.title else {
            return nil
        }
        let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return nil
        }
        let title = String(trimmedTitle.prefix(maxTitleChars))

        let subtitle: String?
        if let rawSubtitle = payload.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawSubtitle.isEmpty {
            subtitle = String(rawSubtitle.prefix(maxSubtitleChars))
        } else {
            subtitle = nil
        }

        let symbol = sanitizedSymbol(payload.symbol)

        let duration: TimeInterval
        if let rawDuration = payload.duration, rawDuration.isFinite {
            duration = min(max(rawDuration, minDurationSeconds), maxDurationSeconds)
        } else {
            duration = defaultDurationSeconds
        }

        return DeveloperAPINotification(
            title: title,
            subtitle: subtitle,
            symbol: symbol,
            duration: duration
        )
    }

    nonisolated static func routeHTTPRequest(
        method: String,
        path: String,
        authHeader: String?,
        body: Data,
        expectedToken: String
    ) -> (status: Int, jsonBody: String, notification: DeveloperAPINotification?) {
        let upperMethod = method.uppercased()
        let routePath = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? path

        switch routePath {
        case "/v1/health":
            guard upperMethod == "GET" else {
                return (405, #"{"error":"method_not_allowed"}"#, nil)
            }
            return (200, #"{"ok":true,"app":"Dynamic Pill"}"#, nil)

        case "/v1/notify":
            guard upperMethod == "POST" else {
                return (405, #"{"error":"method_not_allowed"}"#, nil)
            }
            guard !expectedToken.isEmpty,
                  let supplied = extractBearerToken(from: authHeader),
                  constantTimeEquals(supplied, expectedToken) else {
                return (401, #"{"error":"unauthorized"}"#, nil)
            }
            guard body.count <= maxBodyBytes,
                  let notification = parseNotificationJSON(body) else {
                return (400, #"{"error":"invalid_payload"}"#, nil)
            }
            return (202, #"{"accepted":true}"#, notification)

        default:
            return (404, #"{"error":"not_found"}"#, nil)
        }
    }

    nonisolated private static func extractBearerToken(from authHeader: String?) -> String? {
        guard let authHeader else { return nil }
        let trimmed = authHeader.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 7, trimmed.prefix(7).lowercased() == "bearer " else {
            return nil
        }
        let token = String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        return token.isEmpty ? nil : token
    }

    nonisolated private static func isValidTokenFormat(_ token: String) -> Bool {
        token.count == 64 && token.utf8.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) ||
            (byte >= 0x41 && byte <= 0x46) ||
            (byte >= 0x61 && byte <= 0x66)
        }
    }

    nonisolated private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        var rng = SystemRandomNumberGenerator()
        return (0..<32)
            .map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }
            .joined()
    }

    nonisolated private static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        switch endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let address):
                return address.rawValue.first == 127
            case .ipv6(let address):
                return address == .loopback
            case .name(let hostname, _):
                return hostname == "127.0.0.1" || hostname == "localhost"
            @unknown default:
                return false
            }
        default:
            return false
        }
    }
}

// MARK: - Connection Management

private final class ConnectionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var active: [ObjectIdentifier: HTTPConnectionHandler] = [:]

    init(limit: Int) {
        self.limit = limit
    }

    func register(_ handler: HTTPConnectionHandler) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard active.count < limit else { return false }
        active[ObjectIdentifier(handler)] = handler
        return true
    }

    func release(_ id: ObjectIdentifier) {
        lock.lock()
        let removed = active.removeValue(forKey: id)
        lock.unlock()
        _ = removed
    }

    func cancelAll() {
        lock.lock()
        let handlers = Array(active.values)
        active.removeAll()
        lock.unlock()
        for handler in handlers {
            handler.cancel()
        }
    }
}

private final class HTTPConnectionHandler: @unchecked Sendable {
    private static let headerTerminator = Data("\r\n\r\n".utf8)
    private static let readTimeout: DispatchTimeInterval = .seconds(5)

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let routeHandler: @Sendable (String, String, String?, Data) async -> (status: Int, jsonBody: String)
    private var onRelease: (@Sendable () -> Void)?

    private var buffer = Data()
    private var finished = false
    private var timeoutWorkItem: DispatchWorkItem?

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        routeHandler: @escaping @Sendable (String, String, String?, Data) async -> (status: Int, jsonBody: String)
    ) {
        self.connection = connection
        self.queue = queue
        self.routeHandler = routeHandler
    }

    func setReleaseCallback(_ callback: @escaping @Sendable () -> Void) {
        self.onRelease = callback
    }

    func cancel() {
        queue.async {
            self.finish()
        }
    }

    func start() {
        let item = DispatchWorkItem { [weak self] in
            self?.finish()
        }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + Self.readTimeout, execute: item)

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.finish()
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveNextChunk()
    }

    private func receiveNextChunk() {
        guard !finished else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
            }
            if error != nil {
                self.finish()
                return
            }
            self.evaluateBuffer(isComplete: isComplete)
        }
    }

    private func evaluateBuffer(isComplete: Bool) {
        if buffer.count > LocalDeveloperAPI.maxRequestBytes {
            sendResponse(status: 400, jsonBody: #"{"error":"invalid_payload"}"#)
            return
        }

        guard let headerEndRange = buffer.range(of: Self.headerTerminator) else {
            if buffer.count > LocalDeveloperAPI.maxHeaderBytes || isComplete {
                sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
            } else {
                receiveNextChunk()
            }
            return
        }

        guard headerEndRange.lowerBound <= LocalDeveloperAPI.maxHeaderBytes else {
            sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
            return
        }

        let headerData = buffer.subdata(in: buffer.startIndex..<headerEndRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
            return
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
            return
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
            return
        }

        let method = String(parts[0])
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let name = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            if name == "content-length", let existing = headers[name], existing != value {
                sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
                return
            }
            headers[name] = value
        }

        if let transferEncoding = headers["transfer-encoding"],
           !transferEncoding.isEmpty {
            sendResponse(status: 400, jsonBody: #"{"error":"unsupported_encoding"}"#)
            return
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0 else {
                sendResponse(status: 400, jsonBody: #"{"error":"invalid_request"}"#)
                return
            }
            guard parsed <= LocalDeveloperAPI.maxBodyBytes else {
                sendResponse(status: 400, jsonBody: #"{"error":"invalid_payload"}"#)
                return
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let bodyStart = headerEndRange.upperBound
        let availableBody = buffer.count - bodyStart
        if availableBody < contentLength {
            if isComplete {
                sendResponse(status: 400, jsonBody: #"{"error":"invalid_payload"}"#)
            } else {
                receiveNextChunk()
            }
            return
        }

        let body = contentLength > 0
            ? buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
            : Data()
        let authHeader = headers["authorization"]

        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil

        let handler = routeHandler
        let queue = self.queue
        Task { [weak self] in
            let response = await handler(method, path, authHeader, body)
            queue.async { [weak self] in
                self?.sendResponse(status: response.status, jsonBody: response.jsonBody)
            }
        }
    }

    private func sendResponse(status: Int, jsonBody: String) {
        guard !finished else { return }
        let bodyData = Data(jsonBody.utf8)
        let reason = Self.reasonPhrase(for: status)
        let head = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: application/json; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "X-Content-Type-Options: nosniff",
            "Cache-Control: no-store",
            "",
            ""
        ].joined(separator: "\r\n")
        var packet = Data(head.utf8)
        packet.append(bodyData)

        connection.send(content: packet, completion: .contentProcessed { [weak self] _ in
            self?.finish()
        })
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        let release = onRelease
        onRelease = nil
        release?()
    }

    private static func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 429: "Too Many Requests"
        case 503: "Service Unavailable"
        default: "Error"
        }
    }
}
