#if DEBUG
import os
import SwiftUI

/// Canned answers to look at the screens without a computer: launch with `--demo <screen>`.
struct Demo {
    let name: String

    static let requested: Demo? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--demo"), arguments.count > index + 1 else { return nil }
        return Demo(name: arguments[index + 1])
    }()

    /// `-narrow 1`: an iPhone with a zoomed display and bold text, the tightest screen in use.
    static var narrow: Bool { UserDefaults.standard.bool(forKey: "narrow") }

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
        case "terminal": Self.desk(TerminalRoute(tab: "t1", pane: "a", terminal: true))
        case "agent-chat": Self.desk(TerminalRoute(tab: "t2", pane: "b"))
        case "ide-chat": Self.desk(TerminalRoute(tab: "t8", pane: "i"))
        case "commands": AnyView(AppModel.shared.hubs.first.map { DemoCommands(catalog: CommandCatalog(client: $0.client, pane: "b", available: true)) })
        case "edit-project": AnyView(AppModel.shared.hubs.first.map { hub in
            ProjectEditorView(hub: hub, editor: .edit(DeskSpace(id: "s", name: "Tienda online", root: nil, active: nil, icon: "globe", iconColor: "#34c759", image: nil, notebooks: nil))) { _ in }
        })
        default: nil
        }
    }
}

extension Demo {
    @MainActor
    private static func desk(_ route: TerminalRoute) -> AnyView {
        AnyView(AppModel.shared.hubs.first.map { DemoDesk(desk: DeskModel(client: $0.client), route: route) })
    }
}

struct DemoWidth: ViewModifier {
    func body(content: Content) -> some View {
        if Demo.narrow {
            content.frame(width: 320).environment(\.legibilityWeight, .bold)
        } else {
            content
        }
    }
}

private struct DemoCommands: View {
    @StateObject var catalog: CommandCatalog
    var body: some View { CommandList(catalog: catalog, agent: "Codex") { _ in } }
}

/// One pane of the demo computer, opened as from the list.
private struct DemoDesk: View {
    @StateObject var desk: DeskModel
    let route: TerminalRoute
    @State private var path = NavigationPath()

    init(desk: DeskModel, route: TerminalRoute) {
        _desk = StateObject(wrappedValue: desk)
        self.route = route
    }

    var body: some View {
        NavigationStack(path: $path) {
            Color.clear.navigationDestination(for: TerminalRoute.self) { route in
                if route.terminal {
                    TerminalScreen(desk: desk, route: route, path: $path)
                } else {
                    ChatScreen(desk: desk, route: route, path: $path)
                }
            }
        }
        .task {
            await desk.refresh()
            path.append(route)
        }
    }
}

struct DemoWire: Wire {
    /// The size the phone gave to the demo shell.
    private static let size = OSAllocatedUnfairLock(initialState: GridSize(cols: 120, rows: 30))

    private struct Ask: Decodable {
        struct Body: Decodable {
            let id: String?
            let cols: Int?
            let rows: Int?
            let have: Int?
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
            try await Task.sleep(for: .milliseconds(400))
            let size = Self.size.withLock { $0 }
            return Data(#"{"status":200,"body":{"data":"","end":\#(offset),"reset":false,"cols":\#(size.cols),"rows":\#(size.rows),"running":true}}"#.utf8)
        }
        if action == "terminal_size", let cols = ask.body?.cols, let rows = ask.body?.rows, cols > 0 {
            Self.size.withLock { $0 = GridSize(cols: cols, rows: rows) }
        }
        if action == "terminal_chat" {
            if (ask.body?.have ?? 0) > 0 { try await Task.sleep(for: .seconds(10)) }
            let page = ask.body?.id == "i" ? Self.ideChat : Self.agentChat
            return Data(#"{"status":200,"body":\#(page)}"#.utf8)
        }
        let now = Int(Date().timeIntervalSince1970 * 1000)
        let body = (Self.answers[action] ?? #"{"ok":true}"#).replacingOccurrences(of: "NOW", with: String(now)).replacingOccurrences(of: "BEFORE", with: String(now - 47_000))
        return Data(#"{"status":200,"body":\#(body)}"#.utf8)
    }

    private static let request = ##"{"id":"r1","agent":"leo","thread":"","kind":"approve","question":"¿Publico la versión 2.4 en la tienda?","options":[],"tool":"shell","details":"{\n  \"command\": \"npm run release\"\n}","desktopOnly":false,"always":true}"##

    private static let agentChat = #"""
    {"supported":true,"log":"rollout","title":"Revisión de pagos","start":0,"total":4,"status":"working","events":[
      {"kind":"user","text":"Revisa el flujo de pago con tarjeta","at":1},
      {"kind":"tool","tool":"read","text":"checkout.ts","at":2},{"kind":"tool","tool":"command","text":"pnpm test pagos","at":3},
      {"kind":"text","text":"El cobro se repite si la red se corta **después** de confirmar. Lo arreglo con una clave única por pedido.","at":4}]}
    """#

    private static let ideChat = #"""
    {"supported":true,"log":"i:1","start":0,"total":3,"status":"blocked","rev":"1","events":[
      {"kind":"user","text":"Publica la versión 2.4","at":1},{"kind":"tool","tool":"read","text":"package.json","at":2},
      {"kind":"text","text":"Las pruebas pasan. Falta publicar.","at":3}],
     "ide":{"asks":[{"id":"r","kind":"permission","title":"Ejecutar un comando","description":null,"command":"pnpm release","questions":[],
        "options":[{"id":"allow","label":"Permitir una vez","kind":"allow_once"},{"id":"reject","label":"Rechazar","kind":"reject_once"}]}],
      "models":[{"id":"opus","label":"Opus"},{"id":"sonnet","label":"Sonnet"}],"model":"opus",
      "modes":[{"id":"ask","label":"Preguntar"},{"id":"plan","label":"Plan"}],"mode":"ask",
      "efforts":[{"id":"medium","label":"Medio"},{"id":"high","label":"Alto"}],"effort":"high","queued":0,"message":null}}
    """#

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
        {"projects":true,"manage":true,"spaces":[
          {"id":"s","name":"Tienda online","root":"D:/Proyectos/tienda","active":true,"icon":"globe"},
          {"id":"api","name":"API de pedidos","root":"D:/Proyectos/api","icon":"database"},
          {"id":"ios","name":"Maquina para iOS","root":"D:/Proyectos/ios","icon":"smartphone"},
          {"id":"docs","name":"Documentación","root":"D:/Proyectos/docs","icon":"book"},
          {"id":"old","name":"Web antigua","root":"D:/Proyectos/web-2024","icon":"folder","archived":true}
        ],"agents":[{"id":"codex","label":"Codex","ide":true}],"ssh":[{"id":"dev","label":"Servidor de pruebas"}],"wsl":["Ubuntu","Debian"],"tabs":[
          {"id":"t1","space":"s","name":"Servidor local","panes":[{"id":"a","title":"Servidor local","kind":"terminal","cwd":"D:/Proyectos/tienda","shell":"running"}]},
          {"id":"t2","space":"s","name":"Revisión de pagos","panes":[{"id":"b","title":"Revisión de pagos","kind":"terminal","cwd":"D:/Proyectos/tienda","shell":"running","agent":{"id":"codex","name":"Codex","status":"working"}}]},
          {"id":"t8","space":"s","name":"Publicar la versión","panes":[{"id":"i","title":"Claude","kind":"agent-chat","name":"Publicar la versión","pinned":true,"agent":{"id":"claude","name":"Claude Code","status":"blocked"}}]},
          {"id":"t3","space":"s","name":"Notas del proyecto","panes":[{"id":"c","title":"Notas","kind":"notes","noteCount":2}]},
          {"id":"t4","space":"api","name":"Servidor de pruebas","panes":[{"id":"d","title":"SSH","kind":"terminal","profile":"SSH","shell":"running"}]},
          {"id":"t5","space":"api","name":"WSL · Ubuntu","panes":[{"id":"e","title":"WSL","kind":"terminal","profile":"WSL · Ubuntu","shell":"running"}]},
          {"id":"t6","space":"ios","name":"Compilación","panes":[{"id":"f","title":"Compilación","kind":"terminal","shell":"running"}]},
          {"id":"t7","space":"docs","name":"Guía","panes":[{"id":"g","title":"Guía","kind":"notes","noteCount":1}]}
        ]}
        """,
        "readNotes": ##"{"notes":[{"id":"1","title":"Tareas","content":"# Tareas\n\n- [x] Revisar el carrito\n- [ ] Probar el pago","updatedAt":NOW},{"id":"2","title":"Lanzamiento","content":"Revisar el servidor de pruebas antes de publicar."}]}"##,
        "terminal_read": #"{"data":"PS D:\\Proyectos\\tienda> pnpm dev\r\nServidor listo en el puerto 5173","end":62,"reset":true,"cols":120,"rows":30,"running":true}"#,
        "commands": ##"{"commands":[{"name":"model","description":"Elige el modelo y su razonamiento","argument":"[modelo]","group":"Comandos","trigger":"/"},{"name":"compact","description":"Resume el chat para liberar contexto","argument":"","group":"Comandos","trigger":"/"},{"name":"review","description":"Revisa los cambios del proyecto","argument":"","group":"Comandos","trigger":"/"},{"name":"status","description":"Sesión, ajustes y tokens usados","argument":"","group":"Comandos","trigger":"/"},{"name":"pagos","description":"Cómo se cobra en esta tienda","argument":"","group":"Skills","trigger":"$"}]}"##,
        "info": #"{"version":"0.1.0","features":["agents","looks"]}"#,
        "bot_looks": DemoLooks.catalog,
        "bot_look": DemoLooks.picture,
        "folders": #"{"path":"","truncated":false,"folders":[{"name":"Web","path":"D:\\Proyectos\\web","kind":"project"},{"name":"Tu carpeta personal","path":"C:\\Usuarios\\ana","kind":"home"},{"name":"Disco (C:)","path":"C:\\","kind":"drive"},{"name":"Disco (D:)","path":"D:\\","kind":"drive"}]}"#,
    ]
}
#endif
