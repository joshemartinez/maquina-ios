import SwiftUI

/// Every agent of every connected computer, what they wait for and the recent conversations.
struct AgentsHome: View {
    private enum Filter: String, CaseIterable {
        case all = "Todos", working = "Trabajando", unread = "Sin leer", groups = "Grupos"
    }

    private struct Row: Identifiable {
        let hub: MachineHub
        let bot: Bot
        var id: String { "\(hub.id)/\(bot.id)" }
    }

    @Bindable private var app = AppModel.shared
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case machines, newAgent, newGroup
        var id: Self { self }
    }

    private func matches(_ texts: String...) -> Bool {
        search.isEmpty || texts.contains { $0.localizedStandardContains(search) }
    }

    private func hasUnread(_ hub: MachineHub, _ bot: Bot) -> Bool {
        hub.board?.threads.contains { $0.agent == bot.id && $0.unread } == true
    }

    private var rows: [Row] {
        app.hubs.flatMap { hub in hub.bots.map { Row(hub: hub, bot: $0) } }.filter { row in
            guard matches(row.bot.name, row.bot.role, row.bot.last?.text ?? "") else { return false }
            switch filter {
            case .all: return true
            case .working: return row.bot.isWorking || row.bot.waiting > 0
            case .unread: return hasUnread(row.hub, row.bot)
            case .groups: return false
            }
        }
        .sorted { ($0.bot.waiting > 0 ? 1 : 0, $0.bot.last?.at ?? 0) > ($1.bot.waiting > 0 ? 1 : 0, $1.bot.last?.at ?? 0) }
    }

    private var threads: [(hub: MachineHub, thread: BotThread)] {
        guard filter == .all || filter == .unread else { return [] }
        return app.hubs.flatMap { hub in (hub.board?.threads ?? []).map { (hub, $0) } }
            .filter { matches($0.1.title) && (filter == .all || $0.1.unread) }
            .sorted { $0.1.updatedAt > $1.1.updatedAt }
            .prefix(search.isEmpty ? 8 : 40).map { $0 }
    }

    private var groups: [(hub: MachineHub, group: BotGroup)] {
        guard filter != .working else { return [] }
        return app.hubs.flatMap { hub in (hub.board?.groups ?? []).map { (hub, $0) } }
            .filter { matches($0.1.name, $0.1.purpose) && (filter != .unread || $0.1.unread) }
    }

    var body: some View {
        NavigationStack(path: $app.path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    SearchField(prompt: "Buscar agentes y conversaciones", text: $search)
                    chips
                    links
                    ForEach(app.requests, id: \.request.id) { item in RequestCard(hub: item.hub, request: item.request, showsAgent: true) }
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Backdrop())
            .mainBar()
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { for hub in app.hubs { try? await hub.refresh() } }
            .navigationDestination(for: Place.self) { place in PlaceView(place: place) }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .machines: NavigationStack { MachinesView() }.themed()
                case .newAgent: NewAgentView()
                case .newGroup: NewGroupView()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Agentes").font(.ui(.largeTitle, .heavy)).textCase(Look.shared.isTUI ? .uppercase : nil)
            Spacer()
            Button { sheet = .machines } label: {
                IconTile(symbol: "desktopcomputer").overlay(alignment: .topTrailing) {
                    StatusDot(color: app.hubs.contains { !$0.isOnline } ? Theme.warn : Theme.good).padding(3)
                }
            }
            .accessibilityLabel("Computadoras")
            Menu {
                Button("Nuevo agente", systemImage: "person.crop.circle.badge.plus") { sheet = .newAgent }
                Button("Nuevo grupo", systemImage: "person.3") { sheet = .newGroup }
            } label: { IconTile(symbol: "plus") }
            .accessibilityLabel("Crear")
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    private var chips: some View {
        Segments(options: Filter.allCases.map { ($0, $0.rawValue) }, choice: $filter)
    }

    @ViewBuilder
    private var links: some View {
        ForEach(app.hubs) { hub in
            switch hub.link {
            case let .offline(reason): ProblemLabel("\(hub.name): \(reason)")
            case .revoked: ProblemLabel("\(hub.name) desvinculó este iPhone. Quítala y escanea un código nuevo.")
            case .connecting where hub.board == nil:
                HStack(spacing: 10) { ProgressView(); Text("Conectando con \(hub.name)…").foregroundStyle(Theme.muted) }
            default: EmptyView()
            }
        }
        if app.hubs.isEmpty {
            Blank("Computadoras apagadas aquí", systemImage: "desktopcomputer", description: Text("Activa una en «Computadoras»."))
        }
    }

    @ViewBuilder
    private var content: some View {
        let rows = rows, groups = groups, threads = threads
        if !rows.isEmpty {
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    NavigationLink(value: Place.chat(machine: row.hub.id, agent: row.bot.id, thread: "")) { agentRow(row) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            NavigationLink(value: Place.chat(machine: row.hub.id, agent: row.bot.id, thread: "new")) { Label("Conversación nueva", systemImage: "square.and.pencil") }
                            NavigationLink(value: Place.agent(machine: row.hub.id, id: row.bot.id)) { Label("Ver agente", systemImage: "person.crop.circle") }
                        }
                }
            }
            .padding(.horizontal, -10)
        } else if filter != .groups, app.hubs.contains(where: { $0.board != nil }) {
            Blank(search.isEmpty && filter == .all ? "Crea tu primer agente" : "Nada por aquí", systemImage: "sparkles",
                                   description: Text(search.isEmpty && filter == .all ? "Pulsa + y dile a qué se dedica." : "Prueba con otro filtro u otra palabra."))
        }
        if !groups.isEmpty {
            PanelSection("Grupos") {
                ForEach(groups, id: \.group.id) { item in
                    NavigationLink(value: Place.group(machine: item.hub.id, id: item.group.id)) { groupRow(item.hub, item.group) }.buttonStyle(.plain)
                    if item.group.id != groups.last?.group.id { RowLine(inset: 82) }
                }
            }
        } else if filter == .groups {
            Blank("Sin grupos", systemImage: "person.3", description: Text("Reúne a varios agentes en una misma conversación con el botón +."))
        }
        if !threads.isEmpty {
            PanelSection("Conversaciones recientes") {
                ForEach(threads, id: \.thread.id) { item in
                    NavigationLink(value: Place.chat(machine: item.hub.id, agent: item.thread.agent, thread: item.thread.id)) { threadRow(item.hub, item.thread) }.buttonStyle(.plain)
                    if item.thread.id != threads.last?.thread.id { RowLine(inset: 58) }
                }
            }
        }
    }

    private func agentRow(_ row: Row) -> some View {
        let bot = row.bot
        return HStack(spacing: 14) {
            AgentPicture(hub: row.hub, agent: bot.id, size: 46)
                .overlay(alignment: .bottomTrailing) {
                    if bot.waiting > 0 || bot.isWorking { StatusDot(color: bot.statusColor, pulsing: bot.isWorking).padding(2.5).background(Theme.background, in: Circle()) }
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(bot.name).font(.ui(.headline)).lineLimit(1)
                    Spacer()
                    Text(When.short(bot.last?.at ?? 0)).font(.ui(.caption)).foregroundStyle(Theme.faint)
                }
                HStack(alignment: .top) {
                    Group {
                        if bot.waiting > 0 || bot.isWorking {
                            Text(bot.statusLabel).foregroundStyle(bot.statusColor)
                        } else {
                            Text(preview(bot)).foregroundStyle(Theme.muted)
                        }
                    }
                    .font(.ui(.subheadline)).lineLimit(2)
                    Spacer(minLength: 6)
                    if hasUnread(row.hub, bot) { Circle().fill(Theme.accent).frame(width: 9, height: 9).padding(.top, 5) }
                }
                if app.hubs.count > 1 { IconLabel(row.hub.name, systemImage: "desktopcomputer").font(.ui(.caption2)).foregroundStyle(Theme.faint) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func preview(_ bot: Bot) -> String {
        guard let last = bot.last else { return bot.role.isEmpty ? "Sin mensajes" : bot.role }
        return last.from == "user" ? "Tú: \(last.text)" : last.text
    }

    private func groupRow(_ hub: MachineHub, _ group: BotGroup) -> some View {
        HStack(spacing: 14) {
            GroupPicture(hub: hub, members: group.members, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name).font(.ui(.headline)).lineLimit(1)
                Text(group.members.compactMap { hub.bot($0)?.name }.joined(separator: ", ")).font(.ui(.subheadline)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer()
            if group.unread { Circle().fill(Theme.accent).frame(width: 9, height: 9) }
            Text(When.short(group.at)).font(.ui(.caption)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func threadRow(_ hub: MachineHub, _ thread: BotThread) -> some View {
        HStack(spacing: 14) {
            AgentPicture(hub: hub, agent: thread.agent, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title).lineLimit(1)
                Text(hub.bot(thread.agent)?.name ?? "").font(.ui(.footnote)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if thread.status == "working" { ProgressView().controlSize(.small) }
            if thread.unread { Circle().fill(Theme.accent).frame(width: 9, height: 9) }
            Text(When.short(thread.updatedAt)).font(.ui(.caption)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct PlaceView: View {
    let place: Place

    var body: some View {
        let app = AppModel.shared
        switch place {
        case let .chat(machine, agent, thread):
            if let hub = app.hub(machine) { AgentChatScreen(hub: hub, agent: agent, thread: thread).id(place) } else { gone }
        case let .group(machine, id):
            if let hub = app.hub(machine) { GroupChatScreen(hub: hub, group: id).id(place) } else { gone }
        case let .agent(machine, id):
            if let hub = app.hub(machine) { AgentDetailView(hub: hub, agent: id) } else { gone }
        }
    }

    private var gone: some View {
        Blank("Esa computadora no está conectada", systemImage: "desktopcomputer").background(Backdrop())
    }
}

struct GroupPicture: View {
    let hub: MachineHub
    let members: [String]
    let size: CGFloat

    var body: some View {
        ZStack {
            if members.count > 1 { AgentPicture(hub: hub, agent: members[1], size: size * 0.66).offset(x: size * 0.17, y: -size * 0.15) }
            if let first = members.first {
                AgentPicture(hub: hub, agent: first, size: size * 0.68).background(Circle().fill(Theme.background).padding(-2)).offset(x: -size * 0.15, y: size * 0.15)
            }
        }
        .frame(width: size, height: size)
    }
}

/// A permission or a question of an agent, answered in place.
struct RequestCard: View {
    let hub: MachineHub
    let request: BotRequest
    var showsAgent = false
    @State private var draft = ""
    @State private var busy = false
    @State private var showsDetails = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if showsAgent {
                    AgentPicture(hub: hub, agent: request.agent, size: 28)
                    Text(hub.bot(request.agent)?.name ?? "Un agente").font(.ui(.subheadline, .strong))
                }
                IconLabel(request.kind == "approve" ? "Pide permiso" : "Te pregunta", systemImage: "hand.raised.fill")
                    .font(.ui(.subheadline, .medium)).foregroundStyle(Theme.warn)
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) }
            }
            Text(verbatim: request.question).textSelection(.enabled)
            if let details = request.details, details != "{}", details != "null" {
                Button {
                    withAnimation(.snappy) { showsDetails.toggle() }
                } label: {
                    IconLabel(showsDetails ? "Ocultar detalles" : "Ver detalles", systemImage: showsDetails ? "chevron.up" : "chevron.down").font(.ui(.footnote, .medium))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.muted)
                if showsDetails {
                    ScrollView {
                        Text(verbatim: details).font(.ui(.caption, mono: true)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 190).padding(10).panel(9, fill: Theme.background)
                }
            }
            if request.desktopOnly {
                IconLabel("Se aprueba en la computadora", systemImage: "desktopcomputer").font(.ui(.footnote)).foregroundStyle(Theme.muted)
            } else if request.kind == "approve" {
                HStack(spacing: 8) {
                    Button("Permitir") { send(AnswerRequest(id: request.id, allow: true)) }.buttonStyle(PillButtonStyle(kind: .primary))
                    if request.always { Button("Siempre") { send(AnswerRequest(id: request.id, allow: true, always: true)) }.buttonStyle(PillButtonStyle()) }
                    Button("Rechazar") { send(AnswerRequest(id: request.id, allow: false)) }.buttonStyle(PillButtonStyle(kind: .danger))
                }
            } else {
                ForEach(Array(request.options.enumerated()), id: \.offset) { _, option in
                    Button { send(AnswerRequest(id: request.id, text: option)) } label: { Text(verbatim: option).frame(maxWidth: .infinity, alignment: .leading) }
                        .buttonStyle(PillButtonStyle())
                }
                HStack {
                    TextField("Tu respuesta", text: $draft, axis: .vertical).padding(.horizontal, 14).padding(.vertical, 9).panel(10, fill: Theme.raised)
                    Button { send(AnswerRequest(id: request.id, text: draft)) } label: { IconTile(symbol: "arrow.up", size: 38, kind: .primary) }
                        .buttonStyle(.plain).accessibilityLabel("Responder")
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let problem { Text(problem).font(.ui(.footnote)).foregroundStyle(Theme.warn) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(12, fill: Theme.warn.opacity(0.09), line: Theme.warn.opacity(0.35))
        .disabled(busy)
    }

    private func send(_ answer: AnswerRequest) {
        busy = true
        problem = nil
        Haptics.tap()
        Task {
            defer { busy = false }
            do { try await hub.answer(answer) } catch { problem = readableError(error) }
        }
    }
}
