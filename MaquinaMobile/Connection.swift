import Foundation
import IrohLib
import Security

/// How the iPhone reaches the computer. Both ways are encrypted end to end between the same two keys.
enum ConnectionWay: String, Codable, Sendable, CaseIterable {
    /// Over the internet: straight between both devices when their networks allow it, otherwise through a relay that
    /// only passes encrypted packets along.
    case direct
    /// Only inside the user's own Tailscale network.
    case privateNetwork

    var title: String {
        switch self {
        case .direct: "Conexión directa"
        case .privateNetwork: "Mi red de Tailscale"
        }
    }
}

struct PairingCode: Sendable, Equatable {
    let computer: RemoteComputer
    let name: String
    let code: String

    static func recognizes(_ text: String) -> Bool {
        let url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
        return url?.scheme == "maquina-mobile" && url?.host == "pair"
    }

    init(_ text: String) throws {
        guard let link = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              link.scheme == "maquina-mobile", link.host == "pair", link.path.isEmpty,
              link.user == nil, link.password == nil, link.port == nil, link.fragment == nil,
              let items = link.percentEncodedQueryItems, Set(items.map(\.name)).count == items.count else {
            throw ConnectionError.invalidCode
        }
        // the PC writes spaces as «+», like web forms do
        let fields = Dictionary(uniqueKeysWithValues: items.map {
            ($0.name, ($0.value ?? "").replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "")
        })
        if ["1", "2"].contains(fields["v"]) { throw ConnectionError.legacyCode }
        guard fields["v"] == "3", let id = fields["peer"], let code = fields["code"], Self.isToken(code),
              Set(fields.keys).isSubset(of: ["v", "peer", "relay", "net", "name", "code"]) else { throw ConnectionError.invalidCode }
        computer = try RemoteComputer(id: id, relay: fields["relay"], net: fields["net"])
        let cleaned = String((fields["name"] ?? "").filter { !$0.isNewline }.prefix(40)).trimmingCharacters(in: .whitespaces)
        name = cleaned.isEmpty ? "Computadora" : cleaned
        self.code = code
    }

    static func isToken(_ value: String) -> Bool {
        value.utf8.count == 43 && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }
}

struct RemoteComputer: Codable, Sendable, Equatable {
    let id: String
    /// Where to look for it on the internet
    let relay: String?
    /// Its address in the user's Tailscale network
    let net: String?

    init(id: String, relay: String?, net: String?) throws {
        guard id.utf8.count == 64, id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              (try? EndpointId.fromString(s: id)) != nil, relay != nil || net != nil else { throw ConnectionError.invalidCode }
        self.id = id
        self.relay = try relay.map(Self.checkedRelay)
        self.net = try net.map(Self.checkedNet)
    }

    /// Only the relays of the link service, so a forged code cannot send the phone somewhere else.
    private static func checkedRelay(_ relay: String) throws -> String {
        guard let url = URLComponents(string: relay), url.scheme == "https", let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil else { throw ConnectionError.invalidCode }
        let suffix = ".relay.n0.iroh.link"
        let domain = host.hasSuffix(".") ? String(host.dropLast()) : host
        let label = domain.dropLast(suffix.count)
        guard domain.hasSuffix(suffix), (1...63).contains(label.utf8.count), label.first != "-", label.last != "-",
              label.utf8.allSatisfy({ (48...57).contains($0) || (97...122).contains($0) || $0 == 45 }) else { throw ConnectionError.invalidCode }
        return "https://\(host)/"
    }

    /// Only an address of a Tailscale network (100.64.0.0/10) with its port.
    private static func checkedNet(_ net: String) throws -> String {
        let halves = net.split(separator: ":", omittingEmptySubsequences: false)
        let bytes = (halves.first ?? "").split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard halves.count == 2, let port = UInt16(halves[1]), port > 0, bytes.count == 4, !bytes.contains(nil),
              bytes[0] == 100, let second = bytes[1], (64...127).contains(second) else { throw ConnectionError.invalidCode }
        return "\(bytes.compactMap { $0.map(String.init) }.joined(separator: ".")):\(port)"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(String.self, forKey: .id), relay: values.decodeIfPresent(String.self, forKey: .relay),
                      net: values.decodeIfPresent(String.self, forKey: .net))
    }

    func offers(_ way: ConnectionWay) -> Bool { way == .direct ? relay != nil : net != nil }

    func address(_ way: ConnectionWay, usingRelayHint: Bool = true) throws -> EndpointAddr {
        let peer = try EndpointId.fromString(s: id)
        switch way {
        case .direct: return EndpointAddr(id: peer, relayUrl: usingRelayHint ? relay : nil, addresses: [])
        case .privateNetwork:
            guard let net else { throw ConnectionError.noPrivateNetwork }
            return EndpointAddr(id: peer, relayUrl: nil, addresses: [net])
        }
    }
}

struct Credential: Codable, Sendable, Equatable {
    let computer: RemoteComputer
    let token: String
    let identity: Data
    var way: ConnectionWay
}

/// A paired computer.
struct Machine: Codable, Sendable, Identifiable, Equatable {
    var credential: Credential
    var name: String
    /// Off: it stays paired, but the app does not connect to it.
    var enabled = true
    var id: String { credential.computer.id }
}

/// The paired computers, in the keychain of this iPhone only (never in backups or iCloud).
enum Vault {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.maquina.mobile", kSecAttrAccount as String: "machines",
    ]

    static func read() -> [Machine] {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return [] }
        let machines = (try? JSONDecoder().decode([Machine].self, from: data)) ?? []
        return machines.filter { $0.credential.identity.count == 32 && PairingCode.isToken($0.credential.token) }
    }

    static func save(_ machines: [Machine]) throws {
        let attributes = [kSecValueData as String: try JSONEncoder().encode(machines),
                          kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            guard SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw ConnectionError.keychain }
        } else if status != errSecSuccess {
            throw ConnectionError.keychain
        }
    }

    /// The keychain outlives a deleted app: a new installation starts without the computers of the old one.
    static func startFreshIfNewInstallation(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: "installed.2") else { return }
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.maquina.mobile"] as CFDictionary)
        defaults.set(true, forKey: "installed.2")
    }
}

enum ConnectionError: LocalizedError {
    case invalidCode, legacyCode, noPrivateNetwork, privateUnreachable, keychain, invalidReply, unauthorized, unreachable, timeout, server(String, status: Int)

    /// The PC answered that it does not know this request: its Maquina is older than the app.
    var isOutdatedComputer: Bool {
        if case .server(_, 400) = self { return true }
        return false
    }

    var isNotFound: Bool {
        if case .server(_, 404) = self { return true }
        return false
    }

    /// Nothing says whether the computer got the request.
    var isLostConnection: Bool {
        switch self {
        case .unreachable, .privateUnreachable, .timeout: true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidCode: "El código de emparejamiento de Maquina no es válido."
        case .noPrivateNetwork: "Esa computadora no tiene Tailscale activo. Ábrelo en ella y genera otro código, o usa la conexión directa."
        case .privateUnreachable: "No encuentro la computadora en tu red de Tailscale. Comprueba que Tailscale esté conectado en los dos equipos y que Maquina siga abierta."
        case .legacyCode: "Este QR es de una versión anterior. Actualiza Maquina en la PC y genera un código nuevo."
        case .keychain: "No se pudo actualizar la conexión guardada en el llavero."
        case .invalidReply: "Maquina devolvió una respuesta que la app no reconoce."
        case .unauthorized: "El código caducó o el dispositivo fue desvinculado. Genera otro QR en Maquina."
        case .unreachable: "No encuentro la computadora. Comprueba que esté encendida, con internet y con Maquina abierta."
        case .timeout: "Maquina tardó demasiado en responder. Vuelve a intentarlo."
        case .server(let message, _): message
        }
    }
}

/// What carries a request to the computer (the network, or canned answers in previews).
protocol Wire: Sendable {
    func exchange(_ request: Data) async throws -> Data
    func reset() async
    func path() async -> LinkPath?
}

struct LinkPath: Sendable, Equatable {
    let isDirect: Bool
    let milliseconds: Int
}

final class MobileClient: Sendable {
    let credential: Credential
    private let transport: any Wire

    init(_ credential: Credential) {
        self.credential = credential
        transport = PeerTransport(computer: credential.computer, identity: credential.identity, way: credential.way)
    }

    init(credential: Credential, transport: any Wire) {
        self.credential = credential
        self.transport = transport
    }

    func paired(with token: String) -> MobileClient {
        MobileClient(credential: Credential(computer: credential.computer, token: token, identity: credential.identity, way: credential.way),
                     transport: transport)
    }

    func request<Result: Decodable & Sendable>(_ action: String, body: (any Encodable & Sendable)? = nil, within limit: Duration = .seconds(28)) async throws -> Result {
        let request = try JSONEncoder().encode(MobileRequest(action: action, token: credential.token, body: body))
        let response: Data
        do {
            response = try await withDeadline(limit) { try await self.transport.exchange(request) }
        } catch ConnectionError.timeout {
            // a connection that stopped answering (another network, a sleeping computer) is not used again
            await transport.reset()
            throw ConnectionError.timeout
        }
        do {
            return try JSONDecoder().decode(MobileReply<Result>.self, from: response).value
        } catch let error as ConnectionError {
            throw error
        } catch {
            throw ConnectionError.invalidReply
        }
    }

    /// Forgets the open connection; the next request makes a new one.
    func reconnect() async { await transport.reset() }

    func path() async -> LinkPath? { await transport.path() }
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

private actor PeerTransport: Wire {
    private static let alpn = Data("maquina/mobile/2".utf8)
    private let computer: RemoteComputer
    private let identity: Data
    private let way: ConnectionWay
    private var endpoint: Endpoint?
    private var connection: Connection?
    private var connecting: Task<Connection, Error>?

    init(computer: RemoteComputer, identity: Data, way: ConnectionWay) {
        self.computer = computer
        self.way = way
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
                local = try await Endpoint.bind(options: way == .direct
                    ? EndpointOptions(secretKey: identity)
                    // no relays and no public directory: packets only go to the computer's private address
                    : EndpointOptions(preset: presetMinimal(), secretKey: identity, relayMode: RelayMode.disabled()))
                endpoint = local
            }
            let hinted = try computer.address(way)
            if way == .privateNetwork {
                return try await withDeadline(.seconds(10)) { try await local.connect(addr: hinted, alpn: Self.alpn) }
            }
            do {
                return try await withDeadline(.seconds(8)) { try await local.connect(addr: hinted, alpn: Self.alpn) }
            } catch {
                try Task.checkCancellation()
                // Public discovery can locate a PC that has moved to another relay since pairing.
                let discovered = try computer.address(way, usingRelayHint: false)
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
            if case ConnectionError.noPrivateNetwork = error { throw error }
            throw way == .direct ? ConnectionError.unreachable : ConnectionError.privateUnreachable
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

    /// Sockets do not survive long in the background: start over instead of waiting for them to fail.
    func reset() async {
        connecting?.cancel()
        connecting = nil
        try? connection?.close(errorCode: 0, reason: Data())
        connection = nil
        let old = endpoint
        endpoint = nil
        try? await old?.close()
    }

    func path() -> LinkPath? {
        guard let connection, connection.closeReason() == nil, let path = connection.paths().first(where: \.isSelected) else { return nil }
        return LinkPath(isDirect: path.isIp, milliseconds: Int(path.rttMs))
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
