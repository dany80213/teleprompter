import Foundation
import Network
import Observation

/// Un piccolo sito servito dall'iPad sulla rete locale, acceso solo mentre la
/// schermata "Ricevi" è aperta. Chi inquadra il codice QR invia il testo dal browser.
@Observable
final class TextReceiver {
    struct Incoming: Decodable {
        let doc: String
        let title: String
        let text: String
    }

    private(set) var address: URL?
    private(set) var failed = false

    @ObservationIgnored var onReceive: ((Incoming) -> Void)?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Parte segreta dell'indirizzo: solo chi vede il codice può inviare.
    @ObservationIgnored private let token = String((0..<8).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })

    private static let maxBody = 25_000_000

    func start() {
        guard listener == nil else { return }
        failed = false
        do {
            let listener = try NWListener(using: .tcp)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready: self?.refreshAddress()
                case .failed:
                    self?.stop()
                    self?.failed = true
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] in self?.accept($0) }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            failed = true
            return
        }
        // Se cambia il Wi-Fi cambia anche l'indirizzo, quindi il codice.
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in self?.refreshAddress() }
        monitor.start(queue: .main)
        self.monitor = monitor
    }

    func stop() {
        listener?.cancel()
        listener = nil
        monitor?.cancel()
        monitor = nil
        connections.values.forEach { $0.cancel() }
        connections = [:]
        address = nil
    }

    private func refreshAddress() {
        guard let port = listener?.port?.rawValue, port != 0, let ip = Self.localIP() else {
            address = nil
            return
        }
        address = URL(string: "http://\(ip):\(port)/\(token)")
    }

    /// Wi-Fi (en0), altre reti via cavo, oppure l'hotspot creato dall'iPad (bridge).
    private static func localIP() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, ip: String)] = []
        for pointer in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let item = pointer?.pointee, let addr = item.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET), item.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            if !ip.hasPrefix("169.254") { found.append((String(cString: item.ifa_name), ip)) }
        }
        return (found.first { $0.name == "en0" }
            ?? found.first { $0.name.hasPrefix("en") }
            ?? found.first { $0.name.hasPrefix("bridge") })?.ip
    }

    // MARK: HTTP

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed: connection?.cancel()
            case .cancelled: self?.connections[id] = nil
            default: break
            }
        }
        connection.start(queue: .main)
        read(connection, buffer: Data())
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 18) { [weak self] data, _, done, error in
            guard let self else { return connection.cancel() }
            var buffer = buffer
            if let data { buffer.append(data) }

            if let split = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let length = head.dropFirst()
                    .first { $0.lowercased().hasPrefix("content-length:") }
                    .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                guard (0...Self.maxBody).contains(length) else {
                    return self.reply(connection, 413, error: "Il file è troppo grande.")
                }
                let body = buffer[split.upperBound...]
                if body.count >= length {
                    return self.handle(connection, requestLine: head[0], body: Data(body.prefix(length)))
                }
            } else if buffer.count > 32_768 {
                return connection.cancel()
            }
            if done || error != nil { return connection.cancel() }
            self.read(connection, buffer: buffer)
        }
    }

    private func handle(_ connection: NWConnection, requestLine: String, body: Data) {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, let url = URLComponents(string: String(parts[1])) else {
            return reply(connection, 400, error: "Richiesta non valida.")
        }
        switch (parts[0], url.path) {
        case ("GET", "/\(token)"):
            send(connection, 200, type: "text/html; charset=utf-8", body: Data(SenderPage.html.utf8))
        case ("POST", "/\(token)/file"):
            let name = url.queryItems?.first { $0.name == "name" }?.value ?? ""
            do {
                let text = try TextExtractor.text(from: body, fileName: name)
                reply(connection, 200, json: ["title": (name as NSString).deletingPathExtension, "text": text])
            } catch {
                reply(connection, 422, error: error.localizedDescription)
            }
        case ("POST", "/\(token)/text"):
            guard let incoming = try? JSONDecoder().decode(Incoming.self, from: body),
                  !incoming.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return reply(connection, 400, error: "Il testo è vuoto.")
            }
            onReceive?(incoming)
            reply(connection, 200, json: [:])
        default:
            reply(connection, 404, error: "Codice scaduto. Inquadra di nuovo il codice sull'iPad.")
        }
    }

    private func reply(_ connection: NWConnection, _ status: Int, error: String) {
        reply(connection, status, json: ["error": error])
    }

    private func reply(_ connection: NWConnection, _ status: Int, json: [String: String]) {
        send(connection, status, type: "application/json; charset=utf-8",
             body: (try? JSONEncoder().encode(json)) ?? Data("{}".utf8))
    }

    private func send(_ connection: NWConnection, _ status: Int, type: String, body: Data) {
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\n"
            + "Content-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
