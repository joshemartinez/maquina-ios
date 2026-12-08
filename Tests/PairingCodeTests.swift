import XCTest
@testable import MaquinaMobile

final class PairingCodeTests: XCTestCase {
    private let key = String(repeating: "A", count: 43)

    private func link(host: String, port: Int = 47617) -> String {
        "maquina-mobile://pair?v=1&host=\(host)&port=\(port)&pin=\(key)&code=\(key)"
    }

    func testAcceptsPrivateAndVPNAddresses() throws {
        for host in ["192.168.1.3", "172.24.2.1", "10.0.0.8", "100.95.2.1"] {
            let code = try PairingCode(link(host: host))
            XCTAssertEqual(code.endpoint.pin.count, 32)
            XCTAssertEqual(try code.endpoint.url(path: "/v1/pair").absoluteString, "https://\(host):47617/v1/pair")
        }
    }

    func testRejectsUnexpectedEndpointsAndAmbiguousInvites() throws {
        for host in ["127.0.0.1", "8.8.8.8", "maquina.local", "100.2.3.4", "192.168.01.3"] {
            XCTAssertThrowsError(try PairingCode(link(host: host)))
        }
        XCTAssertThrowsError(try PairingCode(link(host: "10.1.1.1", port: 80)))
        XCTAssertThrowsError(try PairingCode(link(host: "10.1.1.1") + "&pin=" + key))
        XCTAssertThrowsError(try PairingCode(link(host: "10.1.1.1") + "#fragment"))
    }

    func testAppAllowsPinnedTrustOnlyOnSupportedNetworks() throws {
        let ats = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any])
        let networks = try XCTUnwrap(ats["NSExceptionDomains"] as? [String: [String: Bool]])
        XCTAssertEqual(Set(networks.keys), Set(["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10"]))
        XCTAssertTrue(networks.values.allSatisfy { $0["NSExceptionAllowsInsecureHTTPLoads"] == true })
        XCTAssertNil(ats["NSAllowsArbitraryLoads"])
    }
}
