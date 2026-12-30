import PhotosUI
import SwiftTerm
import SwiftUI
import UIKit

// MARK: - Agent marks

/// The mark of a coding agent, drawn in the text colour (a terminal glyph when the shell runs no agent).
struct AgentIcon: View {
    let agent: String?
    var size: CGFloat = 18

    private static let marks: [String: String] = [
        "claude": "claude", "codex": "codex", "gemini": "gemini", "opencode": "opencode", "agy": "antigravity",
        "vibe": "mistral", "qwen": "qwen", "kilo": "kilo", "amp": "amp", "openclaw": "openclaw", "openhands": "openhands",
        "kimi": "kimi", "kiro-cli": "kiro", "dsh": "deepseek-harness", "pi": "pi", "grok": "grok",
    ]

    /// The PC names an agent by its command or by its mark.
    private var mark: String? { agent.flatMap { Self.marks[$0] ?? (Self.marks.values.contains($0) ? $0 : nil) } }

    var body: some View {
        if let mark {
            Image("agent-\(mark)")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: agent == nil ? "terminal" : "sparkles")
                .font(.system(size: size * 0.85, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}

// MARK: - The conversation, as the PC reads it from the agent's log

struct ChatEvent: Decodable, Hashable, Sendable {
    /// user, text, tool or note
    let kind: String
    let text: String
    let tool: String?
    let at: Double
}

private struct ChatPage: Decodable, Sendable {
    let supported: Bool
    let log: String?
    let title: String?
    let start: Int?
    let events: [ChatEvent]?
    let status: String?
    let rev: String?
    let ide: IdeControls?
}

private struct ChatRead: Encodable, Sendable {
    let id: String
    let log: String?
    let have: Int
    let wait: Bool
    let rev: String?
}

/// What an IDE chat offers besides its messages: what it asks, and how it works.
struct IdeControls: Decodable, Equatable, Sendable {
    struct Choice: Decodable, Identifiable, Equatable, Sendable {
        let id: String
        let label: String
    }
    struct Ask: Decodable, Identifiable, Equatable, Sendable {
        struct Option: Decodable, Identifiable, Equatable, Sendable {
            let id: String
            let label: String
            let kind: String
        }
        struct Question: Decodable, Equatable, Sendable {
            struct Answer: Decodable, Equatable, Sendable {
                let label: String
                let description: String?
            }
            let question: String
            let header: String?
            let multiSelect: Bool?
            let options: [Answer]
        }
        let id: String
        let kind: String
        let title: String
        let description: String?
        let command: String?
        let options: [Option]
        let questions: [Question]
    }
    let asks: [Ask]
    let models: [Choice]
    let model: String?
    let modes: [Choice]
    let mode: String?
    let efforts: [Choice]
    let effort: String?
    let queued: Int
    /// Why the agent is not running
    let message: String?
}

private struct ImageUpload: Encodable, Sendable {
    let id: String
    let data: String
}

private struct SavedImage: Decodable, Sendable { let path: String }

/// What the conversation shows, in order.
enum ChatBlock: Identifiable, Hashable {
    case user(Int, ChatEvent)
    case reply(Int, [ReplyPart], start: Double, end: Double)
    case note(Int, ChatEvent)

    var id: Int {
        switch self {
        case let .user(id, _), let .reply(id, _, _, _), let .note(id, _): id
        }
    }
}

/// Inside a reply: what the agent said, and runs of things it did in between.
enum ReplyPart: Hashable {
    case text([MarkdownBlock], String)
    case activity([ChatEvent])
}

/// A message the phone sent that the agent's log does not show yet.
struct Outgoing: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let sent = Date()
}

@MainActor
final class ChatModel: ObservableObject {
    @Published private(set) var blocks: [ChatBlock] = []
    @Published private(set) var title: String?
    @Published private(set) var status = "idle"
    /// False when this agent keeps no log the PC can read: the screen shows the terminal instead.
    @Published private(set) var supported: Bool?
    @Published private(set) var loaded = false
    @Published private(set) var olderHidden = false
    @Published private(set) var gone = false
    @Published private(set) var outgoing: [Outgoing] = []
    @Published private(set) var controls: IdeControls?
    @Published var problem: String?
    let client: MobileClient
    let pane: String
    /// A chat of the PC's IDE mode: it takes messages, not keys.
    let ide: Bool
    let writer: PaneWriter
    private var events: [ChatEvent] = []
    /// Events of the conversation before the first one held here.
    private var base = 0
    private var rev: String?
    private var log: String?
    private var reader: Task<Void, Never>?

    init(client: MobileClient, pane: String, ide: Bool = false) {
        self.client = client
        self.pane = pane
        self.ide = ide
        writer = PaneWriter(client: client, pane: pane)
        writer.onError = { [weak self] message in self?.problem = message }
    }

    var working: Bool { status == "working" }

    func start() {
        guard reader == nil, !gone else { return }
        reader = Task { [weak self] in await self?.follow() }
    }

    func stop() {
        reader?.cancel()
        reader = nil
    }

    private func follow() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let page: ChatPage = try await client.request(
                    "terminal_chat", body: ChatRead(id: pane, log: log, have: base + events.count, wait: loaded, rev: rev))
                guard !Task.isCancelled else { return }
                apply(page)
                failures = 0
                problem = nil
                if page.supported == false {
                    // looked at again the next time the screen opens
                    reader = nil
                    return
                }
            } catch {
                guard !Task.isCancelled else { return }
                if let failure = error as? ConnectionError, failure.isNotFound {
                    gone = true
                    problem = "Esta terminal se cerró en la PC."
                    return
                }
                if let failure = error as? ConnectionError, failure.isOutdatedComputer {
                    supported = false
                    reader = nil
                    return
                }
                failures += 1
                problem = readableError(error)
                try? await Task.sleep(for: .seconds(min(6, failures)))
            }
        }
    }

    private func apply(_ page: ChatPage) {
        supported = page.supported
        guard page.supported else {
            loaded = true
            return
        }
        if let status = page.status {
            // an agent that was working and stops has finished its reply
            if self.status == "working" && status != "working" { KeySounds.shared.agentDone() }
            self.status = status
        }
        if let title = page.title, !title.isEmpty { self.title = title }
        if page.ide != controls { controls = page.ide }
        let merged = Self.merge(events, base: base, with: page.events ?? [], from: page.start ?? 0, same: page.log == log)
        events = merged.events
        base = merged.base
        olderHidden = base > 0
        log = page.log
        rev = page.rev
        loaded = true
        // what the user sent shows up in the log: drop the local copies
        let recent = events.suffix(40).filter { $0.kind == "user" }.map { Self.comparable($0.text) }
        outgoing.removeAll { out in
            let text = Self.comparable(out.text)
            return recent.contains { $0.hasPrefix(String(text.prefix(60))) } || out.sent < Date().addingTimeInterval(-180)
        }
        blocks = Self.blocks(events)
    }

    /// What the phone holds with a page of the PC: added at the end, or in place of the last turns when those changed.
    static func merge(_ events: [ChatEvent], base: Int, with page: [ChatEvent], from start: Int, same: Bool) -> (events: [ChatEvent], base: Int) {
        guard same, start >= base, start <= base + events.count else { return (page, start) }
        return (Array(events.prefix(start - base)) + page, base)
    }

    /// The same words are drawn many times while a reply grows: they are read once.
    private static var parsed: [String: [MarkdownBlock]] = [:]

    private static func markdown(_ text: String) -> [MarkdownBlock] {
        if let known = parsed[text] { return known }
        if parsed.count > 900 { parsed.removeAll() }
        let blocks = Markdown.parse(text)
        parsed[text] = blocks
        return blocks
    }

    private static func comparable(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func blocks(_ events: [ChatEvent]) -> [ChatBlock] {
        var blocks: [ChatBlock] = []
        var parts: [ReplyPart] = []
        var activity: [ChatEvent] = []
        var replyStart: Int?
        var times: (Double, Double) = (0, 0)

        func closeActivity() {
            if !activity.isEmpty { parts.append(.activity(activity)) }
            activity.removeAll()
        }
        func closeReply() {
            closeActivity()
            if let replyStart, !parts.isEmpty { blocks.append(.reply(replyStart, parts, start: times.0, end: times.1)) }
            parts.removeAll()
            replyStart = nil
        }

        for (index, event) in events.enumerated() {
            switch event.kind {
            case "user":
                closeReply()
                blocks.append(.user(index, event))
            case "note":
                closeReply()
                blocks.append(.note(index, event))
            default:
                if replyStart == nil {
                    replyStart = index
                    times = (event.at, event.at)
                }
                times.1 = max(times.1, event.at)
                if event.kind == "tool" {
                    activity.append(event)
                } else {
                    closeActivity()
                    parts.append(.text(markdown(event.text), event.text))
                }
            }
        }
        closeReply()
        return blocks
    }

    func send(_ text: String, images: [String] = []) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !images.isEmpty, !gone else { return }
        let command = trimmed.hasPrefix("/")
        // the agent's menus answer a command on its screen, not in the conversation
        if !command { outgoing.append(Outgoing(text: trimmed.isEmpty ? "[Imagen]" : trimmed)) }
        if ide {
            act(TerminalCommand(op: "ideSend", pane: pane, text: trimmed, images: images))
        } else {
            writer.sendLine(trimmed, bracketed: trimmed.contains("\n"))
        }
    }

    func interrupt() {
        if ide { act(TerminalCommand(op: "ideStop", pane: pane)) } else { key("\u{1b}") }
    }

    func answer(_ ask: IdeControls.Ask, option: String, answers: [String: String] = [:]) {
        act(TerminalCommand(op: "ideAnswer", pane: pane, request: ask.id, option: option, answers: answers))
    }

    func set(_ key: String, _ value: String) {
        act(TerminalCommand(op: "ideSet", pane: pane, key: key, value: value))
    }

    private func act(_ command: TerminalCommand) {
        Task {
            do {
                let _: Acknowledgement = try await client.request("terminal_command", body: command)
            } catch {
                if command.op == "ideSend" { outgoing.removeAll { $0.text == command.text || command.text?.isEmpty == true } }
                problem = readableError(error)
            }
        }
    }

    func key(_ keys: String) {
        guard !gone else { return }
        writer.type(keys)
    }

    /// Hands a picture to the PC and returns the path the agent can open.
    func upload(_ image: UIImage) async -> String? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 1_800 / max(1, longest))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            let saved: SavedImage = try await client.request("terminal_image", body: ImageUpload(id: pane, data: data.base64EncodedString()))
            return saved.path
        } catch {
            problem = readableError(error)
            return nil
        }
    }
}

// MARK: - The screen of an agent's conversation

struct ChatScreen: View {
    @ObservedObject var desk: DeskModel
    let route: TerminalRoute
    @Binding var path: NavigationPath
    @StateObject private var chat: ChatModel
    @StateObject private var project: ProjectModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var panelOpen = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var closing = false
    /// The agent's screen, kept in sight after a `/` command (they open menus there).
    @State private var watching = false
    @StateObject private var commands: CommandCatalog

    init(desk: DeskModel, route: TerminalRoute, path: Binding<NavigationPath>) {
        self.desk = desk
        self.route = route
        _path = path
        let ide = desk.layout?.tab(route.tab)?.panes.first { $0.id == route.pane }?.isIde == true
        _chat = StateObject(wrappedValue: ChatModel(client: desk.client, pane: route.pane, ide: ide))
        _commands = StateObject(wrappedValue: CommandCatalog(client: desk.client, pane: route.pane, available: desk.layout?.manage == true))
        _project = StateObject(wrappedValue: ProjectModel(client: desk.client, pane: route.pane))
    }

    private var tab: DeskTab? { desk.layout?.tab(route.tab) }
    private var pane: DeskPane? { tab?.panes.first { $0.id == route.pane } }
    private var agentName: String { pane?.agent?.name ?? "el agente" }
    private var siblings: [DeskTab] { desk.layout?.tabs.filter { $0.space == tab?.space } ?? [] }

    var body: some View {
        Group {
            if chat.supported == false, !chat.ide {
                TerminalScreen(desk: desk, route: route, path: $path, conversation: false)
            } else {
                conversation
            }
        }
        .onAppear { chat.start(); project.refresh() }
        .task { await commands.load() }
        .onDisappear { chat.stop() }
        .onChange(of: phase) { _, phase in
            if phase == .active { chat.start() } else if phase == .background { chat.stop() }
        }
        .onChange(of: chat.title) { _, title in
            if let title { desk.titles[route.pane] = title }
        }
        .onChange(of: desk.layout) { _, layout in
            if layout != nil, layout?.tab(route.tab) == nil { dismiss() }
        }
    }

    private var conversation: some View {
        ZStack(alignment: .trailing) {
            messages
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if chat.ide {
                            ForEach(chat.controls?.asks ?? []) { ask in AskCard(ask: ask, chat: chat).id(ask.id) }
                        } else if pane?.agent?.status == "blocked" || watching {
                            AnswerCard(client: desk.client, pane: route.pane, agent: agentName, chat: chat,
                                       waiting: pane?.agent?.status == "blocked", openTerminal: showTerminal) {
                                withAnimation(.snappy) { watching = false }
                            }
                        }
                        if chat.ide, let controls = chat.controls { IdeBar(controls: controls, chat: chat) }
                        Composer(chat: chat, commands: commands, agentName: agentName) {
                            if !chat.ide { withAnimation(.snappy) { watching = true } }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .background(
                        LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.85), Theme.background], startPoint: .top, endPoint: .center)
                            .ignoresSafeArea()
                    )
                }
            if panelOpen {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(.snappy) { panelOpen = false } }
                    .transition(.opacity)
                SidePanel(desk: desk, project: project, current: route, tabs: siblings, open: $panelOpen) { destination in
                    withAnimation(.snappy) { panelOpen = false }
                    switch destination {
                    case let .project(projectRoute): path.append(projectRoute)
                    case let .notebook(notebook): path.append(notebook)
                    case let .tab(next): path.replaceLast(with: next)
                    }
                }
                .transition(.move(edge: .trailing))
            }
        }
        .background(Backdrop())
        .toolbar(.hidden, for: .tabBar)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard abs(value.translation.height) < 80 else { return }
                    if value.translation.width < -70, !panelOpen { withAnimation(.snappy) { panelOpen = true } }
                    if value.translation.width > 70, panelOpen { withAnimation(.snappy) { panelOpen = false } }
                }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !chat.ide {
                    Button("Ver la terminal", systemImage: "terminal", action: showTerminal)
                }
                moreMenu
                Button {
                    withAnimation(.snappy) { panelOpen.toggle() }
                } label: {
                    Text("\(max(1, siblings.count))")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .frame(width: 24, height: 24)
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(.primary, lineWidth: 1.8))
                }
                .accessibilityLabel("Pestañas y proyecto")
            }
        }
        .alert("Renombrar agente", isPresented: $renaming) {
            TextField("Nombre", text: $newName)
            Button("Guardar") { Task { await desk.rename(pane: route.pane, tab: route.tab, to: newName) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Cerrar esta pestaña?", isPresented: $closing, titleVisibility: .visible) {
            Button("Cerrar pestaña", role: .destructive) {
                Task { await desk.run(TerminalCommand(op: "close", tab: route.tab)) }
            }
        } message: {
            Text(tab?.notePanes.isEmpty == false
                 ? "Se eliminarán también los blocs de notas de la pestaña."
                 : "Se cierran sus shells en la PC y lo que esté corriendo en ellas.")
        }
    }

    private func showTerminal() {
        path.replaceLast(with: TerminalRoute(tab: route.tab, pane: route.pane, terminal: true))
    }

    private var header: some View {
        HStack(spacing: 8) {
            AgentIcon(agent: pane?.agent?.id, size: 18)
            VStack(spacing: 0) {
                Text(pane?.givenName ?? chat.title ?? tab?.name ?? agentName)
                    .font(.headline)
                    .lineLimit(1)
                if let branch = project.git?.branch, !branch.isEmpty {
                    Text(branch).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if let folder = pane?.folder, !folder.isEmpty {
                    Text(folder).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: 220)
    }

    private var moreMenu: some View {
        Menu {
            if !chat.ide { Button("Ver la terminal", systemImage: "terminal", action: showTerminal) }
            Button("Control de código", systemImage: "arrow.triangle.branch") { path.append(ProjectRoute.git(tab: route.tab, pane: route.pane)) }
            Button("Archivos", systemImage: "folder") { path.append(ProjectRoute.files(tab: route.tab, pane: route.pane, path: "")) }
            Divider()
            Button("Renombrar", systemImage: "pencil") { newName = pane?.shownName ?? tab?.name ?? ""; renaming = true }
            if desk.layout?.manage == true, let pane {
                Button(pane.pinned == true ? "Quitar de fijados" : "Fijar arriba", systemImage: pane.pinned == true ? "pin.slash" : "pin") {
                    Task { await desk.run(TerminalCommand(op: "pinPane", pane: pane.id, pinned: pane.pinned != true)) }
                }
            }
            if tab?.parked == true {
                Button("Recuperar pestaña", systemImage: "tray.and.arrow.up") { Task { await desk.run(TerminalCommand(op: "unpark", tab: route.tab)) } }
            } else {
                Button("Aparcar pestaña", systemImage: "tray.and.arrow.down") { Task { await desk.run(TerminalCommand(op: "park", tab: route.tab)) } }
            }
            Button("Cerrar pestaña", systemImage: "xmark", role: .destructive) { closing = true }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(width: 28, height: 28)
        }
        .accessibilityLabel("Más opciones")
    }

    private var messages: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if let problem = chat.problem {
                    Label(problem, systemImage: chat.gone ? "xmark.octagon" : "wifi.exclamationmark")
                        .font(.callout).foregroundStyle(Theme.warn)
                }
                if chat.olderHidden {
                    Text("Se muestran los mensajes más recientes.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                if !chat.loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if chat.blocks.isEmpty, chat.outgoing.isEmpty {
                    ContentUnavailableView("Escribe a \(agentName)", systemImage: "bubble.left.and.text.bubble.right",
                                           description: Text("La conversación aparece aquí en cuanto empieza en la PC o desde el iPhone."))
                        .padding(.top, 40)
                }
                let turns = matchTurns()
                ForEach(chat.blocks) { block in
                    switch block {
                    case let .user(_, event):
                        UserBubble(text: event.text)
                    case let .note(_, event):
                        Text(event.text).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    case let .reply(id, parts, _, _):
                        ReplyView(parts: parts, turn: turns[id]) { turn in
                            path.append(ProjectRoute.turn(tab: route.tab, pane: route.pane, turn: turn.id))
                        } onTerminal: {
                            if !chat.ide { showTerminal() }
                        }
                    }
                }
                ForEach(chat.outgoing) { message in
                    UserBubble(text: message.text).opacity(0.6)
                }
                if let message = chat.controls?.message {
                    Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Theme.warn)
                }
                if chat.working {
                    WorkingRow(agent: agentName)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
    }

    /// Each recorded turn goes under the last reply written while it ran.
    private func matchTurns() -> [Int: DeskTurn] {
        var matched: [Int: DeskTurn] = [:]
        let replies: [(Int, Double, Double)] = chat.blocks.compactMap {
            if case let .reply(id, _, start, end) = $0 { return (id, start, end) }
            return nil
        }
        for turn in pane?.turns ?? [] where turn.undone != true && turn.changedFiles > 0 {
            let slack = 8_000.0
            if let reply = replies.last(where: { $0.1 <= turn.endedAt + slack && $0.2 >= turn.startedAt - slack }) {
                matched[reply.0] = turn
            }
        }
        return matched
    }
}

private struct UserBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .font(ChatStyle.body)
                .textSelection(.enabled)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(Theme.ink.opacity(0.11), in: RoundedRectangle(cornerRadius: 20))
        }
    }
}

private struct WorkingRow: View {
    let agent: String
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(.secondary).frame(width: 8, height: 8).opacity(pulse ? 0.25 : 1)
            Text("\(agent) está trabajando…").font(.subheadline).foregroundStyle(.secondary)
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true } }
    }
}

private struct ReplyView: View {
    let parts: [ReplyPart]
    let turn: DeskTurn?
    let onTurn: (DeskTurn) -> Void
    let onTerminal: () -> Void
    @State private var copied = false

    private var plainText: String {
        parts.compactMap { if case let .text(_, raw) = $0 { return raw } else { return nil } }.joined(separator: "\n\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case let .text(blocks, _): MarkdownView(blocks: blocks).textSelection(.enabled)
                case let .activity(events): ActivityRow(events: events)
                }
            }
            if !plainText.isEmpty {
                HStack(spacing: 22) {
                    Button {
                        UIPasteboard.general.string = plainText
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "square.on.square")
                    }
                    .accessibilityLabel("Copiar respuesta")
                    Menu {
                        Button("Copiar", systemImage: "doc.on.doc") { UIPasteboard.general.string = plainText }
                        ShareLink(item: plainText) { Label("Compartir", systemImage: "square.and.arrow.up") }
                        Button("Ver en la terminal", systemImage: "terminal", action: onTerminal)
                    } label: {
                        Image(systemName: "ellipsis").frame(height: 20)
                    }
                    .accessibilityLabel("Más acciones")
                }
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
            if let turn {
                VStack(spacing: 0) {
                    Divider()
                    Button { onTurn(turn) } label: {
                        HStack(spacing: 6) {
                            Text(turn.changedFiles == 1 ? "1 archivo modificado" : "\(turn.changedFiles) archivos modificados")
                                .foregroundStyle(.secondary)
                            Text("+\(turn.added)").foregroundStyle(Theme.good)
                            Text("−\(turn.removed)").foregroundStyle(Theme.bad)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
        }
    }
}

/// What the agent did between its words, folded into one line.
private struct ActivityRow: View {
    let events: [ChatEvent]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(Self.summary(events)).lineLimit(2)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: Self.symbol(event.tool)).font(.caption).foregroundStyle(.tertiary).frame(width: 16)
                            Text(event.text.isEmpty ? Self.verb(event.tool) : event.text)
                                .font(.system(size: 13, design: event.tool == "command" ? .monospaced : .default))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                    }
                }
                .padding(.leading, 4)
            }
        }
    }

    static func symbol(_ tool: String?) -> String {
        switch tool {
        case "command": "terminal"
        case "read": "doc.text"
        case "edit": "pencil"
        case "search": "magnifyingglass"
        case "web": "globe"
        case "agent": "person.2"
        case "todo": "checklist"
        default: "wrench.and.screwdriver"
        }
    }

    static func verb(_ tool: String?) -> String {
        tool == "todo" ? "Actualizó la lista de tareas" : "Herramienta"
    }

    static func summary(_ events: [ChatEvent]) -> String {
        var counts: [String: Int] = [:]
        for event in events { counts[event.tool ?? "tool", default: 0] += 1 }
        let phrases: [(String, (Int) -> String)] = [
            ("command", { $0 == 1 ? "Ejecutó un comando" : "Ejecutó \($0) comandos" }),
            ("edit", { $0 == 1 ? "editó un archivo" : "editó \($0) archivos" }),
            ("read", { $0 == 1 ? "leyó un archivo" : "leyó \($0) archivos" }),
            ("search", { $0 == 1 ? "hizo una búsqueda" : "hizo \($0) búsquedas" }),
            ("web", { $0 == 1 ? "buscó en la web" : "buscó \($0) veces en la web" }),
            ("agent", { $0 == 1 ? "lanzó un subagente" : "lanzó \($0) subagentes" }),
            ("todo", { _ in "actualizó sus tareas" }),
            ("tool", { $0 == 1 ? "usó una herramienta" : "usó \($0) herramientas" }),
        ]
        let parts = phrases.compactMap { key, phrase in counts[key].map(phrase) }
        guard let first = parts.first else { return "Trabajó" }
        let sentence = ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
        return sentence
    }
}

// MARK: - Writing to the agent

private struct Composer: View {
    @ObservedObject var chat: ChatModel
    @ObservedObject var commands: CommandCatalog
    let agentName: String
    let onCommand: () -> Void
    @State private var listing = false
    /// Photos for an IDE chat, sent with the message.
    @State private var photos: [String] = []
    @StateObject private var dictation = Dictation()
    @State private var draft = ""
    @State private var photo: PhotosPickerItem?
    @State private var uploading = false
    @FocusState private var focused: Bool

    private var hasText: Bool { !photos.isEmpty || !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 8) {
            if focused { CommandSuggestions(catalog: commands, draft: $draft) }
            if !photos.isEmpty {
                Button { photos.removeAll() } label: {
                    Label(photos.count == 1 ? "1 foto adjunta" : "\(photos.count) fotos adjuntas", systemImage: "xmark.circle.fill")
                        .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quitar las fotos adjuntas")
            }
            field
        }
        .sheet(isPresented: $listing) {
            CommandList(catalog: commands, agent: agentName) { command in
                draft = command.draft
                focused = true
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                ZStack {
                    Circle().fill(Theme.ink.opacity(0.10))
                    if uploading { ProgressView() } else { Image(systemName: "plus").font(.system(size: 20, weight: .medium)) }
                }
                .frame(width: 42, height: 42)
            }
            .buttonStyle(.plain)
            .disabled(uploading || chat.gone)
            .accessibilityLabel("Adjuntar una foto")
            TextField(dictation.listening ? "Escuchando…" : "Escribe a \(agentName)…", text: $draft, axis: .vertical)
                .font(ChatStyle.body)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.vertical, 10)
            if commands.available, draft.isEmpty {
                Button { listing = true } label: {
                    Text("/").font(.system(size: 20, weight: .semibold, design: .monospaced)).frame(width: 36, height: 42)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Comandos de \(agentName)")
            }
            trailing
        }
        .padding(6)
        .padding(.leading, 0)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .glass(28)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task { await attach(item) }
        }
        .onChange(of: dictation.transcript) { _, text in
            if dictation.listening { draft = dictation.prefix + text }
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if hasText {
            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.background)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .disabled(chat.gone)
            .accessibilityLabel("Enviar")
        } else if chat.working && !dictation.listening {
            Button { chat.interrupt() } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.background)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Interrumpir al agente")
        } else {
            Button {
                if dictation.listening { dictation.stop() } else { dictation.start(after: draft) }
            } label: {
                Image(systemName: dictation.listening ? "waveform" : "mic")
                    .font(.system(size: 19, weight: .medium))
                    .symbolEffect(.variableColor.iterative, isActive: dictation.listening)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.ink.opacity(dictation.listening ? 0.22 : 0.10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictation.listening ? "Dejar de dictar" : "Dictar")
        }
    }

    private func send() {
        if dictation.listening { dictation.stop() }
        let text = draft
        draft = ""
        chat.send(text, images: photos)
        photos.removeAll()
        if text.hasPrefix("/") { onCommand() }
    }

    private func attach(_ item: PhotosPickerItem) async {
        uploading = true
        defer {
            uploading = false
            photo = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            chat.problem = "No se pudo leer la foto."
            return
        }
        if let path = await chat.upload(image) {
            if chat.ide {
                photos.append(path)
                return
            }
            draft = (draft.isEmpty || draft.hasSuffix(" ") ? draft : draft + " ") + path + " "
            focused = true
        }
    }
}

// MARK: - When the agent waits for an answer

/// The agent asked something in the terminal (a permission, a choice): its last lines and one-tap answers.
private struct AnswerCard: View {
    let client: MobileClient
    let pane: String
    let agent: String
    @ObservedObject var chat: ChatModel
    /// The agent asked something; otherwise its screen is only in sight after a command.
    let waiting: Bool
    let openTerminal: () -> Void
    let close: () -> Void
    @StateObject private var screen: ScreenMirror

    init(client: MobileClient, pane: String, agent: String, chat: ChatModel, waiting: Bool, openTerminal: @escaping () -> Void, close: @escaping () -> Void) {
        self.waiting = waiting
        self.close = close
        self.client = client
        self.pane = pane
        self.agent = agent
        self.chat = chat
        self.openTerminal = openTerminal
        _screen = StateObject(wrappedValue: ScreenMirror(client: client, pane: pane))
    }

    private var lines: [String] { screen.lines }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(waiting ? "\(agent) necesita tu respuesta" : "Pantalla de \(agent)", systemImage: waiting ? "bell.badge.fill" : "terminal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(waiting ? Theme.warn : Theme.ink)
                Spacer()
                if !waiting {
                    Button("Ocultar la pantalla", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly).font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                        .frame(width: 32, height: 28).contentShape(Rectangle())
                }
            }
            if !lines.isEmpty {
                ScrollView([.vertical, .horizontal]) {
                    Text(lines.joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.85))
                        .fixedSize()
                }
                .frame(height: min(220, CGFloat(lines.count) * 14 + 4))
                .defaultScrollAnchor(.bottomLeading)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    answer("1") { chat.key("1") }
                    answer("2") { chat.key("2") }
                    answer("3") { chat.key("3") }
                    answer("↑") { chat.key("\u{1b}[A") }
                    answer("↓") { chat.key("\u{1b}[B") }
                    answer("Enter") { chat.key("\r") }
                    answer("Esc") { chat.key("\u{1b}") }
                    answer("←") { chat.key("\u{1b}[D") }
                    answer("→") { chat.key("\u{1b}[C") }
                    answer("Tab") { chat.key("\t") }
                    answer("Espacio") { chat.key(" ") }
                    answer("Terminal", action: openTerminal)
                }
            }
        }
        .padding(12)
        .background((waiting ? Color.orange : Theme.ink).opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke((waiting ? Color.orange : Theme.ink).opacity(waiting ? 0.35 : 0.12)))
        .onAppear { screen.start() }
        .onDisappear { screen.stop() }
    }

    private func answer(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 13)
                .frame(minWidth: 40, minHeight: 34)
                .background(Theme.ink.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A permission or a question of an IDE chat, answered with its own buttons.
private struct AskCard: View {
    let ask: IdeControls.Ask
    @ObservedObject var chat: ChatModel
    @State private var picked: [Int: Set<String>] = [:]
    @State private var written: [Int: String] = [:]
    @State private var sent = false

    private var isQuestion: Bool { ask.kind == "question" && !ask.questions.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(ask.title, systemImage: isQuestion ? "questionmark.circle.fill" : "hand.raised.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warn)
            if isQuestion { questions } else { permission }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.orange.opacity(0.35)))
        .disabled(sent)
        .opacity(sent ? 0.6 : 1)
        // an answer that did not arrive can be given again
        .onChange(of: chat.problem) { _, problem in if problem != nil { sent = false } }
    }

    @ViewBuilder
    private var permission: some View {
        if let text = ask.command ?? ask.description, !text.isEmpty {
            ScrollView {
                Text(text).font(ask.command == nil ? .footnote : .system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 130)
            .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(ask.options) { option in
            button(option.label, strong: option.kind.hasPrefix("allow")) { chat.answer(ask, option: option.id) }
        }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(ask.questions.enumerated()), id: \.offset) { index, question in
                        Text(question.question).font(.callout.weight(.medium))
                        ForEach(question.options, id: \.label) { option in
                            let on = picked[index]?.contains(option.label) == true
                            Button { pick(option.label, in: index, several: question.multiSelect == true) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Theme.accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option.label).font(.callout)
                                        if let detail = option.description, !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                        TextField("Otra respuesta", text: Binding(get: { written[index] ?? "" }, set: { written[index] = $0 }))
                            .font(.callout).padding(8).background(Theme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                button("Responder", strong: true) { chat.answer(ask, option: "submit", answers: answers()) }
                    .disabled(ask.questions.indices.contains { reply($0).isEmpty })
                button("Omitir", strong: false) { chat.answer(ask, option: "reject_once") }
            }
        }
    }

    private func pick(_ label: String, in index: Int, several: Bool) {
        var chosen = picked[index] ?? []
        if chosen.contains(label) { chosen.remove(label) } else if several { chosen.insert(label) } else { chosen = [label] }
        picked[index] = chosen
    }

    private func reply(_ index: Int) -> String {
        let own = (written[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = ask.questions[index].options.map(\.label).filter { picked[index]?.contains($0) == true }
        return (chosen + (own.isEmpty ? [] : [own])).joined(separator: ", ")
    }

    private func answers() -> [String: String] {
        var all: [String: String] = [:]
        for (index, question) in ask.questions.enumerated() {
            all[question.question] = reply(index)
            if let header = question.header, !header.isEmpty { all[header] = reply(index) }
        }
        return all
    }

    private func button(_ title: String, strong: Bool, action: @escaping () -> Void) -> some View {
        Button {
            sent = true
            action()
        } label: {
            Text(title).font(.callout.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 38)
                .background(strong ? Theme.accent.opacity(0.25) : Theme.ink.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

/// How an IDE chat works: its model, what it may do without asking and how much it reasons.
private struct IdeBar: View {
    let controls: IdeControls
    let chat: ChatModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if controls.queued > 0 {
                    Label("\(controls.queued) en cola", systemImage: "tray.full").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
                }
                menu("Modelo", "cpu", controls.models, controls.model, key: "model")
                menu("Permisos", "hand.raised", controls.modes, controls.mode, key: "permission_mode")
                menu("Razonamiento", "brain", controls.efforts, controls.effort, key: "effort")
            }
        }
    }

    @ViewBuilder
    private func menu(_ title: String, _ symbol: String, _ choices: [IdeControls.Choice], _ current: String?, key: String) -> some View {
        if choices.count > 1 {
            Menu {
                Section(title) {
                    ForEach(choices) { choice in
                        Button { chat.set(key, choice.id) } label: {
                            if choice.id == current { Label(choice.label, systemImage: "checkmark") } else { Text(choice.label) }
                        }
                    }
                }
            } label: {
                Label(choices.first { $0.id == current }?.label ?? title, systemImage: symbol)
                    .font(.footnote.weight(.medium)).lineLimit(1)
                    .padding(.horizontal, 11).frame(minHeight: 32)
                    .background(Theme.ink.opacity(0.10), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title): \(choices.first { $0.id == current }?.label ?? "sin elegir")")
        }
    }
}

/// Follows a shell's screen without drawing it: the tail once, then only what is new, into a hidden terminal.
@MainActor
final class ScreenMirror: ObservableObject {
    private final class Silent: TerminalDelegate {
        func send(source: Terminal, data: ArraySlice<UInt8>) {}
    }

    @Published private(set) var lines: [String] = []
    let client: MobileClient
    let pane: String
    private let silent = Silent()
    private var terminal: Terminal?
    private var offset: UInt64?
    private var reader: Task<Void, Never>?

    init(client: MobileClient, pane: String) {
        self.client = client
        self.pane = pane
    }

    func start() {
        guard reader == nil else { return }
        reader = Task { [weak self] in await self?.follow() }
    }

    func stop() {
        reader?.cancel()
        reader = nil
    }

    private func follow() async {
        while !Task.isCancelled {
            do {
                let chunk: TerminalChunk = try await client.request("terminal_read", body: ReadRequest(id: pane, since: offset, wait: offset != nil))
                guard !Task.isCancelled else { return }
                apply(chunk)
            } catch {
                guard !Task.isCancelled else { return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func apply(_ chunk: TerminalChunk) {
        let cols = max(20, chunk.cols), rows = max(5, chunk.rows)
        if chunk.reset || terminal == nil || terminal?.cols != cols || terminal?.rows != rows {
            terminal = Terminal(delegate: silent, options: TerminalOptions(cols: cols, rows: rows, scrollback: 0))
        }
        guard let terminal else { return }
        if !chunk.data.isEmpty { terminal.feed(text: chunk.data) }
        offset = chunk.end
        lines = ScreenText.lines(of: terminal, count: 24)
    }
}

/// Reads what a terminal screen shows from its output, without drawing it.
enum ScreenText {
    private final class Silent: TerminalDelegate {
        func send(source: Terminal, data: ArraySlice<UInt8>) {}
    }

    @MainActor
    static func lastLines(of chunk: TerminalChunk, count: Int) -> [String] {
        let silent = Silent()
        let terminal = Terminal(delegate: silent, options: TerminalOptions(cols: max(20, chunk.cols), rows: max(5, chunk.rows), scrollback: 0))
        terminal.feed(text: chunk.data)
        return lines(of: terminal, count: count)
    }

    /// The last lines with something on them of what a terminal shows now.
    @MainActor
    static func lines(of terminal: Terminal, count: Int) -> [String] {
        var rows = (0..<terminal.rows).map { terminal.getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
        while rows.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { rows.removeLast() }
        while rows.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { rows.removeFirst() }
        return Array(rows.suffix(count))
    }
}
