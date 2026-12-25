import CryptoKit
import Foundation
import Network

enum ViewerAuthOutcome {
    case success(width: Int, height: Int)
    case failure(String)
}

/// Viewer (client) role: TLS over Network.framework with the WebSocket
/// upgrade and framing done here (`WebSocketFrame.swift`).
///
/// Neither URLSessionWebSocketTask nor NWProtocolWebSocket lets the caller
/// decide where a name resolves to, and that is exactly what a fresh tunnel
/// needs: its `*.trycloudflare.com` name takes ~15-30s to appear in DNS, and
/// a resolver asked too early caches NXDOMAIN for a while — "could not
/// connect" even though the tunnel is up. So attempts alternate between the
/// system resolver and a DNS-over-HTTPS lookup (`PublicDNS`), the latter
/// connecting to the edge IP directly with the tunnel name as TLS SNI and
/// Host header. Nothing here caps the message size either (URLSession's
/// WebSocket refused frames over 1 MB).
final class ViewerClient {
    var onAuthResult: ((ViewerAuthOutcome) -> Void)?
    var onFrame: ((Data) -> Void)?
    var onDisconnected: (() -> Void)?
    var onPongTimestamp: ((Double) -> Void)?

    private let queue = DispatchQueue(label: "com.litedesk.viewer")
    private var connection: NWConnection?
    /// Bumped on every connect/disconnect so callbacks belonging to an
    /// older connection or attempt are ignored.
    private var generation = 0
    private var authResolved = false
    private var decoder = WebSocketFrameDecoder(expectsMaskedFrames: false)

    /// Long enough for a just-created tunnel to become reachable.
    private let connectWindow: TimeInterval = 45
    private let attemptTimeout: TimeInterval = 8

    /// Connects to a Cloudflare Tunnel hostname over `wss://` on the
    /// implicit port 443, where Cloudflare's edge terminates TLS.
    func connect(host: String, password: String) {
        queue.async { [weak self] in
            guard let self else { return }
            self.tearDown()
            guard Self.buildURL(host: host)?.host != nil else {
                self.onAuthResult?(.failure("Noto'g'ri manzil"))
                return
            }
            self.authResolved = false
            let deadline = Date().addingTimeInterval(self.connectWindow)
            self.attempt(host: host, password: password, number: 0, deadline: deadline, generation: self.generation)
        }
    }

    func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            let current = self.connection
            self.connection = nil
            self.tearDown()
            guard let current else { return }
            current.stateUpdateHandler = nil
            let close = WebSocketFrameEncoder.encode(
                opcode: .close, payload: Data([0x03, 0xE8]),
                maskingKey: WebSocketFrameEncoder.randomMaskingKey())
            current.send(content: close, completion: .contentProcessed { _ in current.cancel() })
        }
    }

    func sendMouseEvent<T: Encodable>(_ message: T) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        queue.async { [weak self] in
            self?.send(.text, data)
        }
    }

    /// Sends a ping carrying the current time; the host echoes it back in a
    /// "pong", letting `onPongTimestamp` report round-trip latency.
    func sendPing() {
        sendMouseEvent(PingMessage(ts: Date().timeIntervalSince1970))
    }

    /// Pure URL-building logic, split out so it's unit-testable without
    /// spinning up a real socket.
    static func buildURL(host: String) -> URL? {
        URL(string: "wss://\(host)/")
    }

    // MARK: - Connecting

    private func tearDown() {
        generation += 1
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        decoder = WebSocketFrameDecoder(expectsMaskedFrames: false)
    }

    /// Even-numbered attempts go through the system resolver, odd ones
    /// through DNS-over-HTTPS.
    private func attempt(host: String, password: String, number: Int, deadline: Date, generation: Int) {
        var settled = false
        var lastConnection: NWConnection?

        let retryOrFail: (String) -> Void = { [weak self] message in
            guard let self, !settled, self.generation == generation else { return }
            settled = true
            lastConnection?.stateUpdateHandler = nil
            lastConnection?.cancel()
            self.connection = nil
            guard Date() < deadline else {
                self.authResolved = true
                self.onAuthResult?(.failure(message))
                return
            }
            self.queue.asyncAfter(deadline: .now() + (number == 0 ? 0 : 1.5)) { [weak self] in
                guard let self, self.generation == generation else { return }
                self.attempt(host: host, password: password, number: number + 1, deadline: deadline, generation: generation)
            }
        }

        let open: (NWEndpoint.Host) -> Void = { [weak self] target in
            guard let self, !settled, self.generation == generation else { return }
            let connection = NWConnection(host: target, port: 443, using: Self.parameters(serverName: host))
            lastConnection = connection
            self.connection = connection
            connection.stateUpdateHandler = { [weak self] state in
                guard let self, self.generation == generation else { return }
                switch state {
                case .ready:
                    self.upgrade(connection, host: host) { error in
                        if let error {
                            retryOrFail(error)
                            return
                        }
                        guard !settled else { return }
                        settled = true
                        self.decoder = WebSocketFrameDecoder(expectsMaskedFrames: false)
                        self.send(.text, (try? JSONEncoder().encode(AuthMessage(password: password))) ?? Data())
                        self.receiveLoop(connection, generation: generation)
                    }
                case .waiting(let error), .failed(let error):
                    if settled {
                        self.handleConnectionEnded(generation: generation)
                    } else {
                        retryOrFail(error.localizedDescription)
                    }
                default:
                    break
                }
            }
            connection.start(queue: self.queue)
        }

        if number % 2 == 0 {
            open(NWEndpoint.Host(host))
        } else {
            Task { [weak self] in
                let result = await PublicDNS.resolveIPv4(host)
                self?.queue.async {
                    if case .resolved(let addresses) = result, let ip = addresses.first {
                        open(NWEndpoint.Host(ip))
                    } else {
                        retryOrFail("Manzil topilmadi (DNS)")
                    }
                }
            }
        }

        queue.asyncAfter(deadline: .now() + attemptTimeout) {
            retryOrFail("Ulanib bo'lmadi (vaqt tugadi)")
        }
    }

    private static func parameters(serverName: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, serverName)
        sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: tls, tcp: tcp)
    }

    /// RFC 6455 opening handshake. Calls back with nil once the server
    /// answered 101, or an error text (e.g. Cloudflare's 530 while the
    /// tunnel isn't routable yet), which makes the caller retry.
    private func upgrade(_ connection: NWConnection, host: String, completion: @escaping (String?) -> Void) {
        let key = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
        let request = "GET / HTTP/1.1\r\n"
            + "Host: \(host)\r\n"
            + "Upgrade: websocket\r\n"
            + "Connection: Upgrade\r\n"
            + "Sec-WebSocket-Key: \(key)\r\n"
            + "Sec-WebSocket-Version: 13\r\n"
            + "User-Agent: LiteDesk\r\n\r\n"
        connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
            if let error { completion(error.localizedDescription) }
        })

        var buffer = Data()
        func readHeaders() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { buffer.append(data) }
                if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                    let status = head.split(separator: "\r\n").first.map(String.init) ?? ""
                    guard status.contains(" 101") else {
                        completion("Server javobi: \(status.isEmpty ? "—" : status)")
                        return
                    }
                    let expected = Self.acceptKey(for: key)
                    guard head.range(of: "Sec-WebSocket-Accept: \(expected)", options: .caseInsensitive) != nil else {
                        completion("WebSocket handshake xatosi")
                        return
                    }
                    completion(nil)
                    let rest = Data(buffer[end.upperBound...])
                    if !rest.isEmpty { self.handleIncoming(rest, generation: self.generation) }
                    return
                }
                if let error {
                    completion(error.localizedDescription)
                } else if isComplete || buffer.count > 16 * 1024 {
                    completion("Server ulanishni yopdi")
                } else {
                    readHeaders()
                }
            }
        }
        readHeaders()
    }

    static func acceptKey(for key: String) -> String {
        let digest = Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))
        return Data(digest).base64EncodedString()
    }

    private func handleConnectionEnded(generation: Int) {
        guard self.generation == generation else { return }
        tearDown()
        if authResolved {
            onDisconnected?()
        } else {
            authResolved = true
            onAuthResult?(.failure("Ulanib bo'lmadi (server yopiq yoki band)"))
        }
    }

    // MARK: - Frames

    private func send(_ opcode: WebSocketOpcode, _ payload: Data) {
        guard let connection else { return }
        let frame = WebSocketFrameEncoder.encode(
            opcode: opcode, payload: payload, maskingKey: WebSocketFrameEncoder.randomMaskingKey())
        connection.send(content: frame, completion: .contentProcessed { _ in })
    }

    private func receiveLoop(_ connection: NWConnection, generation: Int) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self, self.generation == generation else { return }
            if let data, !data.isEmpty {
                self.handleIncoming(data, generation: generation)
            }
            guard self.generation == generation else { return }
            if error != nil || isComplete {
                self.handleConnectionEnded(generation: generation)
                return
            }
            self.receiveLoop(connection, generation: generation)
        }
    }

    private func handleIncoming(_ data: Data, generation: Int) {
        let frames: [WebSocketFrame]
        do {
            frames = try decoder.feed(data)
        } catch {
            handleConnectionEnded(generation: generation)
            return
        }
        for frame in frames {
            guard self.generation == generation else { return }
            switch frame.opcode {
            case .binary:
                onFrame?(frame.payload)
                send(.text, (try? JSONEncoder().encode(FrameAckMessage())) ?? Data())
            case .text:
                handleText(frame.payload)
            case .ping:
                send(.pong, frame.payload)
            case .close:
                handleConnectionEnded(generation: generation)
                return
            case .pong, .continuation:
                break
            }
        }
    }

    private func handleText(_ data: Data) {
        guard let envelope = try? JSONDecoder().decode(TypeEnvelope.self, from: data) else { return }
        switch envelope.type {
        case "auth-ok":
            if let ok = try? JSONDecoder().decode(AuthOkMessage.self, from: data) {
                authResolved = true
                onAuthResult?(.success(width: ok.width, height: ok.height))
            }
        case "auth-fail":
            authResolved = true
            onAuthResult?(.failure("Parol noto'g'ri"))
        case "ping":
            if let ping = try? JSONDecoder().decode(PingMessage.self, from: data),
               let pong = try? JSONEncoder().encode(PongMessage(ts: ping.ts)) {
                send(.text, pong)
            }
        case "pong":
            if let pong = try? JSONDecoder().decode(PongMessage.self, from: data) {
                onPongTimestamp?(pong.ts)
            }
        default:
            break
        }
    }
}
