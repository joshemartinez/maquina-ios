import Foundation
import IrohLib
import Security

struct PairingCode {
    let computer: RemoteComputer
    let code: String

    static func recognizes(_ text: String) -> Bool {
        let url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
        return url?.scheme == "maquina-mobile" && url?.host == "pair"
    }

    init(_ text: String) throws {
        guard let link = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              link.scheme == "maquina-mobile", link.host == "pair", link.path.isEmpty,
              link.user == nil, link.password == nil, link.port == nil, link.fragment == nil,
              let items = link.queryItems, Set(items.map(\.name)).count == items.count else {
            throw ConnectionError.invalidCode
        }
        let fields = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        if fields["v"] == "1" { throw ConnectionError.legacyCode }
        guard fields.count == 4, fields["v"] == "2", let id = fields["peer"], let relay = fields["relay"],
              let code = fields["code"], Self.isToken(code) else { throw ConnectionError.invalidCode }
        computer = try RemoteComputer(id: id, relay: relay)
        self.code = code
    }

    static func isToken(_ value: String) -> Bool {
        value.utf8.count == 43 && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
}

struct RemoteComputer: Codable, Sendable {
    let id: String
    let relay: String

    init(id: String, relay: String) throws {
        guard id.utf8.count == 64, id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              (try? EndpointId.fromString(s: id)) != nil,
              let url = URLComponents(string: relay), url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil else {
            throw ConnectionError.invalidCode
        }
        let suffix = ".relay.n0.iroh.link"
        let domain = host.hasSuffix(".") ? String(host.dropLast()) : host
        let label = domain.dropLast(suffix.count)
        guard domain.hasSuffix(suffix), (1...63).contains(label.utf8.count), label.first != "-", label.last != "-",
              label.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || $0 == 45 }) else {
            throw ConnectionError.invalidCode
        }
        self.id = id
        self.relay = "https://\(host)/"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(String.self, forKey: .id), relay: values.decode(String.self, forKey: .relay))
    }

    func address(usingRelayHint: Bool) throws -> EndpointAddr {
        EndpointAddr(id: try EndpointId.fromString(s: id), relayUrl: usingRelayHint ? relay : nil, addresses: [])
    }
}

struct Credential: Codable, Sendable {
    let computer: RemoteComputer
    let token: String
    let identity: Data

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.maquina.mobile",
         kSecAttrAccount as String: "paired-computer"]
    }

    static func read() -> Credential? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let value = try? JSONDecoder().decode(Credential.self, from: data),
              value.identity.count == 32, PairingCode.isToken(value.token) else { return nil }
        return value
    }

    func save() throws {
        let data = try JSONEncoder().encode(self)
        let attributes = [kSecValueData as String: data,
                          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String: Any]
        let status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = Self.query.merging(attributes) { _, new in new }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ConnectionError.keychain }
        } else if status != errSecSuccess {
            throw ConnectionError.keychain
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ConnectionError.keychain }
    }
}

enum ConnectionError: LocalizedError {
    case invalidCode, legacyCode, keychain, invalidReply, unauthorized, unreachable, timeout, server(String, status: Int)

    /// The PC answered that it does not know this request: its Maquina is older than the app.
    var isOutdatedComputer: Bool {
        if case .server(_, 400) = self { return true }
        return false
    }

    var isNotFound: Bool {
        if case .server(_, 404) = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .invalidCode: "El código de emparejamiento de Maquina no es válido."
        case .legacyCode: "Este QR es de una versión anterior. Actualiza Maquina en la PC y genera un código nuevo."
        case .keychain: "No se pudo actualizar la conexión guardada en el llavero."
        case .invalidReply: "Maquina devolvió una respuesta que la app no reconoce."
        case .unauthorized: "El código caducó o el dispositivo fue desvinculado. Genera otro QR en Maquina."
        case .unreachable: "No se pudo alcanzar la PC por internet. Comprueba que Maquina esté abierta y que la conexión móvil esté en línea."
        case .timeout: "Maquina tardó demasiado en responder. Vuelve a intentarlo."
        case .server(let message, _): message
        }
    }
}

final class MobileClient: Sendable {
    let credential: Credential
    private let transport: PeerTransport

    init(_ credential: Credential) {
        self.credential = credential
        transport = PeerTransport(computer: credential.computer, identity: credential.identity)
    }

    private init(credential: Credential, transport: PeerTransport) {
        self.credential = credential
        self.transport = transport
    }

    func paired(with token: String) -> MobileClient {
        MobileClient(credential: Credential(computer: credential.computer, token: token, identity: credential.identity),
                     transport: transport)
    }

    func request<Result: Decodable & Sendable>(_ action: String, body: (any Encodable & Sendable)? = nil) async throws -> Result {
        let request = try JSONEncoder().encode(MobileRequest(action: action, token: credential.token, body: body))
        let response = try await withDeadline(.seconds(28)) { try await self.transport.exchange(request) }
        do {
            return try JSONDecoder().decode(MobileReply<Result>.self, from: response).value
        } catch let error as ConnectionError {
            throw error
        } catch {
            throw ConnectionError.invalidReply
        }
    }
}

private struct MobileRequest: Encodable {
    let action: String
    let token: String
    let body: (any Encodable & Sendable)?

    private enum CodingKeys: String, CodingKey { case action, token, body }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(action, forKey: .action)
        try values.encode(token, forKey: .token)
        if let body { try values.encode(body, forKey: .body) }
    }
}

private struct MobileReply<Value: Decodable>: Decodable {
    let value: Value

    private enum CodingKeys: String, CodingKey { case status, body }
    private struct ErrorBody: Decodable { let error: String }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let status = try fields.decode(Int.self, forKey: .status)
        if status == 401 { throw ConnectionError.unauthorized }
        guard status == 200 else {
            let details = try? fields.decode(ErrorBody.self, forKey: .body)
            throw ConnectionError.server(details?.error ?? "Maquina devolvió el error \(status).", status: status)
        }
        value = try fields.decode(Value.self, forKey: .body)
    }
}

private actor PeerTransport {
    private static let alpn = Data("maquina/mobile/2".utf8)
    private let computer: RemoteComputer
    private let identity: Data
    private var endpoint: Endpoint?
    private var connection: Connection?
    private var connecting: Task<Connection, Error>?

    init(computer: RemoteComputer, identity: Data) {
        self.computer = computer
        self.identity = identity
    }

    private func liveConnection() async throws -> Connection {
        if let connection, connection.closeReason() == nil { return connection }
        if let connecting { return try await connecting.value }
        let task = Task {
            let local: Endpoint
            if let endpoint {
                local = endpoint
            } else {
                local = try await Endpoint.bind(options: EndpointOptions(secretKey: identity))
                endpoint = local
            }
            let hinted = try computer.address(usingRelayHint: true)
            do {
                return try await withDeadline(.seconds(8)) { try await local.connect(addr: hinted, alpn: Self.alpn) }
            } catch {
                try Task.checkCancellation()
                // Public discovery can locate a PC that has moved to another relay since pairing.
                let discovered = try computer.address(usingRelayHint: false)
                return try await withDeadline(.seconds(12)) { try await local.connect(addr: discovered, alpn: Self.alpn) }
            }
        }
        connecting = task
        defer { connecting = nil }
        let newConnection = try await task.value
        connection = newConnection
        return newConnection
    }

    func exchange(_ request: Data) async throws -> Data {
        let live: Connection
        do { live = try await liveConnection() } catch {
            try Task.checkCancellation()
            throw ConnectionError.unreachable
        }
        do {
            let stream = try await live.openBi()
            let send = stream.send()
            let receive = stream.recv()
            try await send.writeAll(buf: request)
            try await send.finish()
            return try await receive.readToEnd(sizeLimit: 8 * 1024 * 1024)
        } catch {
            if connection === live && live.closeReason() != nil { connection = nil }
            try Task.checkCancellation()
            throw ConnectionError.unreachable
        }
    }
}

private func withDeadline<Value: Sendable>(_ duration: Duration, _ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
    try await withThrowingTaskGroup(of: Value.self) { tasks in
        tasks.addTask(operation: operation)
        tasks.addTask {
            try await Task.sleep(for: duration)
            throw ConnectionError.timeout
        }
        defer { tasks.cancelAll() }
        guard let result = try await tasks.next() else { throw ConnectionError.timeout }
        return result
    }
}
