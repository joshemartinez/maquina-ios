import SwiftTerm
import XCTest
@testable import MaquinaMobile

@MainActor
final class TerminalScreenTests: XCTestCase {
    private func layOut(_ host: TerminalHostView) {
        host.setNeedsLayout()
        host.layoutIfNeeded()
        host.terminal.setNeedsLayout()
        host.terminal.layoutIfNeeded()
    }

    func testShowsThePcGridExactlyOnThePhone() {
        let host = TerminalHostView()
        host.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        for grid in [GridSize(cols: 48, rows: 40), GridSize(cols: 80, rows: 24)] {
            host.grid = grid
            layOut(host)
            let terminal = host.terminal.getTerminal()
            XCTAssertEqual(terminal.cols, grid.cols, "columns for \(grid)")
            XCTAssertEqual(terminal.rows, grid.rows, "rows for \(grid)")
            XCTAssertLessThanOrEqual(host.terminal.frame.maxX, 390.5)
            XCTAssertLessThanOrEqual(host.terminal.frame.maxY, 640.5)
        }
    }

    func testWideShellsKeepTheirSizeAndScrollSideways() {
        let host = TerminalHostView()
        host.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        for grid in [GridSize(cols: 120, rows: 30), GridSize(cols: 160, rows: 50)] {
            host.grid = grid
            layOut(host)
            let terminal = host.terminal.getTerminal()
            XCTAssertEqual(terminal.cols, grid.cols, "columns for \(grid)")
            XCTAssertEqual(terminal.rows, grid.rows, "rows for \(grid)")
            XCTAssertEqual(host.terminal.font.pointSize, TerminalHostView.minimumFont, accuracy: 0.01)
            XCTAssertGreaterThan(host.terminal.frame.width, 390)
        }
    }

    func testTheShellFillsThePhoneWithAndWithoutTheKeyboard() throws {
        let host = TerminalHostView()
        host.fits = true
        var asked: [GridSize] = []
        host.onRoom = { asked.append($0) }
        host.grid = GridSize(cols: 120, rows: 30)
        for height in [640.0, 300.0, 640.0] {
            host.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            layOut(host)
            let room = try XCTUnwrap(host.room)
            XCTAssertEqual(asked.last, room)
            // the PC gives the shell that size
            host.grid = room
            layOut(host)
            let terminal = host.terminal.getTerminal()
            XCTAssertEqual(terminal.cols, room.cols)
            XCTAssertEqual(terminal.rows, room.rows)
            XCTAssertEqual(host.terminal.font.pointSize, 12, accuracy: 0.01)
            let cell = host.cell(at: 12)
            XCTAssertGreaterThan(host.terminal.frame.width, 390 - cell.width - 1)
            XCTAssertGreaterThan(host.terminal.frame.maxY, height - cell.height - 1)
            XCTAssertLessThanOrEqual(host.terminal.frame.maxY, height + 1)
        }
        XCTAssertEqual(asked.count, 3)
        XCTAssertEqual(asked[0], asked[2])
        XCTAssertLessThan(asked[1].rows, asked[0].rows)
    }

    func testOldOutputDoesNotGiveTheShellBackToThePC() async throws {
        let machine = try XCTUnwrap(Demo.machines.first)
        let link = TerminalLink(client: MobileClient(credential: machine.credential, transport: DemoWire()), pane: "a", fontSize: 12, fits: true)
        defer { link.stop() }
        func chunk(_ size: GridSize) -> TerminalChunk { TerminalChunk(data: "x", end: 1, reset: false, cols: size.cols, rows: size.rows, running: true) }
        func settle(_ message: String) async throws {
            for _ in 0..<100 where link.host.grid != link.host.room { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(link.host.grid, link.host.room, message)
            XCTAssertFalse(link.takenBack, message)
        }
        link.host.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        layOut(link.host)
        link.start()
        try await settle("opened")
        let tall = try XCTUnwrap(link.host.room)
        // the keyboard comes out while the shell is writing at its old size
        link.host.frame.size.height = 300
        layOut(link.host)
        link.apply(chunk(tall))
        link.apply(chunk(try XCTUnwrap(link.host.room)))
        link.apply(chunk(tall))
        XCTAssertFalse(link.takenBack)
        try await Task.sleep(for: .milliseconds(1500))
        try await settle("with the keyboard")
        // someone uses it at the computer
        link.apply(chunk(GridSize(cols: 120, rows: 30)))
        XCTAssertTrue(link.takenBack)
        XCTAssertFalse(link.host.fits)
        link.fitAgain()
        XCTAssertFalse(link.takenBack)
    }

    func testALineIsTypedBeforeItsEnter() {
        var pieces: [PaneWriter.Piece] = []
        PaneWriter.add("/mo", to: &pieces)
        PaneWriter.add("del", to: &pieces)
        pieces.append(.enter)
        PaneWriter.add("ñandú", to: &pieces)
        XCTAssertEqual(PaneWriter.next(&pieces), .text("/model"))
        XCTAssertEqual(PaneWriter.next(&pieces), .enter)
        XCTAssertEqual(PaneWriter.next(&pieces, limit: 3), .text("ña"))
        XCTAssertEqual(PaneWriter.next(&pieces), .text("ndú"))
        XCTAssertNil(PaneWriter.next(&pieces))
    }

    func testTheMirrorNeverAnswersForTheShell() {
        let view = MirrorTerminalView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), font: nil)
        let spy = InputSpy()
        view.terminalDelegate = spy
        // A program asking for the cursor position and the device attributes: the PC's terminal answers these.
        view.feed(text: "\u{1b}[6n\u{1b}[c\u{1b}]11;?\u{07}")
        XCTAssertTrue(spy.typed.isEmpty)
        view.send(txt: "ls\r")
        XCTAssertEqual(spy.typed, "ls\r")
    }

    func testDecodesTheDesktopLayout() throws {
        let json = """
        {"spaces":[{"id":"s","name":"Web","root":"D:\\\\web","active":true}],
         "tabs":[{"id":"t","space":"s","name":"Servidor","icon":null,"parked":false,"active":true,"activePane":"p2",
                  "panes":[{"id":"p1","kind":"terminal","title":"Servidor","cwd":"D:\\\\web","admin":false,"agent":null,"shell":"running"},
                           {"id":"p2","kind":"terminal","title":"Codex","cwd":"D:\\\\web\\\\api","admin":false,
                            "agent":{"id":"codex","name":"Codex","status":"blocked","since":1},"shell":"running"},
                           {"id":"b","kind":"browser","title":"Navegador","cwd":"","admin":false,"agent":null}]}],
         "agents":[{"id":"codex","label":"Codex"}]}
        """
        let layout = try JSONDecoder().decode(DeskLayout.self, from: Data(json.utf8))
        let tab = try XCTUnwrap(layout.tab("t"))
        XCTAssertEqual(tab.terminalPanes.map(\.id), ["p1", "p2"])
        XCTAssertEqual(tab.preferredPane?.id, "p2")
        XCTAssertEqual(tab.agentStatus, "blocked")
        XCTAssertEqual(layout.needsYou.map(\.id), ["p2"])
        XCTAssertEqual(tab.terminalPanes[1].folder, "api")
        // A PC that leaves optional fields out still lists its shells.
        let minimal = #"{"spaces":[{"id":"s","name":"P"}],"tabs":[{"id":"t","space":"s","name":"T","panes":[{"id":"p","kind":"terminal","title":"T","shell":"running"}]}]}"#
        let sparse = try JSONDecoder().decode(DeskLayout.self, from: Data(minimal.utf8))
        XCTAssertEqual(sparse.tabs.first?.preferredPane?.id, "p")
        XCTAssertEqual(sparse.tabs.first?.parked, false)
        XCTAssertTrue(sparse.agents.isEmpty)
    }
}

@MainActor
private final class InputSpy: @preconcurrency TerminalViewDelegate {
    var typed = ""
    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func send(source: TerminalView, data: ArraySlice<UInt8>) { typed += String(decoding: data, as: UTF8.self) }
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}
