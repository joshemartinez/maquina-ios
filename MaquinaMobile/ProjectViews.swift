import SwiftUI

// MARK: - What the PC answers about a project

struct GitStatus: Decodable, Sendable, Equatable {
    let isRepo: Bool
    let branch: String
    let detached: Bool
    let upstream: String?
    let ahead: Int
    let behind: Int
    let files: [GitFile]
    let folder: String?
    let operation: String?
}

struct GitFile: Decodable, Identifiable, Hashable, Sendable {
    let path: String
    let index: String
    let worktree: String
    let staged: Bool
    let unstaged: Bool
    let untracked: Bool
    let conflicted: Bool
    let added: Int?
    let removed: Int?
    var id: String { path }

    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
    var folder: String {
        let parts = path.split(separator: "/")
        return parts.count > 1 ? parts.dropLast().joined(separator: "/") : ""
    }
    /// One letter for the change: A, M, D, R, U (conflict) or ? (new, not tracked).
    var letter: String {
        if conflicted { return "U" }
        if untracked { return "?" }
        let meaningful = [worktree, index].first { !$0.isEmpty && $0 != "." && $0 != " " }
        return meaningful.map { String($0.prefix(1)) } ?? "M"
    }
}

private struct PaneRequest: Encodable, Sendable { let id: String }
private struct DiffRequest: Encodable, Sendable {
    let id: String
    let path: String
    let turn: String?
}
private struct FilesRequest: Encodable, Sendable {
    let id: String
    let path: String
}
private struct DiffReply: Decodable, Sendable { let diff: String }

struct FolderListing: Decodable, Sendable {
    let root: String
    let path: String
    let truncated: Bool
    let entries: [FolderEntry]
}

struct FolderEntry: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let dir: Bool
    let size: Int64
    var id: String { name }
}

private struct FileContents: Decodable, Sendable {
    let text: String?
    let binary: Bool?
    let size: Int64
    let truncated: Bool?
}

/// The repository of an agent's shell, refreshed when asked.
@MainActor
final class ProjectModel: ObservableObject {
    @Published private(set) var git: GitStatus?
    @Published var problem: String?
    let client: MobileClient
    let pane: String

    init(client: MobileClient, pane: String) {
        self.client = client
        self.pane = pane
    }

    func refresh() {
        Task { await load() }
    }

    func load() async {
        do {
            git = try await client.request("project_git", body: PaneRequest(id: pane))
            problem = nil
        } catch {
            problem = readableError(error)
        }
    }
}

// MARK: - Routes inside a project

enum ProjectRoute: Hashable {
    case git(tab: String, pane: String)
    case diff(tab: String, pane: String, path: String, turn: String?)
    case files(tab: String, pane: String, path: String)
    case file(tab: String, pane: String, path: String)
    case checks(tab: String, pane: String)
    case turn(tab: String, pane: String, turn: String)
}

struct ProjectScreen: View {
    @ObservedObject var desk: DeskModel
    let route: ProjectRoute
    @Binding var path: NavigationPath

    var body: some View {
        switch route {
        case let .git(tab, pane): GitChangesView(desk: desk, tab: tab, pane: pane, path: $path)
        case let .diff(_, pane, file, turn): DiffScreen(client: desk.client, pane: pane, path: file, turn: turn)
        case let .files(tab, pane, folder): FolderView(client: desk.client, tab: tab, pane: pane, folder: folder, path: $path)
        case let .file(_, pane, file): FileScreen(client: desk.client, pane: pane, path: file)
        case let .checks(tab, pane): ChecksView(desk: desk, tab: tab, pane: pane)
        case let .turn(tab, pane, turn): TurnChangesView(desk: desk, tab: tab, pane: pane, turnId: turn, path: $path)
        }
    }
}

private func lineCounts(added: Int?, removed: Int?) -> some View {
    HStack(spacing: 4) {
        if let added { Text("+\(added)").foregroundStyle(Theme.good) }
        if let removed { Text("−\(removed)").foregroundStyle(Theme.bad) }
    }
    .font(.ui(.caption, .medium).monospacedDigit())
}

private func letterColor(_ letter: String) -> Color {
    switch letter {
    case "A", "?": Theme.good
    case "D": Theme.bad
    case "U": Theme.warn
    case "R": Theme.accent
    default: .yellow
    }
}

private func fileRow(name: String, folder: String, letter: String, added: Int?, removed: Int?) -> some View {
    HStack(spacing: 10) {
        Text(letter)
            .font(.ui(.caption, .heavy, mono: true))
            .foregroundStyle(letterColor(letter))
            .frame(width: 22, height: 22)
            .background(letterColor(letter).opacity(0.15), in: Theme.shape(6))
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.ui(.body)).lineLimit(1)
            if !folder.isEmpty { Text(folder).font(.ui(.caption)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.head) }
        }
        Spacer(minLength: 8)
        lineCounts(added: added, removed: removed)
    }
}

// MARK: - Source control

struct GitChangesView: View {
    @ObservedObject var desk: DeskModel
    let tab: String
    let pane: String
    @Binding var path: NavigationPath
    @StateObject private var model: ProjectModel

    init(desk: DeskModel, tab: String, pane: String, path: Binding<NavigationPath>) {
        self.desk = desk
        self.tab = tab
        self.pane = pane
        _path = path
        _model = StateObject(wrappedValue: ProjectModel(client: desk.client, pane: pane))
    }

    var body: some View {
        List {
            if let problem = model.problem {
                IconLabel(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warn)
            }
            if let git = model.git {
                if !git.isRepo {
                    Blank("Sin repositorio git", systemImage: "arrow.triangle.branch",
                                           description: Text("La carpeta de esta terminal no está bajo control de versiones."))
                } else {
                    Section {
                        LabeledContent("Rama", value: git.detached ? "(sin rama)" : git.branch)
                        if let upstream = git.upstream {
                            LabeledContent("Remota", value: upstream)
                            if git.ahead > 0 || git.behind > 0 {
                                LabeledContent("Sincronía", value: "↑\(git.ahead)  ↓\(git.behind)")
                            }
                        }
                        if let operation = git.operation, !operation.isEmpty {
                            IconLabel("Hay un \(operation) en curso", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warn)
                        }
                    }
                    let conflicts = git.files.filter(\.conflicted)
                    let staged = git.files.filter { $0.staged }
                    let changed = git.files.filter { ($0.unstaged || $0.untracked) && !$0.conflicted }
                    if git.files.isEmpty {
                        Blank("Todo confirmado", systemImage: "checkmark.circle", description: Text("No hay cambios sin confirmar."))
                    }
                    section("Conflictos", conflicts)
                    section("Preparados", staged)
                    section("Cambios", changed)
                }
            } else if model.problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .pageList()
        .navigationTitle("Control de código")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
        .task { await model.load() }
    }

    @ViewBuilder
    private func section(_ title: String, _ files: [GitFile]) -> some View {
        if !files.isEmpty {
            Section(titled: "\(title) · \(files.count)") {
                ForEach(files) { file in
                    NavigationLink(value: ProjectRoute.diff(tab: tab, pane: pane, path: file.path, turn: nil)) {
                        fileRow(name: file.name, folder: file.folder, letter: file.letter, added: file.added, removed: file.removed)
                    }
                }
            }
        }
    }
}

// MARK: - A diff

struct DiffScreen: View {
    let client: MobileClient
    let pane: String
    let path: String
    let turn: String?
    @State private var lines: [DiffLine]?
    @State private var problem: String?

    var body: some View {
        Group {
            if let lines {
                if lines.isEmpty {
                    Blank("Sin diferencias", systemImage: "equal.circle")
                } else {
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines) { line in
                                Text(line.text.isEmpty ? " " : line.text)
                                    .font(.ui(.caption, mono: true))
                                    .foregroundStyle(line.color)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(line.background)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            } else if let problem {
                Blank("No se pudo cargar", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(path.split(separator: "/").last.map(String.init) ?? path)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                let reply: DiffReply = try await client.request("project_diff", body: DiffRequest(id: pane, path: path, turn: turn))
                lines = DiffLine.parse(reply.diff)
            } catch {
                problem = readableError(error)
            }
        }
    }
}

struct DiffLine: Identifiable, Hashable {
    let id: Int
    let text: String
    let kind: Character

    static func parse(_ diff: String) -> [DiffLine] {
        let skipped = ["diff --git", "index ", "--- ", "+++ ", "new file mode", "deleted file mode", "similarity", "rename "]
        return diff.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { line in !skipped.contains { line.hasPrefix($0) } }
            .prefix(6_000)
            .enumerated()
            .map { index, line in DiffLine(id: index, text: line.replacingOccurrences(of: "\r", with: ""), kind: line.first ?? " ") }
            .filter { !($0.id == 0 && $0.text.isEmpty) }
    }

    var color: Color {
        switch kind {
        case "+": Theme.good
        case "-": Theme.bad
        case "@": Theme.accent
        default: Theme.text.opacity(0.85)
        }
    }

    var background: Color {
        switch kind {
        case "+": Theme.good.opacity(0.13)
        case "-": Theme.bad.opacity(0.13)
        case "@": Theme.accent.opacity(0.10)
        default: .clear
        }
    }
}

// MARK: - Files

struct FolderView: View {
    let client: MobileClient
    let tab: String
    let pane: String
    let folder: String
    @Binding var path: NavigationPath
    @State private var listing: FolderListing?
    @State private var problem: String?

    var body: some View {
        List {
            if let problem {
                IconLabel(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warn)
            }
            if let listing {
                ForEach(listing.entries) { entry in
                    let child = folder.isEmpty ? entry.name : "\(folder)/\(entry.name)"
                    NavigationLink(value: entry.dir ? ProjectRoute.files(tab: tab, pane: pane, path: child) : ProjectRoute.file(tab: tab, pane: pane, path: child)) {
                        HStack(spacing: 12) {
                            Icon(entry.dir ? "folder.fill" : "doc.text")
                                .foregroundStyle(entry.dir ? Theme.accent : Theme.muted)
                                .frame(width: 22)
                            Text(entry.name).lineLimit(1)
                            Spacer()
                            if !entry.dir {
                                Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                                    .font(.ui(.caption)).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                if listing.truncated {
                    Text("Hay más elementos de los que se muestran.").font(.ui(.footnote)).foregroundStyle(Theme.muted)
                }
            } else if problem == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .pageList()
        .navigationTitle(folder.isEmpty ? (listing?.root ?? "Archivos") : (folder.split(separator: "/").last.map(String.init) ?? folder))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            listing = try await client.request("project_files", body: FilesRequest(id: pane, path: folder))
            problem = nil
        } catch {
            problem = readableError(error)
        }
    }
}

struct FileScreen: View {
    let client: MobileClient
    let pane: String
    let path: String
    @State private var contents: FileContents?
    @State private var problem: String?

    var body: some View {
        Group {
            if let contents {
                if contents.binary == true {
                    Blank("Archivo binario", systemImage: "doc",
                                           description: Text(ByteCountFormatter.string(fromByteCount: contents.size, countStyle: .file)))
                } else {
                    let lines = (contents.text ?? "").components(separatedBy: "\n")
                    ScrollView([.vertical, .horizontal]) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { number, line in
                                HStack(alignment: .top, spacing: 10) {
                                    Text("\(number + 1)")
                                        .foregroundStyle(Theme.faint)
                                        .frame(minWidth: 34, alignment: .trailing)
                                    Text(line.replacingOccurrences(of: "\r", with: "").isEmpty ? " " : line.replacingOccurrences(of: "\r", with: ""))
                                }
                                .font(.ui(.caption, mono: true))
                                .padding(.horizontal, 8)
                            }
                            if contents.truncated == true {
                                Text("… el archivo sigue; se muestra el principio.").font(.ui(.footnote)).foregroundStyle(Theme.muted).padding(10)
                            }
                        }
                        .textSelection(.enabled)
                        .padding(.vertical, 8)
                    }
                }
            } else if let problem {
                Blank("No se pudo abrir", systemImage: "exclamationmark.triangle", description: Text(problem))
            } else {
                ProgressView()
            }
        }
        .navigationTitle(path.split(separator: "/").last.map(String.init) ?? path)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                contents = try await client.request("project_file", body: FilesRequest(id: pane, path: path))
            } catch {
                problem = readableError(error)
            }
        }
    }
}

// MARK: - Checks and turns

@MainActor
private func turnsOf(_ desk: DeskModel, tab: String, pane: String) -> [DeskTurn] {
    desk.layout?.tab(tab)?.panes.first { $0.id == pane }?.turns ?? []
}

private func ago(_ ms: Double) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return formatter.localizedString(for: Date(timeIntervalSince1970: ms / 1000), relativeTo: Date())
}

struct ChecksView: View {
    @ObservedObject var desk: DeskModel
    let tab: String
    let pane: String

    var body: some View {
        let checked = turnsOf(desk, tab: tab, pane: pane).filter { $0.check != nil }.reversed()
        List {
            if checked.isEmpty {
                Blank("Sin comprobaciones", systemImage: "checklist",
                                       description: Text("Elige en Maquina el comando de comprobación del proyecto (pruebas, tipos…) y se ejecutará cada vez que el agente termine un turno."))
            }
            ForEach(Array(checked)) { turn in
                if let check = turn.check { CheckRow(check: check, turn: turn) }
            }
        }
        .pageList()
        .navigationTitle("Checks")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await desk.refresh() }
    }
}

private struct CheckRow: View {
    let check: TurnCheck
    let turn: DeskTurn
    @State private var expanded = false

    private var look: (String, Color, String) {
        switch check.status {
        case "passed": ("checkmark.circle.fill", Theme.good, "Pasó")
        case "failed": ("xmark.circle.fill", Theme.bad, check.code.map { "Falló (código \($0))" } ?? "Falló")
        case "running": ("clock.fill", Theme.accent, "Ejecutándose")
        case "error": ("exclamationmark.triangle.fill", Theme.warn, "No se pudo ejecutar")
        default: ("minus.circle", Theme.muted, "Omitida")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Icon(look.0).foregroundStyle(look.1).font(.ui(.title3))
                VStack(alignment: .leading, spacing: 2) {
                    Text(check.command.isEmpty ? "Comprobación" : check.command).font(.ui(.body, mono: true)).lineLimit(1)
                    Text("\(look.2) · \(ago(check.at))").font(.ui(.caption)).foregroundStyle(Theme.muted)
                }
            }
            if let note = check.note, !note.isEmpty {
                Text(note).font(.ui(.caption)).foregroundStyle(Theme.muted)
            }
            if let excerpt = check.excerpt, !excerpt.isEmpty {
                Button(expanded ? "Ocultar salida" : "Ver salida") { withAnimation(.snappy) { expanded.toggle() } }
                    .font(.ui(.caption, .strong))
                if expanded {
                    ScrollView(.horizontal) {
                        Text(excerpt).font(.ui(.caption2, mono: true)).textSelection(.enabled)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct TurnChangesView: View {
    @ObservedObject var desk: DeskModel
    let tab: String
    let pane: String
    let turnId: String
    @Binding var path: NavigationPath

    var body: some View {
        let turn = turnsOf(desk, tab: tab, pane: pane).first { $0.id == turnId }
        List {
            if let turn {
                Section {
                    HStack {
                        Text(turn.changedFiles == 1 ? "1 archivo" : "\(turn.changedFiles) archivos")
                        Spacer()
                        lineCounts(added: turn.added, removed: turn.removed)
                    }
                    Text("Terminado \(ago(turn.endedAt))").font(.ui(.caption)).foregroundStyle(Theme.muted)
                }
                Section(titled: "Archivos") {
                    ForEach(turn.files) { file in
                        NavigationLink(value: ProjectRoute.diff(tab: tab, pane: pane, path: file.path, turn: turn.id)) {
                            fileRow(name: file.name, folder: file.folder, letter: file.status, added: file.added, removed: file.removed)
                        }
                    }
                    if turn.changedFiles > turn.files.count {
                        Text("Y \(turn.changedFiles - turn.files.count) más en la PC.").font(.ui(.footnote)).foregroundStyle(Theme.muted)
                    }
                }
                if let check = turn.check {
                    Section(titled: "Comprobación") { CheckRow(check: check, turn: turn) }
                }
            } else {
                Blank("Este turno ya no está en la PC", systemImage: "clock.arrow.circlepath")
            }
        }
        .pageList()
        .navigationTitle("Cambios del turno")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Side panel of a conversation

enum SideDestination {
    case project(ProjectRoute)
    case tab(TerminalRoute)
}

/// Slides in from the right: the project (branch, source control, files, checks) and the space's tabs.
struct SidePanel: View {
    @ObservedObject var desk: DeskModel
    @ObservedObject var project: ProjectModel
    let current: TerminalRoute
    let tabs: [DeskTab]
    @Binding var open: Bool
    let go: (SideDestination) -> Void
    @State private var closing: DeskTab?

    private var space: DeskSpace? {
        guard let id = desk.layout?.tab(current.tab)?.space else { return nil }
        return desk.layout?.spaces.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(project.git?.isRepo == true ? project.git?.branch ?? "" : (space?.name ?? "Proyecto"))
                    .font(.ui(.title2, .strong))
                    .lineLimit(1)
                Text(project.git?.folder ?? space?.name ?? "")
                    .font(.ui(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)
            row("Control de código", systemImage: "arrow.triangle.branch") { go(.project(.git(tab: current.tab, pane: current.pane))) }
            row("Archivos", systemImage: "folder") { go(.project(.files(tab: current.tab, pane: current.pane, path: ""))) }
            row("Checks", systemImage: "checklist") { go(.project(.checks(tab: current.tab, pane: current.pane))) }
            Divider().padding(.vertical, 12).padding(.horizontal, 20)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(tabs) { tab in tabRow(tab) }
                }
                .padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
            newTabButton
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(20)
        }
        .frame(width: 318)
        .frame(maxHeight: .infinity)
        .background(Theme.card.ignoresSafeArea())
        .confirmationDialog("¿Cerrar \(closing?.name ?? "la pestaña")?", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }), titleVisibility: .visible) {
            Button("Cerrar pestaña", role: .destructive) {
                if let tab = closing { Task { await desk.run(TerminalCommand(op: "close", tab: tab.id)) } }
            }
        } message: {
            Text("Se cierran sus shells en la PC y lo que esté corriendo en ellas.")
        }
    }

    private func row(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Icon(systemImage).font(.system(size: 19)).frame(width: 26)
                Text(title).font(.ui(.body))
                Spacer()
                Icon("chevron.right").font(.ui(.subheadline, .strong)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func tabRow(_ tab: DeskTab) -> some View {
        let pane = tab.preferredPane
        let selected = tab.id == current.tab
        let title = pane.flatMap { desk.titles[$0.id] } ?? tab.name
        return HStack(spacing: 12) {
            AgentIcon(agent: pane?.agent?.id, size: 20)
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(dotColor(pane))
                        .frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                        .offset(x: 3, y: 3)
                }
            Text(title).font(.ui(.body)).lineLimit(1)
            Spacer()
            Button {
                closing = tab
            } label: {
                Icon("xmark").font(.ui(.footnote, .strong)).foregroundStyle(Theme.muted).frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cerrar \(tab.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(selected ? Theme.soft : .clear, in: Theme.shape(10))
        .contentShape(Rectangle())
        .onTapGesture {
            guard !selected, let pane else { return }
            go(.tab(TerminalRoute(tab: tab.id, pane: pane.id)))
        }
    }

    private func dotColor(_ pane: DeskPane?) -> Color {
        switch pane?.agent?.status {
        case "blocked": Theme.warn
        case "working": Theme.accent
        case "done": Theme.good
        default: pane?.shell == "running" ? Theme.good : Theme.muted
        }
    }

    private var newTabButton: some View {
        Menu {
            Button("Terminal", systemImage: "terminal") { Task { await open(agent: nil) } }
            ForEach(desk.layout?.agents ?? []) { agent in
                Button(agent.label) { Task { await open(agent: agent.id) } }
            }
        } label: {
            IconLabel("Nueva pestaña", systemImage: "plus")
                .font(.ui(.body, .strong))
                .foregroundStyle(Theme.accentInk)
                .padding(.horizontal, 22)
                .padding(.vertical, 15)
                .background(Theme.accent, in: Theme.shape(12))
        }
        .disabled(desk.busy)
    }

    private func open(agent: String?) async {
        guard let space = space?.id,
              let pane = await desk.run(TerminalCommand(op: "new", space: space, agent: agent)) else { return }
        // the PC lists the new tab a moment later
        for _ in 0..<20 {
            if let tab = desk.layout?.tabs.first(where: { $0.panes.contains { $0.id == pane } }) {
                go(.tab(TerminalRoute(tab: tab.id, pane: pane)))
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
            await desk.refresh()
        }
    }
}
