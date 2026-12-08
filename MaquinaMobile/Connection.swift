import CryptoKit
import Foundation
import Security

struct PairingCode {
    let endpoint: Endpoint
    let code: String

    init(_ text: String) throws {
        guard let link = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              link.scheme == "maquina-mobile", link.host == "pair", link.path.isEmpty,
              link.user == nil, link.password == nil, link.port == nil, link.fragment == nil,
              let items = link.queryItems, items.count == 5, Set(items.map(\.name)).count == 5 else {
            throw ConnectionError.invalidCode
        }
        let fields = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        guard fields["v"] == "1", let host = fields["host"], let port = fields["port"].flatMap(Int.init),
              let pin = fields["pin"].flatMap(Self.secretData), let code = fields["code"], Self.secretData(code) != nil else {
            throw ConnectionError.invalidCode
        }
        endpoint = try Endpoint(host: host, port: port, pin: pin)
        self.code = code
    }

    static func secretData(_ value: String) -> Data? {
        guard value.utf8.count == 43, value.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) else { return nil }
        return Data(base64Encoded: value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "=")
    }
}

struct Endpoint: Codable, Sendable {
    let host: String
    let port: Int
    let pin: Data

    init(host: String, port: Int, pin: Data) throws {
        let segments = host.split(separator: ".", omittingEmptySubsequences: false)
        let ip = segments.compactMap { segment in
            UInt8(segment).flatMap { String($0) == segment ? $0 : nil }
        }
        guard ip.count == 4, segments.count == 4, (1024...65535).contains(port), pin.count == 32,
              ip[0] == 10 || (ip[0] == 172 && (16...31).contains(ip[1])) || (ip[0] == 192 && ip[1] == 168) ||
              (ip[0] == 100 && (64...127).contains(ip[1])) else { throw ConnectionError.invalidCode }
        self.host = host
        self.port = port
        self.pin = pin
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(host: values.decode(String.self, forKey: .host), port: values.decode(Int.self, forKey: .port),
                      pin: values.decode(Data.self, forKey: .pin))
    }

    func url(path: String) throws -> URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.port = port
        parts.path = path
        guard let url = parts.url else { throw ConnectionError.invalidCode }
        return url
    }
}

struct Credential: Codable, Sendable {
    let endpoint: Endpoint
    let token: String

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "dev.maquina.mobile",
         kSecAttrAccount as String: "paired-computer"]
    }

    static func read() -> Credential? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: data)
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
    case invalidCode, keychain, invalidReply, unauthorized, server(String)

    var errorDescription: String? {
        switch self {
        case .invalidCode: "El código de emparejamiento de Maquina no es válido."
        case .keychain: "No se pudo actualizar la conexión guardada en el llavero."
        case .invalidReply: "Maquina devolvió una respuesta que la app no reconoce."
        case .unauthorized: "El código caducó o el dispositivo fue desvinculado. Genera otro QR en Maquina."
        case .server(let message): message
        }
    }
}

private final class PinnedConnection: NSObject, URLSessionTaskDelegate, Sendable {
    let endpoint: Endpoint

    init(_ endpoint: Endpoint) { self.endpoint = endpoint }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host == endpoint.host, space.port == endpoint.port,
              let trust = space.serverTrust, let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first, Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data)) == endpoint.pin else {
            return (.cancelAuthenticationChallenge, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

final class MobileClient: Sendable {
    let credential: Credential
    private let session: URLSession

    init(_ credential: Credential) {
        self.credential = credential
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        session = URLSession(configuration: config, delegate: PinnedConnection(credential.endpoint), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func request<Result: Decodable & Sendable>(_ path: String, body: (any Encodable & Sendable)? = nil) async throws -> Result {
        var request = URLRequest(url: try credential.endpoint.url(path: "/v1/" + path), cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("Bearer \(credential.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ConnectionError.invalidReply }
        if response.statusCode == 401 { throw ConnectionError.unauthorized }
        guard response.statusCode == 200 else {
            let error = try? JSONDecoder().decode(ServerError.self, from: data)
            throw ConnectionError.server(error?.error ?? "Maquina devolvió el error \(response.statusCode).")
        }
        return try JSONDecoder().decode(Result.self, from: data)
    }
}

private struct ServerError: Decodable { let error: String }
