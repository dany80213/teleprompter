import CryptoKit
import Foundation
import Observation

/// Valori presi da Config.xcconfig, che resta fuori dal repository.
enum RelayConfig {
    static let server = "https://" + value("RelayHost")
    /// Permette solo a questa app di creare nuovi link sul servizio.
    static let appKey = value("RelayAppKey")
    static let isConfigured = !value("RelayHost").isEmpty

    private static func value(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}

/// Riceve da internet i testi inviati con il link o il codice QR.
/// I testi viaggiano cifrati: la chiave è solo nel link e su questo iPad.
@MainActor @Observable
final class RelayInbox {
    enum State { case connecting, ready, offline }

    struct Room: Codable, Equatable {
        let id: String
        let key: Data
        let secret: String
        let expires: Date

        var link: URL { URL(string: "\(RelayConfig.server)/\(id)#\(key.base64URL)")! }
    }

    private struct Message: Decodable {
        struct File: Decodable { let name: String; let data: Data }
        let doc: String
        let title: String
        let text: String
        let file: File?
    }

    private struct Delivery: Codable {
        let script: UUID
        let title: String
        let text: String
        let date: Date
    }

    private enum RelayError: Error { case expired, server }

    private(set) var state = State.connecting
    private(set) var current: Room?
    private(set) var lastReceived: UUID?
    /// Testi arrivati e non ancora aperti.
    var unread: Set<UUID> = []

    @ObservationIgnored private let library: ScriptLibrary
    @ObservationIgnored private var polling = false
    @ObservationIgnored private var rooms: [Room] { didSet { store(rooms, "relayRooms") } }
    @ObservationIgnored private var deliveries: [String: Delivery] { didSet { store(deliveries, "relayDeliveries") } }
    @ObservationIgnored private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    init(library: ScriptLibrary) {
        self.library = library
        rooms = Self.load("relayRooms") ?? []
        deliveries = (Self.load("relayDeliveries") ?? [:]).filter { $0.value.date > Date.now.addingTimeInterval(-172_800) }
    }

    // MARK: Link

    /// Riusa il link recente, altrimenti ne crea uno nuovo. Quelli vecchi restano attivi fino alla scadenza.
    func prepareLink() async {
        lastReceived = nil
        if let recent = rooms.last, recent.expires.timeIntervalSinceNow > 12 * 3600 {
            current = recent
            state = .connecting
            do {
                _ = try await call(recent, "PUT", "", create: true)
                state = .ready
                return
            } catch RelayError.expired {
                rooms.removeAll { $0 == recent }
            } catch {
                current = nil
                state = .offline
                return
            }
        }
        state = .connecting
        let draft = Room(id: Data.random(16).base64URL, key: Data.random(16), secret: Data.random(32).base64URL, expires: .now)
        do {
            struct Created: Decodable { let expires: Double }
            let data = try await call(draft, "PUT", "", create: true)
            let created = try JSONDecoder().decode(Created.self, from: data)
            let room = Room(id: draft.id, key: draft.key, secret: draft.secret,
                            expires: Date(timeIntervalSince1970: created.expires / 1000))
            rooms.append(room)
            current = room
            state = .ready
        } catch {
            current = nil
            state = .offline
        }
    }

    // MARK: Ricezione

    func poll() async {
        guard !polling else { return }
        polling = true
        defer { polling = false }
        for room in rooms {
            guard room.expires > .now else {
                rooms.removeAll { $0 == room }
                continue
            }
            do {
                struct List: Decodable { let ids: [String] }
                let list = try JSONDecoder().decode(List.self, from: await call(room, "GET", "/m"))
                for id in list.ids {
                    let sealed = try await call(room, "GET", "/m/\(id)")
                    guard let readable = accept(sealed, from: room) else { return }
                    _ = try await call(room, "DELETE", "/m/\(id)?result=\(readable ? "ok" : "unreadable")")
                }
            } catch RelayError.expired {
                rooms.removeAll { $0 == room }
            } catch {
                continue // Rete assente: si riprova al prossimo giro.
            }
        }
    }

    /// true se il testo è salvato, false se è illeggibile, nil se va riprovato più tardi.
    private func accept(_ sealed: Data, from room: Room) -> Bool? {
        guard let box = try? AES.GCM.SealedBox(combined: sealed),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: room.key), authenticating: Data(room.id.utf8)),
              let message = try? JSONDecoder().decode(Message.self, from: plain) else { return false }
        var text = message.text
        if let file = message.file {
            guard let extracted = try? TextExtractor.text(from: file.data, fileName: file.name) else { return false }
            text = extracted
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return deliver(doc: message.doc, title: message.title, text: text) ? true : nil
    }

    /// Un secondo invio dalla stessa pagina corregge il testo, a meno che tu non l'abbia già modificato qui.
    @discardableResult
    func deliver(doc: String, title: String, text: String) -> Bool {
        let id: UUID
        if let previous = deliveries[doc], let script = library.script(previous.script),
           script.text == previous.text, script.title == previous.title {
            id = previous.script
            library.update(id, title: title, text: text)
        } else {
            id = library.add(title: title, text: text)
        }
        guard library.saveNow() else { return false }
        deliveries[doc] = Delivery(script: id, title: title, text: text, date: .now)
        lastReceived = id
        unread.insert(id)
        return true
    }

    // MARK: Rete

    private func call(_ room: Room, _ method: String, _ path: String, create: Bool = false) async throws -> Data {
        guard RelayConfig.isConfigured else { throw RelayError.server }
        var request = URLRequest(url: URL(string: "\(RelayConfig.server)/api/\(room.id)\(path)")!)
        request.httpMethod = method
        request.setValue("Bearer \(room.secret)", forHTTPHeaderField: "Authorization")
        if create { request.setValue(RelayConfig.appKey, forHTTPHeaderField: "X-App-Key") }
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404, 403: throw RelayError.expired
        default: throw RelayError.server
        }
    }

    private func store(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

private extension Data {
    static func random(_ count: Int) -> Data {
        SymmetricKey(size: .init(bitCount: count * 8)).withUnsafeBytes { Data($0) }
    }

    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
