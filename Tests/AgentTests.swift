import XCTest
@testable import MaquinaMobile

final class AgentTests: XCTestCase {
    func testStepsAreReadAsANameAndADetail() {
        let step = WorkStep("Read: src/main.rs")
        XCTAssertEqual([step.name, step.detail, step.symbol], ["Read", "src/main.rs", "doc.text"])
        XCTAssertEqual(WorkStep("shell: npm run build").symbol, "terminal")
        XCTAssertEqual(WorkStep("Pensando en ello").detail, "")
    }

    func testPlansReadNaturallyAndKeepTheirShape() throws {
        XCTAssertEqual(Plan(kind: "daily", time: "07:00", days: [0, 1, 2, 3, 4]).label, "De lunes a viernes a las 07:00")
        XCTAssertEqual(Plan(kind: "interval", minutes: 120).label, "Cada 2 horas")
        XCTAssertEqual(Plan(kind: "daily", time: "09:30", days: [5, 0]).label, "Lun, sáb a las 09:30")
        let once = try JSONEncoder().encode(Plan(kind: "once", at: 1_767_225_600_000))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: once) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["kind", "at"])
        XCTAssertTrue(String(decoding: once, as: UTF8.self).contains("1767225600000"))
    }

    @MainActor
    func testSpokenAnswersLeaveOutCodeAndMarks() {
        let spoken = LiveVoice.spoken("# Hola\n\nEsto es **importante**.\n\n```swift\nlet x = 1\n```")
        XCTAssertTrue(spoken.contains("Esto es importante"))
        XCTAssertFalse(spoken.contains("let x"))
        XCTAssertFalse(spoken.contains("*"))
    }

    func testDurations() {
        XCTAssertEqual(When.duration(18_400), "18 s")
        XCTAssertEqual(When.duration(120_000), "2 min")
        XCTAssertEqual(When.duration(3_720_000), "1 h 2 min")
    }

    func testDemoAnswersMatchTheScreens() async throws {
        let machine = try XCTUnwrap(Demo.machines.first)
        let client = MobileClient(credential: machine.credential, transport: DemoWire())
        let board: Board = try await client.request("bots")
        XCTAssertEqual(board.bots.count, 3)
        let page: AgentPage = try await client.request("chat")
        XCTAssertEqual(page.messages.count, 3)
        let _: AgentProfile = try await client.request("bot_profile")
    }
}
