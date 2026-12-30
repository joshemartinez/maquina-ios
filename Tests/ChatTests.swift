import XCTest
@testable import MaquinaMobile

@MainActor
final class ChatTests: XCTestCase {
    func testReadsTheMarkdownAgentsWrite() {
        let blocks = Markdown.parse("""
        ## Resumen

        Verifiqué que el instalador incluye **exactamente** el portable nuevo.

        - Maquina.exe, portable
        - Instalar Maquina.exe
          que sigue en otra línea
        1. Primero
        2. Segundo

        ```swift
        let x = 1
        ```

        | Archivo | Cambios |
        |---|---|
        | a.rs | +3 |

        > Ojo con esto
        ---
        """)
        XCTAssertEqual(blocks.count, 8)
        XCTAssertEqual(blocks[0], .heading(2, "Resumen"))
        XCTAssertEqual(blocks[1], .paragraph("Verifiqué que el instalador incluye **exactamente** el portable nuevo."))
        guard case let .bullets(items) = blocks[2] else { return XCTFail("bullets") }
        XCTAssertEqual(items.map(\.text), ["Maquina.exe, portable", "Instalar Maquina.exe que sigue en otra línea"])
        guard case let .numbered(numbered) = blocks[3] else { return XCTFail("numbered") }
        XCTAssertEqual(numbered.map(\.marker), ["1.", "2."])
        XCTAssertEqual(blocks[4], .code(language: "swift", text: "let x = 1"))
        XCTAssertEqual(blocks[5], .table([["Archivo", "Cambios"], ["a.rs", "+3"]]))
        XCTAssertEqual(blocks[6], .quote("Ojo con esto"))
        XCTAssertEqual(blocks[7], .rule)
        XCTAssertNotNil(Markdown.inline("Ver [la guía](https://example.com) y `código`").runs.first { $0.link != nil })
    }

    func testGroupsTheConversationIntoMessagesAndReplies() {
        let events = [
            ChatEvent(kind: "user", text: "Arregla el build", tool: nil, at: 1_000),
            ChatEvent(kind: "text", text: "Voy a mirar.", tool: nil, at: 2_000),
            ChatEvent(kind: "tool", text: "cargo build", tool: "command", at: 3_000),
            ChatEvent(kind: "tool", text: "main.rs", tool: "edit", at: 4_000),
            ChatEvent(kind: "text", text: "Listo.", tool: nil, at: 5_000),
            ChatEvent(kind: "note", text: "Interrumpido", tool: nil, at: 6_000),
            ChatEvent(kind: "user", text: "Gracias", tool: nil, at: 7_000),
        ]
        let blocks = ChatModel.blocks(events)
        XCTAssertEqual(blocks.count, 4)
        guard case let .reply(id, parts, start, end) = blocks[1] else { return XCTFail("reply") }
        XCTAssertEqual(id, 1)
        XCTAssertEqual(start, 2_000)
        XCTAssertEqual(end, 5_000)
        XCTAssertEqual(parts.count, 3)
        guard case let .activity(done) = parts[1] else { return XCTFail("activity") }
        XCTAssertEqual(done.map(\.text), ["cargo build", "main.rs"])
        guard case .note = blocks[2], case .user = blocks[3] else { return XCTFail("note and user") }
    }

    func testPagesOfALongConversationFitTogether() {
        let words = (0..<8).map { ChatEvent(kind: "text", text: "\($0)", tool: nil, at: Double($0)) }
        // the newest page of a long log, then what is added to it
        var held = ChatModel.merge([], base: 0, with: Array(words[3..<6]), from: 3, same: false)
        XCTAssertEqual(held.base, 3)
        held = ChatModel.merge(held.events, base: held.base, with: Array(words[6..<8]), from: 6, same: true)
        XCTAssertEqual(held.events.map(\.text), ["3", "4", "5", "6", "7"])
        // a turn that changed is replaced
        held = ChatModel.merge(held.events, base: held.base, with: [words[0]], from: 7, same: true)
        XCTAssertEqual(held.events.map(\.text), ["3", "4", "5", "6", "0"])
        // another conversation
        held = ChatModel.merge(held.events, base: held.base, with: [words[1]], from: 0, same: false)
        XCTAssertEqual(held.events.map(\.text), ["1"])
        XCTAssertEqual(held.base, 0)
    }

    @MainActor
    func testCommandsOfTheComputerAreListed() async throws {
        let machine = try XCTUnwrap(Demo.machines.first)
        let catalog = CommandCatalog(client: MobileClient(credential: machine.credential, transport: DemoWire()), pane: "b", available: true)
        await catalog.load()
        XCTAssertNil(catalog.problem)
        XCTAssertFalse(catalog.loading)
        XCTAssertEqual(catalog.matches("/mo").map(\.draft), ["/model "])
        XCTAssertEqual(catalog.matches("$").map(\.draft), ["$pagos"])
        let bare = try JSONDecoder().decode(CliCommand.self, from: Data(#"{"name":"clear"}"#.utf8))
        XCTAssertEqual(bare.draft, "/clear")
    }

    func testCommandsAppearWhileASlashIsWritten() {
        let commands = [("model", "/"), ("memory", "/"), ("add-model", "/"), ("mapa", "$")].map {
            CliCommand(name: $0.0, description: "", argument: "", group: "", trigger: $0.1)
        }
        XCTAssertEqual(CommandCatalog.matches("/mo", in: commands).map(\.name), ["model", "memory", "add-model"])
        XCTAssertEqual(CommandCatalog.matches("$", in: commands).map(\.name), ["mapa"])
        XCTAssertTrue(CommandCatalog.matches("/model opus", in: commands).isEmpty)
        XCTAssertTrue(CommandCatalog.matches("hola /mo", in: commands).isEmpty)
    }

    func testIdeChatsAndArchivedProjectsAreRead() throws {
        let json = #"""
        {"manage":true,"projects":true,"spaces":[{"id":"s","name":"Web","archived":true}],"agents":[{"id":"claude","label":"Claude Code","ide":true}],
         "tabs":[{"id":"t","space":"s","name":"Tab","panes":[
           {"id":"i","kind":"agent-chat","title":"Claude","name":"Pagos","pinned":true,"agent":{"id":"claude","name":"Claude Code","status":"blocked"}},
           {"id":"w","kind":"terminal","title":"WSL","profile":"WSL · Ubuntu","agent":{"id":"claude","name":"Claude Code","status":"idle"}}]}]}
        """#
        let layout = try JSONDecoder().decode(DeskLayout.self, from: Data(json.utf8))
        XCTAssertTrue(layout.manage)
        XCTAssertEqual(layout.spaces[0].archived, true)
        let tab = layout.tabs[0]
        XCTAssertEqual(tab.sessionPanes.map(\.shownName), ["Pagos", "Claude Code"])
        XCTAssertTrue(tab.pinned)
        XCTAssertTrue(tab.panes[0].hasChat)
        // its conversation is kept inside WSL
        XCTAssertFalse(tab.panes[1].hasChat)
        XCTAssertEqual(layout.needsYou.map(\.id), ["i"])
    }

    func testDecodesTurnsAndGitStatus() throws {
        let pane = #"""
        {"id":"p","kind":"terminal","title":"Claude","cwd":"D:\\p","admin":false,"shell":"running",
         "agent":{"id":"claude","name":"Claude Code","status":"done","since":1},
         "turns":[{"id":"t1","startedAt":10,"endedAt":20,"repo":"D:\\p","from":"a","to":"b","undone":false,"fileCount":2,
                   "files":[{"path":"src/a.rs","status":"M","added":3,"removed":1},{"path":"logo.png","status":"A","added":null,"removed":null}],
                   "check":{"status":"failed","command":"cargo test","code":101,"at":30,"note":null,"excerpt":"falló"}}]}
        """#
        let decoded = try JSONDecoder().decode(DeskPane.self, from: Data(pane.utf8))
        XCTAssertTrue(decoded.hasChat)
        let turn = try XCTUnwrap(decoded.turns?.first)
        XCTAssertEqual(turn.added, 3)
        XCTAssertEqual(turn.removed, 1)
        XCTAssertEqual(turn.changedFiles, 2)
        XCTAssertEqual(turn.files[0].folder, "src")
        XCTAssertEqual(turn.check?.status, "failed")

        let status = #"""
        {"isRepo":true,"root":"D:/p","branch":"opti","detached":false,"head":"abc","hasCommits":true,"upstream":"origin/opti",
         "ahead":1,"behind":0,"operation":"","stashCount":0,"remotes":["origin"],"folder":"p",
         "files":[{"path":"src/a.rs","origPath":null,"index":".","worktree":"M","staged":false,"unstaged":true,"untracked":false,"conflicted":false,"added":3,"removed":1},
                  {"path":"nuevo.txt","origPath":null,"index":"?","worktree":"?","staged":false,"unstaged":true,"untracked":true,"conflicted":false}]}
        """#
        let git = try JSONDecoder().decode(GitStatus.self, from: Data(status.utf8))
        XCTAssertEqual(git.branch, "opti")
        XCTAssertEqual(git.files.map(\.letter), ["M", "?"])
        XCTAssertEqual(git.files[0].added, 3)
    }

    func testReadsWhatTheTerminalScreenShows() throws {
        let json = #"{"data":"hola\r\n\u001b[31mmundo\u001b[0m\r\n\r\n","end":20,"reset":true,"cols":40,"rows":6,"running":true}"#
        let chunk = try JSONDecoder().decode(TerminalChunk.self, from: Data(json.utf8))
        XCTAssertEqual(ScreenText.lastLines(of: chunk, count: 10), ["hola", "mundo"])
    }

    func testDiffLinesKeepTheirKind() {
        let lines = DiffLine.parse("diff --git a/x b/x\nindex 1..2\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-viejo\n+nuevo\n contexto")
        XCTAssertEqual(lines.map(\.kind), ["@", "-", "+", " "])
    }
}
