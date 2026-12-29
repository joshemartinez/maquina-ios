import IrohLib
import XCTest
@testable import MaquinaMobile

final class PairingCodeTests: XCTestCase {
    private let peer = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
    private let code = String(repeating: "A", count: 43)

    private func link(relay: String? = "https://use1-1.relay.n0.iroh.link./", net: String? = nil) -> String {
        var url = URLComponents(string: "maquina-mobile://pair")!
        url.queryItems = [URLQueryItem(name: "v", value: "3"), URLQueryItem(name: "peer", value: peer)]
            + (relay.map { [URLQueryItem(name: "relay", value: $0)] } ?? []) + (net.map { [URLQueryItem(name: "net", value: $0)] } ?? [])
            + [URLQueryItem(name: "name", value: "PC+de+casa"), URLQueryItem(name: "code", value: code)]
        return url.string!
    }

    func testParsesTheCodeAndLooksForTheComputerOnTheInternet() throws {
        let invite = try PairingCode(link())
        XCTAssertEqual(invite.computer.id, peer)
        XCTAssertEqual(invite.code, code)
        XCTAssertEqual(invite.name, "PC de casa")
        XCTAssertFalse(invite.computer.offers(.privateNetwork))
        let address = try invite.computer.address(.direct)
        XCTAssertEqual(address.relayUrl(), invite.computer.relay)
        XCTAssertTrue(address.directAddresses().isEmpty)
        XCTAssertNil(try invite.computer.address(.direct, usingRelayHint: false).relayUrl())
    }

    func testThePrivateNetworkUsesOnlyItsAddress() throws {
        let computer = try PairingCode(link(net: "100.101.102.103:47618")).computer
        let address = try computer.address(.privateNetwork)
        XCTAssertNil(address.relayUrl())
        XCTAssertEqual(address.directAddresses(), ["100.101.102.103:47618"])
        XCTAssertFalse(try PairingCode(link(relay: nil, net: "100.101.102.103:47618")).computer.offers(.direct))
        for net in ["192.168.1.4:47618", "100.128.0.1:47618", "100.101.102.103:0", "100.101.102.103", "evil.example:80", "100.101.102.103:1:2"] {
            XCTAssertThrowsError(try PairingCode(link(net: net)))
        }
        XCTAssertThrowsError(try PairingCode(link(relay: nil)))
    }

    func testAMachineSurvivesBeingStored() throws {
        let computer = try PairingCode(link(net: "100.101.102.103:47618")).computer
        let machine = Machine(credential: Credential(computer: computer, token: code, identity: Data(count: 32), way: .privateNetwork), name: "Casa")
        XCTAssertEqual(try JSONDecoder().decode([Machine].self, from: JSONEncoder().encode([machine])), [machine])
    }

    func testRejectsUnexpectedRelaysAndAmbiguousInvites() {
        for relay in ["http://use1-1.relay.n0.iroh.link/", "https://127.0.0.1/", "https://evil.example/",
                      "https://use1-1.relay.n0.iroh.link@evil.example/", "https://use1-1.relay.n0.iroh.link:2000/"] {
            XCTAssertThrowsError(try PairingCode(link(relay: relay)))
        }
        XCTAssertThrowsError(try PairingCode(link() + "&code=" + code))
        XCTAssertThrowsError(try PairingCode(link() + "#fragment"))
    }

    func testRecognizesOldCodesAndTellsUserToUpdate() {
        let old = "maquina-mobile://pair?v=1&host=192.168.1.5&port=47617&pin=\(code)&code=\(code)"
        XCTAssertTrue(PairingCode.recognizes(old))
        XCTAssertThrowsError(try PairingCode(old)) { error in
            guard case ConnectionError.legacyCode = error else { return XCTFail("Expected legacy code error") }
        }
    }

    func testChatThroughPublicRelayFromAnotherNetwork() async throws {
        guard let ticket = ProcessInfo.processInfo.environment["MAQUINA_RELAY_PROBE"], !ticket.isEmpty else {
            throw XCTSkip("Requires the isolated desktop relay test fixture")
        }
        let invite = try PairingCode(ticket)
        let pending = MobileClient(Credential(computer: invite.computer, token: invite.code, identity: SecretKey.generate().toBytes(), way: .direct))
        let reply: PairReply = try await pending.request("pair", body: PairRequest(name: "Relay smoke test"))
        let client = pending.paired(with: reply.token)
        let list: ProbeBots = try await client.request("bots")
        let bot = try XCTUnwrap(list.bots.first)
        XCTAssertEqual(bot.name, "Bot de prueba remota")
        let _: Acknowledgement = try await client.request("send", body: ProbeMessage(agent: bot.id))
        let lane = ProbeLane(agent: bot.id)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(10))
        var approved = false
        while clock.now < deadline {
            let chat: ProbeChat = try await client.request("chat", body: lane)
            if let question = chat.requests.first, !approved {
                let _: Acknowledgement = try await client.request("answer", body: ProbeAnswer(id: question.id))
                approved = true
            }
            if chat.messages.contains(where: { $0.text == "Permiso aceptado: true" }) { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        let board: Board = try await client.request("bots")
        XCTAssertEqual(board.bots.first?.last?.text, "Permiso aceptado: true")
        let page: AgentPage = try await client.request("chat", body: lane)
        XCTAssertEqual(page.messages.last?.work?.steps, ["Read: example.txt"])
        let _: Pulse = try await client.request("pulse", body: PulseRequest(session: nil, since: 0, wait: false))
        let profile: AgentProfile = try await client.request("bot_profile", body: AgentRequest(agent: bot.id))
        XCTAssertEqual(profile.name, "Bot de prueba remota")
        let chat: ProbeChat = try await client.request("chat", body: lane)
        XCTAssertTrue(chat.messages.contains(where: { $0.text == "Permiso aceptado: true" }))
        // The PC's terminal from another network: its tabs, the recent output of a shell and typing into it.
        let desk: DeskLayout = try await client.request("terminals")
        let shell = try XCTUnwrap(desk.tabs.first?.preferredPane)
        XCTAssertEqual(shell.shell, "running")
        let first: ProbeChunk = try await client.request("terminal_read", body: ProbeRead(id: shell.id))
        XCTAssertTrue(first.reset)
        XCTAssertGreaterThan(first.cols, 0)
        let _: Acknowledgement = try await client.request("terminal_input", body: ProbeInput(id: shell.id))
        // A shell without a coding agent has no conversation: the phone shows it as a terminal.
        let conversation: ProbeConversation = try await client.request("terminal_chat", body: ProbeRead(id: shell.id))
        XCTAssertFalse(conversation.supported)
        let _: Acknowledgement = try await client.request("unpair", body: EmptyRequest())
        do {
            let _: ProbeBots = try await client.request("bots")
            XCTFail("A revoked device still has access")
        } catch ConnectionError.unauthorized {}
    }
}

private struct ProbeBots: Decodable, Sendable {
    struct Bot: Decodable, Sendable { let id: String; let name: String }
    let bots: [Bot]
}
private struct ProbeMessage: Encodable, Sendable {
    let agent: String
    let thread = ""
    let text = "Hola desde el simulador en otra red"
    let requestId = UUID()
}
private struct ProbeLane: Encodable, Sendable { let agent: String; let thread = "" }
private struct ProbeAnswer: Encodable, Sendable { let id: String; let allow = true }
private struct ProbeChat: Decodable, Sendable {
    struct Question: Decodable, Sendable { let id: String }
    struct Message: Decodable, Sendable { let text: String }
    let requests: [Question]
    let messages: [Message]
}
private struct ProbeRead: Encodable, Sendable { let id: String; let wait = false }
private struct ProbeInput: Encodable, Sendable { let id: String; let data = "ls\r" }
private struct ProbeChunk: Decodable, Sendable { let reset: Bool; let cols: Int; let end: UInt64 }
private struct ProbeConversation: Decodable, Sendable { let supported: Bool }
