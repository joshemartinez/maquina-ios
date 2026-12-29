import SwiftUI

// MARK: - What the PC publishes about its terminal view

struct DeskLayout: Decodable, Sendable, Equatable {
    let spaces: [DeskSpace]
    let tabs: [DeskTab]
    let agents: [AgentChoice]

    static let empty = DeskLayout(spaces: [], tabs: [], agents: [])

    func tab(_ id: String) -> DeskTab? { tabs.first { $0.id == id } }

    /// Shells whose agent is waiting for the user.
    var needsYou: [PaneRef] { panes(withAgent: "blocked") }

    var finished: [PaneRef] { panes(withAgent: "done") }

    private func panes(withAgent status: String) -> [PaneRef] {
        tabs.flatMap { tab in tab.terminalPanes.filter { $0.agent?.status == status }.map { PaneRef(tab: tab, pane: $0) } }
    }
}

extension DeskLayout {
    private enum CodingKeys: String, CodingKey { case spaces, tabs, agents }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(spaces: try values.decodeIfPresent([DeskSpace].self, forKey: .spaces) ?? [],
                  tabs: try values.decodeIfPresent([DeskTab].self, forKey: .tabs) ?? [],
                  agents: try values.decodeIfPresent([AgentChoice].self, forKey: .agents) ?? [])
    }
}

struct PaneRef: Identifiable, Hashable {
    let tab: DeskTab
    let pane: DeskPane
    var id: String { pane.id }
}

struct DeskSpace: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let root: String?
    let active: Bool?
}

struct DeskTab: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let space: String
    let name: String
    let icon: String?
    let parked: Bool
    let active: Bool
    let activePane: String?
    let panes: [DeskPane]

    private enum CodingKeys: String, CodingKey { case id, space, name, icon, parked, active, activePane, panes }

    /// Fields a PC may leave out (older versions, or tabs still being set up) get their neutral value.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        space = try values.decode(String.self, forKey: .space)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? "Terminal"
        icon = try values.decodeIfPresent(String.self, forKey: .icon)
        parked = try values.decodeIfPresent(Bool.self, forKey: .parked) ?? false
        active = try values.decodeIfPresent(Bool.self, forKey: .active) ?? false
        activePane = try values.decodeIfPresent(String.self, forKey: .activePane)
        panes = try values.decodeIfPresent([DeskPane].self, forKey: .panes) ?? []
    }

    var terminalPanes: [DeskPane] { panes.filter(\.isTerminal) }

    /// The most pressing agent state among the tab's shells.
    var agentStatus: String? {
        let order = ["blocked", "done", "working", "idle"]
        return terminalPanes.compactMap { $0.agent?.status }.min { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
    }

    var preferredPane: DeskPane? {
        terminalPanes.first { $0.id == activePane } ?? terminalPanes.first
    }
}

struct DeskPane: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: String
    let title: String
    let cwd: String?
    let admin: Bool?
    let agent: PaneAgent?
    /// running, exited or starting (terminal panes only)
    let shell: String?
    /// The agent's recorded turns in this shell, oldest first (PCs before 1.2 send none).
    let turns: [DeskTurn]?

    var isTerminal: Bool { kind == "terminal" }

    /// Shown as a conversation (the agent keeps a log the PC can read) rather than as a terminal.
    var hasChat: Bool { agent?.hasChat == true }

    var folder: String {
        guard let cwd, !cwd.isEmpty else { return "" }
        return cwd.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? cwd
    }
}

struct PaneAgent: Decodable, Hashable, Sendable {
    let id: String
    let name: String
    let status: String
    let since: Double?

    var hasChat: Bool { ["claude", "codex"].contains(id) }
}

/// One stretch of work of an agent: the files it changed and the project check that ran after it.
struct DeskTurn: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let startedAt: Double
    let endedAt: Double
    let undone: Bool?
    let files: [TurnFile]
    let fileCount: Int?
    let check: TurnCheck?

    var added: Int { files.reduce(0) { $0 + ($1.added ?? 0) } }
    var removed: Int { files.reduce(0) { $0 + ($1.removed ?? 0) } }
    var changedFiles: Int { fileCount ?? files.count }
}

struct TurnFile: Decodable, Identifiable, Hashable, Sendable {
    let path: String
    let status: String
    let added: Int?
    let removed: Int?
    var id: String { path }

    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
    var folder: String {
        let parts = path.split(separator: "/")
        return parts.count > 1 ? parts.dropLast().joined(separator: "/") : ""
    }
}

struct TurnCheck: Decodable, Hashable, Sendable {
    let status: String
    let command: String
    let code: Int?
    let at: Double
    let note: String?
    let excerpt: String?
}

struct AgentChoice: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let label: String
}

struct TerminalRoute: Hashable {
    let tab: String
    let pane: String
    /// Show the shell as a terminal even when its agent has a conversation.
    var terminal = false
}

enum AgentState {
    static func label(_ status: String?) -> String? {
        switch status {
        case "blocked": "Te necesita"
        case "done": "Terminó"
        case "working": "Trabajando"
        case "idle": "En espera"
        default: nil
        }
    }

    static func color(_ status: String?) -> Color {
        switch status {
        case "blocked": Theme.warn
        case "done": Theme.accent
        case "working": Theme.good
        default: Theme.muted
        }
    }

    static func symbol(_ status: String?) -> String {
        switch status {
        case "blocked": "bell.badge.fill"
        case "done": "checkmark.circle.fill"
        case "working": "circle.dotted.circle"
        default: "circle"
        }
    }
}

// MARK: - Requests

struct TerminalCommand: Encodable, Sendable {
    let op: String
    var space: String?
    var agent: String?
    var worktree: Bool?
    var tab: String?
    var pane: String?
    var name: String?
}

private struct NewPane: Decodable, Sendable { let pane: String }

/// The terminal view of the PC, refreshed while it is on screen.
@MainActor
final class DeskModel: ObservableObject {
    let client: MobileClient
    @Published private(set) var layout: DeskLayout?
    @Published var problem: String?
    @Published private(set) var outdated = false
    @Published var busy = false
    /// Titles of the agents' conversations, by pane, as the phone learns them.
    @Published var titles: [String: String] = [:]

    init(client: MobileClient) { self.client = client }

    func refresh() async {
        do {
            let next: DeskLayout = try await client.request("terminals")
            guard !Task.isCancelled else { return }
            if next != layout { layout = next }
            problem = nil
            outdated = false
        } catch {
            guard !Task.isCancelled else { return }
            if let failure = error as? ConnectionError, failure.isOutdatedComputer {
                outdated = true
            } else {
                problem = readableError(error)
            }
        }
    }

    /// Asks the PC for a tab action; for a new tab, returns the id of its shell.
    @discardableResult
    func run(_ command: TerminalCommand) async -> String? {
        busy = true
        defer { busy = false }
        do {
            if command.op == "new" {
                let created: NewPane = try await client.request("terminal_command", body: command)
                await refresh()
                return created.pane
            }
            let _: Acknowledgement = try await client.request("terminal_command", body: command)
            await refresh()
        } catch {
            problem = readableError(error)
        }
        return nil
    }
}

// MARK: - The list of spaces and tabs

struct TerminalsView: View {
    @StateObject private var desk: DeskModel
    @Environment(\.scenePhase) private var phase
    @State private var path = NavigationPath()
    @State private var renaming: DeskTab?
    @State private var newName = ""
    @State private var closing: DeskTab?
    /// A shell the phone asked for, opened as soon as the PC lists it.
    @State private var awaiting: String?
    let machines: [(id: String, name: String)]
    let machine: String
    let choose: (String) -> Void
    let attention: (Int) -> Void

    init(client: MobileClient, machines: [(id: String, name: String)], machine: String, choose: @escaping (String) -> Void, attention: @escaping (Int) -> Void) {
        self.machines = machines
        self.machine = machine
        self.choose = choose
        _desk = StateObject(wrappedValue: DeskModel(client: client))
        self.attention = attention
    }

    private var polling: Bool { phase == .active }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                content
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 40)
            .pageList()
            .mainBar()
            .navigationTitle("Código")
            .navigationDestination(for: ProjectRoute.self) { route in
                ProjectScreen(desk: desk, route: route, path: $path)
            }
            .navigationDestination(for: TerminalRoute.self) { route in
                let pane = desk.layout?.tab(route.tab)?.panes.first { $0.id == route.pane }
                if !route.terminal, pane?.hasChat == true {
                    ChatScreen(desk: desk, route: route, path: $path)
                } else {
                    TerminalScreen(desk: desk, route: route)
                }
            }
            .toolbar {
                if machines.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            ForEach(machines, id: \.id) { item in
                                Button(item.name, systemImage: item.id == machine ? "checkmark" : "desktopcomputer") { choose(item.id) }
                            }
                        } label: { IconTile(symbol: "desktopcomputer", size: 36).accessibilityLabel("Elegir computadora") }
                    }
                    .flat()
                }
                ToolbarItem(placement: .topBarTrailing) { newMenu }.flat()
            }
            .refreshable { await desk.refresh() }
            .task(id: polling) {
                guard polling else { return }
                while !Task.isCancelled {
                    await desk.refresh()
                    try? await Task.sleep(for: .seconds(path.isEmpty ? 2 : 4))
                }
            }
            .onChange(of: desk.layout) { _, layout in
                attention(layout?.needsYou.count ?? 0)
                openAwaitedPane(in: layout)
            }
            .alert("Renombrar pestaña", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nombre", text: $newName)
                Button("Guardar") {
                    if let tab = renaming {
                        Task { await desk.run(TerminalCommand(op: "rename", tab: tab.id, name: newName)) }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Cerrar \(closing?.name ?? "la pestaña")?", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }), titleVisibility: .visible) {
                Button("Cerrar pestaña", role: .destructive) {
                    if let tab = closing { Task { await desk.run(TerminalCommand(op: "close", tab: tab.id)) } }
                }
            } message: {
                Text("Se cierran sus shells en la PC y lo que esté corriendo en ellas.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if desk.outdated {
            Blank("Actualiza Maquina en la PC", systemImage: "arrow.down.circle",
                                   description: Text("Esta versión de Maquina en el ordenador todavía no comparte la terminal con el iPhone."))
        } else if let layout = desk.layout {
            if let problem = desk.problem {
                IconLabel(problem, systemImage: "wifi.exclamationmark").font(.ui(.callout)).foregroundStyle(Theme.warn)
            }
            if layout.spaces.isEmpty {
                Blank("Sin espacios de terminal", systemImage: "terminal",
                                       description: Text("Crea un espacio de terminal en Maquina para usarlo desde el iPhone."))
            }
            let urgent = layout.needsYou
            if !urgent.isEmpty {
                Section(titled: "Te necesitan") {
                    ForEach(urgent) { item in
                        NavigationLink(value: TerminalRoute(tab: item.tab.id, pane: item.pane.id)) { agentRow(item.tab, item.pane) }
                    }
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            let finished = layout.finished
            if !finished.isEmpty {
                Section(titled: "Terminaron") {
                    ForEach(finished) { item in
                        NavigationLink(value: TerminalRoute(tab: item.tab.id, pane: item.pane.id)) { agentRow(item.tab, item.pane) }
                    }
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(layout.spaces) { space in
                let tabs = layout.tabs.filter { $0.space == space.id }.sorted { !$0.parked && $1.parked }
                Section {
                    if tabs.isEmpty {
                        Button { Task { await open(space: space.id, agent: nil) } } label: {
                            IconLabel("Abrir una terminal", systemImage: "plus").font(.ui(.subheadline, .medium)).foregroundStyle(Theme.accent)
                        }
                        .underProject()
                    }
                    ForEach(tabs) { tab in tabRow(tab).underProject() }
                } header: {
                    projectHeader(space, count: tabs.count)
                }
            }
        } else if let problem = desk.problem {
            IconLabel(problem, systemImage: "wifi.exclamationmark").font(.ui(.callout)).foregroundStyle(Theme.warn)
        } else {
            ProgressView("Cargando terminales…").frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
    }

    /// A project like in the side panel of the computer: its initial, its name and what is open in it.
    private func projectHeader(_ space: DeskSpace, count: Int) -> some View {
        HStack(spacing: 10) {
            Text(space.name.prefix(1).uppercased()).font(.ui(size: 13, .heavy)).foregroundStyle(Theme.accentInk)
                .frame(width: 26, height: 26).background(Theme.accent, in: Theme.shape(8))
            Text(verbatim: space.name).font(.ui(.headline)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer()
            if count > 0 { Text("\(count)").font(.ui(.caption)).foregroundStyle(Theme.muted) }
        }
        .textCase(nil)
        .padding(.horizontal, 10).frame(minHeight: 44)
        .background(space.active == true ? Theme.soft : Theme.card, in: Theme.shape(10))
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 4, trailing: 16))
    }

    @ViewBuilder
    private func tabRow(_ tab: DeskTab) -> some View {
        let row = HStack(spacing: 13) {
            AgentIcon(agent: tab.terminalPanes.compactMap(\.agent).first?.id, size: 19)
                .foregroundStyle(tab.parked ? Theme.muted : Theme.text)
                .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tab.name).font(.ui(.headline)).lineLimit(1)
                    if tab.parked { Text("Aparcada").font(.ui(.caption2, .strong)).foregroundStyle(Theme.muted) }
                }
                Text(subtitle(tab)).font(.ui(.caption)).foregroundStyle(Theme.muted).lineLimit(1)
                if let label = AgentState.label(tab.agentStatus) {
                    IconLabel(label, systemImage: AgentState.symbol(tab.agentStatus))
                        .font(.ui(.caption, .medium)).foregroundStyle(AgentState.color(tab.agentStatus))
                }
            }
        }
        .padding(.vertical, 3)
        Group {
            if let pane = tab.preferredPane {
                NavigationLink(value: TerminalRoute(tab: tab.id, pane: pane.id)) { row }
            } else {
                row
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Cerrar", systemImage: "xmark", role: .destructive) { closing = tab }
            Button("Renombrar", systemImage: "pencil") { newName = tab.name; renaming = tab }.tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            if tab.parked {
                Button("Recuperar", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: tab.id)) } }.tint(.teal)
            } else {
                Button("Aparcar", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: tab.id)) } }.tint(.gray)
            }
        }
        .contextMenu {
            Button("Renombrar", systemImage: "pencil") { newName = tab.name; renaming = tab }
            if tab.parked {
                Button("Recuperar", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: tab.id)) } }
            } else {
                Button("Aparcar", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: tab.id)) } }
            }
            Button("Cerrar pestaña", systemImage: "xmark", role: .destructive) { closing = tab }
        }
    }

    private func agentRow(_ tab: DeskTab, _ pane: DeskPane) -> some View {
        HStack(spacing: 13) {
            AgentIcon(agent: pane.agent?.id, size: 19)
                .foregroundStyle(AgentState.color(pane.agent?.status))
                .frame(width: 40, height: 40)
                .background(AgentState.color(pane.agent?.status).opacity(0.14), in: Theme.shape(10))
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.agent?.name ?? pane.title).font(.ui(.headline))
                Text("\(tab.name)\(pane.folder.isEmpty ? "" : " · \(pane.folder)")").font(.ui(.caption)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }

    private func subtitle(_ tab: DeskTab) -> String {
        let shells = tab.terminalPanes
        var parts: [String] = []
        if let agent = shells.compactMap(\.agent).first { parts.append(agent.name) }
        if let folder = shells.first?.folder, !folder.isEmpty { parts.append(folder) }
        if shells.count > 1 { parts.append("\(shells.count) paneles") }
        if shells.contains(where: { $0.shell == "exited" }) { parts.append("shell cerrada") }
        return parts.isEmpty ? "Terminal" : parts.joined(separator: " · ")
    }

    private var newMenu: some View {
        Menu {
            let spaces = desk.layout?.spaces ?? []
            Section("Terminal") {
                if spaces.count > 1 {
                    ForEach(spaces) { space in
                        Button(space.name, systemImage: "terminal") { Task { await open(space: space.id, agent: nil) } }
                    }
                } else {
                    Button("Nueva terminal", systemImage: "terminal") { Task { await open(space: spaces.first?.id, agent: nil) } }
                }
            }
            if let agents = desk.layout?.agents, !agents.isEmpty {
                Section("Agente") {
                    ForEach(agents) { agent in
                        Menu(agent.label) {
                            ForEach(spaces) { space in
                                Button("En \(space.name)", systemImage: "sparkles") { Task { await open(space: space.id, agent: agent.id) } }
                            }
                            ForEach(spaces) { space in
                                Button("Worktree nuevo en \(space.name)", systemImage: "arrow.triangle.branch") {
                                    Task { await open(space: space.id, agent: agent.id, worktree: true) }
                                }
                            }
                        }
                    }
                }
            }
        } label: {
            IconTile(symbol: "plus", size: 36).accessibilityLabel("Abrir terminal o agente")
        }
        .disabled(desk.busy || desk.layout?.spaces.isEmpty != false)
    }

    private func open(space: String?, agent: String?, worktree: Bool = false) async {
        if let pane = await desk.run(TerminalCommand(op: "new", space: space, agent: agent, worktree: worktree ? true : nil)) {
            awaiting = pane
            openAwaitedPane(in: desk.layout)
        }
    }

    private func openAwaitedPane(in layout: DeskLayout?) {
        guard let awaiting, let layout,
              let tab = layout.tabs.first(where: { $0.panes.contains { $0.id == awaiting } }) else { return }
        self.awaiting = nil
        path.append(TerminalRoute(tab: tab.id, pane: awaiting))
    }
}

private extension View {
    /// A row that hangs from its project.
    func underProject() -> some View {
        padding(.leading, 14)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1).padding(.vertical, -11) }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 29, bottom: 4, trailing: 16))
    }
}
