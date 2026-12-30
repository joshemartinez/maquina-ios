#if DEBUG
import SwiftUI

/// Canned answers to look at the screens without a computer: launch with `--demo <screen>`.
struct Demo {
    let name: String

    static let requested: Demo? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--demo"), arguments.count > index + 1 else { return nil }
        return Demo(name: arguments[index + 1])
    }()

    private static let peer = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"

    static var machines: [Machine] {
        guard let computer = try? RemoteComputer(id: peer, relay: "https://use1-1.relay.n0.iroh.link/", net: "100.101.102.103:47618") else { return [] }
        return [Machine(credential: Credential(computer: computer, token: "demo", identity: Data(), way: .direct), name: "Estudio")]
    }

    @MainActor
    func prepare(_ app: AppModel) {
        for hub in app.hubs { hub.start() }
        switch name {
        case "chat": app.path = [.chat(machine: Self.peer, agent: "nora", thread: "")]
        case "agent": app.path = [.agent(machine: Self.peer, id: "nora")]
        case "group": app.path = [.group(machine: Self.peer, id: "g1")]
        case "code": app.tab = .code
        case "routines": app.tab = .routines
        case "settings": app.tab = .settings
        default: break
        }
    }

    @MainActor
    var screen: AnyView? {
        switch name {
        case "welcome": AnyView(OnboardingView(adding: false))
        case "way": AnyView(OnboardingView(adding: false, step: .way))
        case "tailscale": AnyView(OnboardingView(adding: false, step: .tailscale))
        case "scan": AnyView(OnboardingView(adding: false, step: .scan))
        case "voice": AnyView(AppModel.shared.hubs.first.map { LiveVoiceScreen(chat: AgentChatModel(hub: $0, agent: "nora", thread: "")) })
        case "look": AnyView(AppModel.shared.hubs.first.map { LookEditor(hub: $0, look: BotLook(id: "cat", color: "#fcb900", eyeColor: "#151515")) { _, _ in } })
        case "folders": AnyView(AppModel.shared.hubs.first.map { FoldersEditor(hub: $0, folders: ["D:\\Proyectos\\web", "D:\\Notas"]) { _ in } })
        case "browse": AnyView(AppModel.shared.hubs.first.map { FolderBrowser(hub: $0) { _ in } })
        case "new": AnyView(NewAgentView())
        default: nil
        }
    }
}

struct DemoWire: Wire {
    private struct Ask: Decodable {
        struct Body: Decodable {
            let op: String?
            let since: UInt64?
        }
        let action: String
        let body: Body?
    }

    func reset() async {}
    func path() async -> LinkPath? { LinkPath(isDirect: true, milliseconds: 21) }

    func exchange(_ request: Data) async throws -> Data {
        let ask = try JSONDecoder().decode(Ask.self, from: request)
        let action = ask.action == "terminal_command" ? ask.body?.op ?? ask.action : ask.action
        if action == "pulse" { try await Task.sleep(for: .seconds(1)) }
        if action == "terminal_read", let offset = ask.body?.since {
            try await Task.sleep(for: .seconds(2))
            return Data(#"{"status":200,"body":{"data":"","end":\#(offset),"reset":false,"cols":48,"rows":30,"running":true}}"#.utf8)
        }
        if action == "terminal_chat" {
            return Data(#"{"status":200,"body":{"supported":false}}"#.utf8)
        }
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let body = (Self.answers[action] ?? #"{"ok":true}"#).replacingOccurrences(of: "NOW", with: String(now)).replacingOccurrences(of: "BEFORE", with: String(now - 47_000))
        return Data(#"{"status":200,"body":\#(body)}"#.utf8)
    }

    private static let request = ##"{"id":"r1","agent":"leo","thread":"","kind":"approve","question":"¿Publico la versión 2.4 en la tienda?","options":[],"tool":"shell","details":"{\n  \"command\": \"npm run release\"\n}","desktopOnly":false,"always":true}"##

    private static let answers: [String: String] = [
        "bots": """
        {"bots":[
        {"id":"nora","name":"Nora","role":"Investiga y resume","status":"working","waiting":0,"queued":0,"running":[""],"paused":false,"picture":null,"engine":"claude","model":"default","last":{"text":"Listo, comparé los tres proveedores.","from":"nora","at":NOW}},
        {"id":"leo","name":"Leo","role":"Publica versiones","status":"waiting","waiting":1,"queued":0,"running":[],"paused":false,"picture":null,"engine":"codex","model":"default","last":{"text":"Necesito tu permiso","from":"leo","at":BEFORE}},
        {"id":"iris","name":"Iris","role":"Revisa el correo","status":"idle","waiting":0,"queued":0,"running":[],"paused":false,"picture":null,"engine":"claude","model":"default","last":{"text":"Tienes dos correos que responder hoy: el del contrato y el de la mudanza.","from":"iris","at":BEFORE}}],
        "threads":[{"agent":"nora","id":"t-1","title":"Comparar proveedores de hosting","status":"idle","archived":false,"updatedAt":BEFORE,"unread":true}],
        "groups":[{"id":"g1","name":"Lanzamiento","purpose":"","members":["nora","leo"],"at":BEFORE,"unread":false}],
        "requests":[\(request)]}
        """,
        "pulse": #"{"session":"8b0f0f7e-2f0a-4c55-9d0c-0c7a5d1c1111","version":3,"news":[]}"#,
        "chat": """
        {"threads":[],"requests":[],"running":true,"more":false,"turn":{"since":BEFORE,"steps":["WebSearch: precios de hosting 2026","Read: notas/proveedores.md","shell: python comparar.py"]},"messages":[
        {"id":"1","from":"user","kind":"in","text":"¿Qué hosting nos conviene para la web?","at":BEFORE,"queued":false,"quiet":false,"files":[],"work":null},
        {"id":"2","from":"nora","kind":"out","text":"Para lo que necesitas, **Orbe** es la mejor opción.\\n\\n| Plan | Precio | Tráfico |\\n|---|---|---|\\n| Orbe | 6 € | Ilimitado |\\n| Nube | 9 € | 1 TB |\\n\\n- Tiene copias diarias\\n- Se paga por meses","at":BEFORE,"queued":false,"quiet":false,"files":[],"work":{"steps":["WebSearch: hosting","Read: requisitos.md","shell: ls"],"ms":18000}},
        {"id":"3","from":"user","kind":"in","text":"Compáralo también con lo que pagamos ahora","at":NOW,"queued":false,"quiet":false,"files":[],"work":null}]}
        """,
        "group": """
        {"messages":[{"id":"1","from":"user","kind":"message","text":"¿Qué falta para lanzar?","at":BEFORE,"files":[]},{"id":"2","from":"nora","kind":"message","text":"Las notas de la versión están listas.","at":BEFORE,"files":[]}],"working":["leo"],"routing":false,"members":["nora","leo"]}
        """,
        "bot_profile": ##"{"id":"nora","name":"Nora","title":"Investiga y resume","description":"Busca, contrasta y explica","instructions":"Sé breve","connection":"cli","engine":"claude","model":"default","effort":"default","permission":"ask","paused":false,"folders":["D:\\Proyectos\\web","D:\\Notas"],"looks":true,"avatar":{"kind":"oba","id":"cat","color":"#fcb900","eyeColor":"#151515"}}"##,
        "routines": """
        {"routines":[{"id":"1","ownerKind":"agent","owner":"iris","name":"Correo de la mañana","instruction":"Resume los correos nuevos y dime cuáles debo responder.","schedule":{"kind":"daily","time":"08:00","days":[0,1,2,3,4]},"runIn":"chat","paused":false,"nextRun":NOW,"runs":[{"id":"1","status":"succeeded","summary":"Dos correos por responder","error":null,"thread":"","at":BEFORE}]}]}
        """,
        "terminals": """
        {"projects":true,"spaces":[
          {"id":"s","name":"Tienda online","root":"D:/Proyectos/tienda","active":true,"icon":"globe"},
          {"id":"api","name":"API de pedidos","root":"D:/Proyectos/api","icon":"database"},
          {"id":"ios","name":"Maquina para iOS","root":"D:/Proyectos/ios","icon":"smartphone"},
          {"id":"docs","name":"Documentación","root":"D:/Proyectos/docs","icon":"book"}
        ],"agents":[{"id":"codex","label":"Codex"}],"ssh":[{"id":"dev","label":"Servidor de pruebas"}],"wsl":["Ubuntu","Debian"],"tabs":[
          {"id":"t1","space":"s","name":"Servidor local","panes":[{"id":"a","title":"Servidor local","kind":"terminal","cwd":"D:/Proyectos/tienda","shell":"running"}]},
          {"id":"t2","space":"s","name":"Revisión de pagos","panes":[{"id":"b","title":"Revisión de pagos","kind":"terminal","cwd":"D:/Proyectos/tienda","shell":"running","agent":{"id":"codex","name":"Codex","status":"working"}}]},
          {"id":"t3","space":"s","name":"Notas del proyecto","panes":[{"id":"c","title":"Notas","kind":"notes","noteCount":2}]},
          {"id":"t4","space":"api","name":"Servidor de pruebas","panes":[{"id":"d","title":"SSH","kind":"terminal","profile":"SSH","shell":"running"}]},
          {"id":"t5","space":"api","name":"WSL · Ubuntu","panes":[{"id":"e","title":"WSL","kind":"terminal","profile":"WSL · Ubuntu","shell":"running"}]},
          {"id":"t6","space":"ios","name":"Compilación","panes":[{"id":"f","title":"Compilación","kind":"terminal","shell":"running"}]},
          {"id":"t7","space":"docs","name":"Guía","panes":[{"id":"g","title":"Guía","kind":"notes","noteCount":1}]}
        ]}
        """,
        "readNotes": ##"{"notes":[{"id":"1","title":"Tareas","content":"# Tareas\n\n- [x] Revisar el carrito\n- [ ] Probar el pago","updatedAt":NOW},{"id":"2","title":"Lanzamiento","content":"Revisar el servidor de pruebas antes de publicar."}]}"##,
        "terminal_read": #"{"data":"PS D:\\Proyectos\\tienda> pnpm dev\r\nServidor listo en el puerto 5173","end":62,"reset":true,"cols":48,"rows":30,"running":true}"#,
        "info": #"{"version":"0.1.0","features":["agents","looks"]}"#,
        "bot_looks": DemoLooks.catalog,
        "bot_look": DemoLooks.picture,
        "folders": #"{"path":"","truncated":false,"folders":[{"name":"Web","path":"D:\\Proyectos\\web","kind":"project"},{"name":"Tu carpeta personal","path":"C:\\Usuarios\\ana","kind":"home"},{"name":"Disco (C:)","path":"C:\\","kind":"drive"},{"name":"Disco (D:)","path":"D:\\","kind":"drive"}]}"#,
    ]
}
#endif
