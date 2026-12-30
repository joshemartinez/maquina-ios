import SwiftUI

// MARK: - What the PC publishes about its terminal view

struct DeskLayout: Decodable, Sendable, Equatable {
    let spaces: [DeskSpace]
    let tabs: [DeskTab]
    let agents: [AgentChoice]
    var projects = false
    /// This PC also renames, archives and deletes projects, gives its shells the phone's size and serves IDE chats.
    var manage = false
    var ssh: [AgentChoice] = []
    var wsl: [String] = []
    var boards: [DeskSpace] = []

    static let empty = DeskLayout(spaces: [], tabs: [], agents: [])

    func tab(_ id: String) -> DeskTab? { tabs.first { $0.id == id } }

    /// Shells whose agent is waiting for the user.
    var needsYou: [PaneRef] { panes(withAgent: "blocked") }

    var finished: [PaneRef] { panes(withAgent: "done") }

    private func panes(withAgent status: String) -> [PaneRef] {
        tabs.flatMap { tab in tab.sessionPanes.filter { $0.agent?.status == status }.map { PaneRef(tab: tab, pane: $0) } }
    }
}

extension DeskLayout {
    private enum CodingKeys: String, CodingKey { case spaces, tabs, agents, projects, manage, ssh, wsl, boards }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(spaces: try values.decodeIfPresent([DeskSpace].self, forKey: .spaces) ?? [],
                  tabs: try values.decodeIfPresent([DeskTab].self, forKey: .tabs) ?? [],
                  agents: try values.decodeIfPresent([AgentChoice].self, forKey: .agents) ?? [],
                  projects: try values.decodeIfPresent(Bool.self, forKey: .projects) ?? false,
                  manage: try values.decodeIfPresent(Bool.self, forKey: .manage) ?? false,
                  ssh: try values.decodeIfPresent([AgentChoice].self, forKey: .ssh) ?? [],
                  wsl: try values.decodeIfPresent([String].self, forKey: .wsl) ?? [],
                  boards: try values.decodeIfPresent([DeskSpace].self, forKey: .boards) ?? [])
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
    let icon: String?
    let iconColor: String?
    let image: String?
    let notebooks: [NotebookHeader]?
    var archived: Bool? = nil

    var isBoard: Bool { notebooks != nil }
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
    /// Shells and IDE chats: what the phone opens to work in.
    var sessionPanes: [DeskPane] { panes.filter { $0.isTerminal || $0.isIde } }
    var pinned: Bool { panes.contains { $0.pinned == true } }
    var notePanes: [DeskPane] { panes.filter { $0.kind == "notes" } }

    /// The most pressing agent state among the tab's shells.
    var agentStatus: String? {
        let order = ["blocked", "done", "working", "idle"]
        return sessionPanes.compactMap { $0.agent?.status }.min { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
    }

    var preferredPane: DeskPane? {
        sessionPanes.first { $0.id == activePane } ?? sessionPanes.first
    }
}

struct DeskPane: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: String
    let title: String
    let cwd: String?
    let admin: Bool?
    let agent: PaneAgent?
    let noteCount: Int?
    let profile: String?
    /// running, exited or starting (terminal panes only)
    let shell: String?
    /// The agent's recorded turns in this shell, oldest first (PCs before 1.2 send none).
    let turns: [DeskTurn]?
    /// How the PC's panel calls this agent (PCs from before 2.5 send none).
    var name: String? = nil
    var pinned: Bool? = nil

    var isTerminal: Bool { kind == "terminal" }
    /// A chat of the PC's IDE mode, with no terminal behind.
    var isIde: Bool { kind == "agent-chat" }
    var shownName: String { name ?? agent?.name ?? title }
    /// A name of its own, beyond the agent's.
    var givenName: String? { name == agent?.name ? nil : name }

    /// Shown as a conversation (the agent keeps a log the PC can read) rather than as a terminal.
    var hasChat: Bool { isIde || (agent?.hasChat == true && (profile ?? "").isEmpty) }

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
    /// It also opens as a chat of the IDE mode.
    var ide: Bool? = nil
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
        case "working": Theme.tool
        default: .secondary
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

/// What an agent is doing, close to its icon (lists push the text of a `Label` far from it).
struct StateLine: View {
    let status: String?

    var body: some View {
        if let label = AgentState.label(status) {
            HStack(spacing: 5) {
                Image(systemName: AgentState.symbol(status))
                Text(label).lineLimit(1)
            }
            .font(.caption.weight(.medium)).foregroundStyle(AgentState.color(status))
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
    var profile: String?
    var distro: String?
    var content: String?
    var root: String?
    var icon: String?
    var image: String?
    var color: String?
    var ide: Bool?
    var archived: Bool?
    var up: Bool?
    var pinned: Bool?
    var note: String?
    var seen: Int?
    var text: String?
    var images: [String]?
    var request: String?
    var option: String?
    var answers: [String: String]?
    var key: String?
    var value: String?
}

private struct NewPane: Decodable, Sendable { let pane: String }
private struct CreatedProject: Decodable, Sendable { let space: String }

/// The terminal view of the PC, refreshed while it is on screen.
@MainActor
final class DeskModel: ObservableObject {
    let client: MobileClient
    @Published private(set) var layout: DeskLayout?
    @Published var problem: String?
    @Published private(set) var outdated = false
    @Published var busy = false
    @Published var actionError: String?
    private var refreshNumber = 0
    /// Titles of the agents' conversations, by pane, as the phone learns them.
    @Published var titles: [String: String] = [:]

    init(client: MobileClient) { self.client = client }

    func refresh() async {
        refreshNumber += 1
        let number = refreshNumber
        do {
            let next: DeskLayout = try await client.request("terminals")
            guard !Task.isCancelled, number == refreshNumber else { return }
            if next != layout { layout = next }
            problem = nil
            outdated = false
        } catch {
            guard !Task.isCancelled, number == refreshNumber else { return }
            if let failure = error as? ConnectionError, failure.isOutdatedComputer {
                outdated = true
            } else {
                problem = readableError(error)
            }
        }
    }

    /// Names an agent as the PC does: its tab too, when it is alone there.
    func rename(pane: String, tab: String, to name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        await run(layout?.manage == true ? TerminalCommand(op: "renamePane", pane: pane, name: clean) : TerminalCommand(op: "rename", tab: tab, name: clean))
    }

    /// Returns the id of a new project or pane once the desktop has accepted the action.
    @discardableResult
    func run(_ command: TerminalCommand) async -> String? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            if command.op == "newProject" {
                let created: CreatedProject = try await client.request("terminal_command", body: command)
                await refresh()
                return created.space
            }
            if ["new", "newNote", "ssh", "wsl"].contains(command.op) {
                let created: NewPane = try await client.request("terminal_command", body: command)
                await refresh()
                return created.pane
            }
            let _: Acknowledgement = try await client.request("terminal_command", body: command)
            await refresh()
        } catch {
            actionError = readableError(error)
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
    @State private var renamingPane: PaneRef?
    @State private var deleting: DeskSpace?
    @AppStorage("projects.archive.open") private var archiveOpen = false
    @State private var editor: ProjectEditor?
    @State private var expanded: Set<String> = []
    @State private var loadedProjects = false
    @State private var search = ""
    /// A shell the phone asked for, opened as soon as the PC lists it.
    @State private var awaiting: String?
    let hub: MachineHub
    let machines: [(id: String, name: String)]
    let machine: String
    let choose: (String) -> Void
    let attention: (Int) -> Void

    init(hub: MachineHub, machines: [(id: String, name: String)], machine: String, choose: @escaping (String) -> Void, attention: @escaping (Int) -> Void) {
        self.hub = hub
        self.machines = machines
        self.machine = machine
        self.choose = choose
        _desk = StateObject(wrappedValue: DeskModel(client: hub.client))
        self.attention = attention
    }

    private var polling: Bool { phase == .active }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                content
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(12)
            .nightList()
            .navigationTitle("Código")
            .searchable(text: $search, prompt: "Buscar")
            .navigationDestination(for: NotebookRoute.self) { route in
                NotebookScreen(client: desk.client, route: route, edits: desk.layout?.manage == true)
            }
            .sheet(item: $editor) { draft in
                ProjectEditorView(hub: hub, editor: draft, save: submit)
            }
            .alert("No se pudo completar la acción", isPresented: Binding(
                get: { desk.actionError != nil }, set: { if !$0 { desk.actionError = nil } }
            )) {
                Button("Aceptar", role: .cancel) {}
            } message: { Text(desk.actionError ?? "") }
            .navigationDestination(for: ProjectRoute.self) { route in
                ProjectScreen(desk: desk, route: route, path: $path)
            }
            .navigationDestination(for: TerminalRoute.self) { route in
                let pane = desk.layout?.tab(route.tab)?.panes.first { $0.id == route.pane }
                Group {
                    if pane?.isIde == true || (!route.terminal && pane?.hasChat == true) {
                        ChatScreen(desk: desk, route: route, path: $path)
                    } else {
                        TerminalScreen(desk: desk, route: route, path: $path)
                    }
                }
                .id(route)
            }
            .toolbar {
                if machines.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            ForEach(machines, id: \.id) { item in
                                Button(item.name, systemImage: item.id == machine ? "checkmark" : "desktopcomputer") { choose(item.id) }
                            }
                        } label: { Image(systemName: "desktopcomputer").accessibilityLabel("Elegir computadora") }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { newMenu }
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
                if !loadedProjects, let layout, let first = layout.spaces.first(where: { $0.active == true }) ?? layout.spaces.first ?? layout.boards.first {
                    expanded.insert(first.id)
                    loadedProjects = true
                }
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
            .alert("Renombrar agente", isPresented: Binding(get: { renamingPane != nil }, set: { if !$0 { renamingPane = nil } })) {
                TextField("Nombre", text: $newName)
                Button("Guardar") {
                    if let item = renamingPane { Task { await desk.rename(pane: item.pane.id, tab: item.tab.id, to: newName) } }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("¿Eliminar \(deleting?.name ?? "el proyecto")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Eliminar proyecto", role: .destructive) {
                    if let space = deleting { Task { await desk.run(TerminalCommand(op: "deleteSpace", space: space.id)) } }
                }
            } message: {
                Text("Se cierran sus terminales y agentes y se borran sus blocs de notas en Maquina. Los archivos de la carpeta no se tocan.")
            }
            .confirmationDialog("¿Cerrar \(closing?.name ?? "la pestaña")?", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }), titleVisibility: .visible) {
                Button("Cerrar pestaña", role: .destructive) {
                    if let tab = closing { Task { await desk.run(TerminalCommand(op: "close", tab: tab.id)) } }
                }
            } message: {
                Text(closing?.notePanes.isEmpty == false
                     ? "Se cerrará la pestaña en la PC y se eliminarán sus blocs de notas. También se detendrán sus terminales."
                     : "Se cierran sus shells en la PC y lo que esté corriendo en ellas.")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if desk.outdated {
            ContentUnavailableView("Actualiza Maquina en la PC", systemImage: "arrow.down.circle",
                                   description: Text("Esta versión de Maquina en el ordenador todavía no comparte la terminal con el iPhone."))
        } else if let layout = desk.layout {
            if let problem = desk.problem { ProblemLabel(problem) }
            if search.isEmpty {
                if !layout.needsYou.isEmpty { shortcuts("Te necesitan", layout.needsYou) }
                if !layout.finished.isEmpty { shortcuts("Terminaron", layout.finished) }
            }
            let found = (layout.spaces + layout.boards).filter { matches($0, in: layout) }
            let projects = found.filter { $0.archived != true }
            let archived = found.filter { $0.archived == true }
            if projects.isEmpty {
                if !search.isEmpty, archived.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if layout.projects, archived.isEmpty {
                    Button { editor = .project } label: {
                        Label("Crear mi primer proyecto", systemImage: "folder.badge.plus")
                    }
                } else if archived.isEmpty {
                    ContentUnavailableView("Sin espacios de terminal", systemImage: "terminal",
                                           description: Text("Crea un espacio de terminal en Maquina para usarlo desde el iPhone."))
                }
            }
            ForEach(projects) { space in
                project(space, layout: layout)
            }
            if !archived.isEmpty {
                Section {
                    Button { withAnimation(.snappy) { archiveOpen.toggle() } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "archivebox").frame(width: 28)
                            Text("Archivados").font(.headline)
                            Text("\(archived.count)").foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                                .rotationEffect(.degrees(archiveOpen || !search.isEmpty ? 90 : 0)).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(archiveOpen ? "Desplegado" : "Contraído")
                }
                .nightRow()
                if archiveOpen || !search.isEmpty {
                    ForEach(archived) { space in project(space, layout: layout) }
                }
            }
        } else if let problem = desk.problem {
            ProblemLabel(problem)
        } else {
            ProgressView("Cargando proyectos…").frame(maxWidth: .infinity).nightRow()
        }
    }

    private func matches(_ space: DeskSpace, in layout: DeskLayout) -> Bool {
        search.isEmpty || space.name.localizedStandardContains(search)
            || space.root?.localizedStandardContains(search) == true
            || space.notebooks?.contains(where: { $0.title.localizedStandardContains(search) }) == true
            || layout.tabs.contains { tab in
                tab.space == space.id && (tab.name.localizedStandardContains(search) || tab.panes.contains {
                    $0.shownName.localizedStandardContains(search) || $0.title.localizedStandardContains(search) || $0.agent?.name.localizedStandardContains(search) == true
                        || $0.profile?.localizedStandardContains(search) == true
                })
            }
    }

    private func shortcuts(_ title: String, _ items: [PaneRef]) -> some View {
        Section(title) {
            ForEach(items) { item in
                NavigationLink(value: TerminalRoute(tab: item.tab.id, pane: item.pane.id)) {
                    agentRow(item.tab, item.pane)
                }
            }
        }
        .nightRow()
    }

    private func project(_ space: DeskSpace, layout: DeskLayout) -> some View {
        let tabs = layout.tabs.filter { $0.space == space.id && (!$0.sessionPanes.isEmpty || !$0.notePanes.isEmpty) }
        let open = tabs.filter { !$0.parked }
        let visible = open.filter(\.pinned) + open.filter { !$0.pinned } + tabs.filter(\.parked)
        let opened = !search.isEmpty || expanded.contains(space.id)
        let shells = tabs.reduce(0) { $0 + $1.terminalPanes.count }
        let chats = tabs.reduce(0) { $0 + $1.panes.filter(\.isIde).count }
        let notes = tabs.flatMap(\.notePanes).reduce(0) { $0 + ($1.noteCount ?? 1) }
            + (space.notebooks ?? []).reduce(0) { $0 + $1.noteCount }
        return Section {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) {
                        if opened { expanded.remove(space.id) } else { expanded.insert(space.id) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        ProjectPicture(space: space)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(space.name).font(.headline).lineLimit(1).minimumScaleFactor(0.85)
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                                    .rotationEffect(.degrees(opened ? 90 : 0)).foregroundStyle(.tertiary)
                            }
                            summary(shells: shells, chats: chats, notes: notes)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!search.isEmpty)
                .accessibilityValue(opened ? "Desplegado" : "Contraído")
                .contextMenu { if layout.manage { management(space) } }
                if !space.isBoard || layout.manage {
                    // one button: with large text, the name needs the room
                    Menu {
                        Section(space.root ?? "") { if !space.isBoard { actions(space, layout: layout) } }
                        if layout.manage { Section { management(space) } }
                    } label: {
                        Image(systemName: "ellipsis").font(.headline).frame(width: 40, height: 44).contentShape(Rectangle())
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Opciones de \(space.name)")
                    .disabled(desk.busy)
                }
            }
            .padding(.vertical, 2)
            if opened {
                ForEach(visible) { tab in
                    if tab.sessionPanes.count > 1 {
                        ForEach(tab.sessionPanes) { pane in paneRow(tab, pane) }
                    } else if !tab.sessionPanes.isEmpty {
                        tabRow(tab)
                    }
                    ForEach(tab.notePanes) { pane in
                        notebookLink(space: space, id: pane.id, title: tab.notePanes.count == 1 ? tab.name : pane.title,
                                     count: pane.noteCount ?? 1)
                    }
                }
                ForEach(space.notebooks ?? []) { notebook in
                    notebookLink(space: space, id: notebook.id, title: notebook.title, count: notebook.noteCount)
                }
                if !space.isBoard {
                    Menu { actions(space, layout: layout) } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "plus").font(.headline).frame(width: 40, height: 40)
                                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                            Text("Añadir").font(.headline)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Añadir a \(space.name)")
                    .disabled(desk.busy)
                }
            }
        }
        .nightRow()
    }

    /// What the PC's panel does with a project.
    @ViewBuilder
    private func management(_ space: DeskSpace) -> some View {
        Button("Editar", systemImage: "pencil") { editor = .edit(space) }
        if !space.isBoard {
            Button("Mover arriba", systemImage: "arrow.up") { Task { await desk.run(TerminalCommand(op: "moveSpace", space: space.id, up: true)) } }
            Button("Mover abajo", systemImage: "arrow.down") { Task { await desk.run(TerminalCommand(op: "moveSpace", space: space.id, up: false)) } }
            let archived = space.archived == true
            Button(archived ? "Sacar del archivo" : "Archivar", systemImage: archived ? "tray.and.arrow.up" : "archivebox") {
                Task { await desk.run(TerminalCommand(op: "archiveSpace", space: space.id, archived: !archived)) }
            }
            Divider()
            Button("Eliminar", systemImage: "trash", role: .destructive) { deleting = space }
        }
    }

    /// What a project holds, in one short line at any text size.
    @ViewBuilder
    private func summary(shells: Int, chats: Int, notes: Int) -> some View {
        if shells + chats + notes == 0 {
            Text("Vacío").font(.caption).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 10) {
                count(shells, "terminal", shells == 1 ? "1 terminal" : "\(shells) terminales")
                count(chats, "bubble.left", chats == 1 ? "1 chat" : "\(chats) chats")
                count(notes, "note.text", notes == 1 ? "1 nota" : "\(notes) notas")
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func count(_ number: Int, _ symbol: String, _ spoken: String) -> some View {
        if number > 0 {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                Text("\(number)")
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        }
    }

    private func notebookLink(space: DeskSpace, id: String, title: String, count: Int) -> some View {
        NavigationLink(value: NotebookRoute(space: space.id, pane: id, title: title)) {
            HStack(spacing: 13) {
                Image(systemName: "note.text").font(.title3).foregroundStyle(Theme.warn)
                    .frame(width: 40, height: 40).background(Theme.warn.opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(count == 1 ? "1 nota" : "\(count) notas").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
        }
    }

    @ViewBuilder
    private func tabRow(_ tab: DeskTab) -> some View {
        let row = HStack(spacing: 13) {
            AgentIcon(agent: tab.sessionPanes.compactMap(\.agent).first?.id, size: 19)
                .foregroundStyle(tab.parked ? Color.secondary : Color.accentColor)
                .frame(width: 40, height: 40)
                .background((tab.parked ? Color.secondary : Color.accentColor).opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(tab.preferredPane?.givenName ?? tab.name).font(.headline).lineLimit(1)
                    if tab.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Fijada") }
                    if tab.parked { Text("Aparcada").font(.caption2.weight(.semibold)).foregroundStyle(.secondary) }
                }
                Text(subtitle(tab)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                StateLine(status: tab.agentStatus)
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
            Button("Renombrar", systemImage: "pencil") { rename(tab) }.tint(.blue)
        }
        .swipeActions(edge: .leading) {
            if tab.parked {
                Button("Recuperar", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: tab.id)) } }.tint(.teal)
            } else {
                Button("Aparcar", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: tab.id)) } }.tint(.gray)
            }
        }
        .contextMenu {
            Button("Renombrar", systemImage: "pencil") { rename(tab) }
            if desk.layout?.manage == true, let pane = tab.preferredPane, pane.agent != nil { pinButton(pane) }
            if tab.parked {
                Button("Recuperar", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: tab.id)) } }
            } else {
                Button("Aparcar", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: tab.id)) } }
            }
            Button("Cerrar pestaña", systemImage: "xmark", role: .destructive) { closing = tab }
        }
    }

    private func rename(_ tab: DeskTab) {
        newName = tab.preferredPane?.givenName ?? tab.name
        if let pane = tab.preferredPane { renamingPane = PaneRef(tab: tab, pane: pane) } else { renaming = tab }
    }

    private func pinButton(_ pane: DeskPane) -> some View {
        Button(pane.pinned == true ? "Quitar de fijados" : "Fijar arriba", systemImage: pane.pinned == true ? "pin.slash" : "pin") {
            Task { await desk.run(TerminalCommand(op: "pinPane", pane: pane.id, pinned: pane.pinned != true)) }
        }
    }

    /// A pane of a split tab, on its own row: every agent is one tap away.
    private func paneRow(_ tab: DeskTab, _ pane: DeskPane) -> some View {
        NavigationLink(value: TerminalRoute(tab: tab.id, pane: pane.id)) {
            HStack(spacing: 13) {
                AgentIcon(agent: pane.agent?.id, size: 19)
                    .foregroundStyle(tab.parked ? Color.secondary : Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background((tab.parked ? Color.secondary : Color.accentColor).opacity(0.13), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(pane.shownName).font(.headline).lineLimit(1)
                        if pane.pinned == true { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Fijada") }
                    }
                    Text("\(tab.name)\(pane.folder.isEmpty ? "" : " · \(pane.folder)")\(tab.parked ? " · Aparcada" : "")").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    StateLine(status: pane.agent?.status)
                }
            }
            .padding(.vertical, 3)
        }
        .swipeActions(edge: .trailing) {
            Button("Renombrar", systemImage: "pencil") { newName = pane.shownName; renamingPane = PaneRef(tab: tab, pane: pane) }.tint(.blue)
        }
        .contextMenu {
            Button("Renombrar", systemImage: "pencil") { newName = pane.shownName; renamingPane = PaneRef(tab: tab, pane: pane) }
            if desk.layout?.manage == true, pane.agent != nil { pinButton(pane) }
            Button("Renombrar la pestaña", systemImage: "rectangle.on.rectangle") { newName = tab.name; renaming = tab }
            if tab.parked {
                Button("Recuperar pestaña", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: tab.id)) } }
            } else {
                Button("Aparcar pestaña", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: tab.id)) } }
            }
            Button("Cerrar panel", systemImage: "rectangle.badge.xmark", role: .destructive) { Task { await desk.run(TerminalCommand(op: "closePane", pane: pane.id)) } }
            Button("Cerrar pestaña", systemImage: "xmark", role: .destructive) { closing = tab }
        }
    }

    private func agentRow(_ tab: DeskTab, _ pane: DeskPane) -> some View {
        HStack(spacing: 13) {
            AgentIcon(agent: pane.agent?.id, size: 19)
                .foregroundStyle(AgentState.color(pane.agent?.status))
                .frame(width: 40, height: 40)
                .background(AgentState.color(pane.agent?.status).opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.shownName).font(.headline).lineLimit(1)
                Text(place(tab, pane)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }

    /// Where an agent is: its project, and its tab when that has a name of its own.
    private func place(_ tab: DeskTab, _ pane: DeskPane) -> String {
        let project = desk.layout?.spaces.first { $0.id == tab.space }?.name
        return [project, tab.name == pane.shownName ? nil : tab.name].compactMap { $0 }.joined(separator: " · ")
    }

    private func subtitle(_ tab: DeskTab) -> String {
        let shells = tab.sessionPanes
        var parts: [String] = []
        if let agent = shells.compactMap(\.agent).first { parts.append(agent.name) }
        if shells.first?.isIde == true { parts.append("Modo IDE") }
        if let profile = shells.first?.profile { parts.append(profile) }
        if let folder = shells.first?.folder, !folder.isEmpty { parts.append(folder) }
        if shells.count > 1 { parts.append("\(shells.count) terminales") }
        if shells.contains(where: { $0.shell == "exited" }) { parts.append("shell cerrada") }
        return parts.isEmpty ? "Terminal" : parts.joined(separator: " · ")
    }

    private var newMenu: some View {
        Menu {
            if let layout = desk.layout {
                if layout.projects {
                    Button("Nuevo proyecto", systemImage: "folder.badge.plus") { editor = .project }
                }
                ForEach(layout.spaces.filter { $0.archived != true }) { space in
                    Menu(space.name, systemImage: "folder") { actions(space, layout: layout) }
                }
            }
        } label: {
            Image(systemName: "plus").accessibilityLabel("Añadir proyecto, terminal o nota")
        }
        .disabled(desk.busy || desk.layout == nil)
    }

    @ViewBuilder
    private func actions(_ space: DeskSpace, layout: DeskLayout) -> some View {
        Button("Nueva terminal", systemImage: "terminal") {
            Task { await launch(TerminalCommand(op: "new", space: space.id)) }
        }
        if layout.projects {
            Button("Nueva nota", systemImage: "square.and.pencil") { editor = .note(space) }
            RemoteTerminalActions(layout: layout, space: space.id, launch: launch)
        }
        if !layout.agents.isEmpty {
            Menu("Agente", systemImage: "sparkles") {
                ForEach(layout.agents) { agent in
                    Menu(agent.label) {
                        Button("En la terminal", systemImage: "terminal") {
                            Task { await launch(TerminalCommand(op: "new", space: space.id, agent: agent.id)) }
                        }
                        if agent.ide == true {
                            Button("Modo IDE (chat)", systemImage: "bubble.left.and.text.bubble.right") {
                                Task { await launch(TerminalCommand(op: "new", space: space.id, agent: agent.id, ide: true)) }
                            }
                        }
                        Button("Worktree nuevo", systemImage: "arrow.triangle.branch") {
                            Task { await launch(TerminalCommand(op: "new", space: space.id, agent: agent.id, worktree: true)) }
                        }
                    }
                }
            }
        }
    }

    private func submit(_ command: TerminalCommand) async throws {
        if command.op == "editSpace" {
            await desk.run(command)
            if let message = desk.actionError {
                desk.actionError = nil
                throw ConnectionError.server(message, status: 409)
            }
            return
        }
        guard let result = await desk.run(command) else {
            let message = desk.actionError ?? "Maquina está ocupada. Prueba de nuevo."
            desk.actionError = nil
            throw ConnectionError.server(message, status: 409)
        }
        search = ""
        if command.op == "newProject" {
            expanded.insert(result)
        } else if let space = command.space {
            expanded.insert(space)
            if command.op == "newNote" {
                path.append(NotebookRoute(space: space, pane: result, title: command.name ?? "Nota"))
            }
        }
    }

    private func launch(_ command: TerminalCommand) async {
        guard let pane = await desk.run(command) else { return }
        if let space = command.space { expanded.insert(space) }
        search = ""
        awaiting = pane
        openAwaitedPane(in: desk.layout)
    }

    private func openAwaitedPane(in layout: DeskLayout?) {
        guard let awaiting, let layout,
              let tab = layout.tabs.first(where: { $0.panes.contains { $0.id == awaiting } }) else { return }
        self.awaiting = nil
        path.append(TerminalRoute(tab: tab.id, pane: awaiting))
    }
}
