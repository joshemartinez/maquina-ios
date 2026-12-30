import SwiftUI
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
        let profile: AgentProfile = try await client.request("bot_profile")
        XCTAssertEqual(profile.avatar?.id, "cat")
        XCTAssertEqual(profile.folders.first, #"D:\Proyectos\web"#)
        let catalog: LookCatalog = try await client.request("bot_looks")
        XCTAssertNotNil(catalog.groups.first?.looks.first.flatMap { Data(base64Encoded: $0.data) }.flatMap(UIImage.init(data:)))
        let folders: FolderPage = try await client.request("folders")
        XCTAssertEqual(folders.folders.first?.kind, "project")
        let layout: DeskLayout = try await client.request("terminals")
        XCTAssertTrue(layout.projects)
        XCTAssertEqual(layout.spaces.first?.icon, "globe")
        XCTAssertEqual(layout.ssh.first?.id, "dev")
        XCTAssertEqual(layout.wsl.first, "Ubuntu")
        XCTAssertEqual(layout.tab("t3")?.notePanes.first?.noteCount, 2)
        XCTAssertNil(layout.tab("t3")?.preferredPane)
    }

    func testAChangeSendsOnlyWhatChanged() throws {
        let json = { (change: ProfileChange) in String(decoding: try JSONEncoder().encode(change), as: UTF8.self) }
        XCTAssertTrue(try json(ProfileChange(id: "a", folders: [])).contains(#""folders":[]"#))
        XCTAssertFalse(try json(ProfileChange(id: "a", folders: [])).contains("avatar"))
        XCTAssertTrue(try json(ProfileChange(id: "a", avatar: BotLook.absent)).contains(#""id":"""#))
    }

    func testFolderNamesAndColours() {
        XCTAssertEqual(FolderName.of(#"D:\Proyectos\web"#), "web")
        XCTAssertEqual(FolderName.of("/home/ana/web/"), "web")
        XCTAssertEqual(FolderName.summary(["/a/web", "/a/docs"]), "web y 1 más")
        XCTAssertEqual(Color(hex: "#ec3f3f").hex, "#ec3f3f")
    }
}
