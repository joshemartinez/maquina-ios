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
