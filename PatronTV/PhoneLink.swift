import CryptoKit
import Foundation
import Network
import Observation

enum PhoneMessage: Decodable {
    case password(email: String, password: String)
    case code(String)
    case session(sessionID: String, deviceID: String?)
    case retry

    private enum CodingKeys: String, CodingKey {
        case kind, email, password, code
        case sessionID = "session_id"
        case deviceID = "device_id"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        switch try values.decode(String.self, forKey: .kind) {
        case "password":
            self = .password(
                email: try values.decode(String.self, forKey: .email),
                password: try values.decode(String.self, forKey: .password)
            )
        case "code":
            self = .code(try values.decode(String.self, forKey: .code))
        case "session":
            self = .session(
                sessionID: try values.decode(String.self, forKey: .sessionID),
                deviceID: try values.decodeIfPresent(String.self, forKey: .deviceID)
            )
        case "retry":
            self = .retry
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: values, debugDescription: "Unknown message")
        }
    }
}

struct PhoneReply: Encodable {
    let state: String
    let message: String?
}

/// Serves the sign-in page to a phone on the same network, only while the sign-in screen is showing.
///
/// The QR code carries a random key after the "#", which a browser never sends over the network.
/// The page encrypts everything with it, so nobody else on the Wi-Fi can read what's typed.
@MainActor
@Observable
final class PhoneLink {
    /// What the QR code opens. Nil while there's no network.
    private(set) var url: URL?

    @ObservationIgnored var onMessage: ((PhoneMessage) async -> PhoneReply)?
    @ObservationIgnored private let key = SymmetricKey(size: .bits256)
    @ObservationIgnored private var seenBoxes = Set<Data>()
    @ObservationIgnored private var listener: NWListener?

    func start() {
        stop()
        listen(on: 8080)
    }

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        listener = nil
        url = nil
    }

    /// Leaves time for the last reply to reach the phone.
    func stopSoon() {
        Task {
            try? await Task.sleep(for: .seconds(5))
            stop()
        }
    }

    private func listen(on port: NWEndpoint.Port) {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters, on: port) else { return }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.listenerChanged(to: state, requestedPort: port) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                connection.start(queue: .main)
                self?.receive(on: connection, received: Data())
            }
        }
        self.listener = listener
        listener.start(queue: .main)
    }

    private func listenerChanged(to state: NWListener.State, requestedPort: NWEndpoint.Port) {
        switch state {
        case .ready:
            guard let port = listener?.port, let address = Self.localAddress() else { return }
            let secret = key.withUnsafeBytes { Data($0) }.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            url = URL(string: "http://\(address):\(port.rawValue)/#k=\(secret)")
            #if DEBUG
            if let path = ProcessInfo.processInfo.environment["PATRONTV_LINK_FILE"] {
                try? url?.absoluteString.write(toFile: path, atomically: true, encoding: .utf8)
            }
            #endif
        case .failed:
            stop()
            // Something else may be using the usual port.
            if requestedPort != .any { listen(on: .any) }
        default:
            break
        }
    }

    // MARK: - A very small web server

    private func receive(on connection: NWConnection, received: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let all = received + (data ?? Data())
                if let request = HTTPRequest(all) {
                    Task { await self.respond(to: request, on: connection) }
                } else if isComplete || error != nil || all.count > 32_768 {
                    connection.cancel()
                } else {
                    self.receive(on: connection, received: all)
                }
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) async {
        switch (request.method, request.path) {
        case ("GET", "/"):
            let page = Bundle.main.url(forResource: "PhonePage", withExtension: "html").flatMap { try? Data(contentsOf: $0) }
            send(page ?? Data(), status: page == nil ? "500 Internal Server Error" : "200 OK", type: "text/html; charset=utf-8", on: connection)
        case ("POST", "/submit"):
            guard let message = open(request.body), let onMessage else {
                return send(Data(), status: "403 Forbidden", type: "text/plain", on: connection)
            }
            let reply = await onMessage(message)
            send((try? JSONEncoder().encode(reply)) ?? Data(), status: "200 OK", type: "application/json", on: connection)
        default:
            send(Data(), status: "404 Not Found", type: "text/plain", on: connection)
        }
    }

    private func send(_ body: Data, status: String, type: String, on connection: NWConnection) {
        let head = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(type)",
            "Content-Length: \(body.count)",
            "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
            "Referrer-Policy: no-referrer",
            "Cache-Control: no-store",
            "Connection: close",
        ].joined(separator: "\r\n") + "\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// Decrypts a message, and refuses one that's been changed, replayed or made without the key.
    private func open(_ body: Data) -> PhoneMessage? {
        guard let box = Data(base64Encoded: body), !seenBoxes.contains(box),
              let sealed = try? ChaChaPoly.SealedBox(combined: box),
              let text = try? ChaChaPoly.open(sealed, using: key) else { return nil }
        seenBoxes.insert(box)
        return try? JSONDecoder().decode(PhoneMessage.self, from: text)
    }

    /// This Apple TV's address on the home network, over Wi-Fi or Ethernet.
    private static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  interface.ifa_flags & UInt32(IFF_RUNNING) != 0,
                  String(cString: interface.ifa_name).hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let text = host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            if !text.hasPrefix("169.254.") { return text }
        }
        return nil
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let body: Data

    /// Nil until the whole request has arrived.
    init?(_ data: Data) {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let length = lines.dropFirst()
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        let rest = data[headerEnd.upperBound...]
        guard length >= 0, rest.count >= length else { return nil }
        method = String(parts[0])
        path = String(parts[1].prefix { $0 != "?" })
        body = Data(rest.prefix(length))
    }
}
