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
    @State private var renaming: Row?
    @State private var newName = ""
    @State private var problem: String?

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
                LazyVStack(alignment: .leading, spacing: 22) {
                    header
                    SearchField(prompt: "Buscar agentes y conversaciones", text: $search)
                    chips
                    links
                    ForEach(app.requests, id: \.request.id) { item in RequestCard(hub: item.hub, request: item.request, showsAgent: true) }
                    content
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .background(Backdrop())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { for hub in app.hubs { try? await hub.refresh() } }
            .navigationDestination(for: Place.self) { place in PlaceView(place: place) }
            .alert("Renombrar agente", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Nombre", text: $newName)
                Button("Guardar") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let row = renaming, !name.isEmpty else { return }
                    Task {
                        do {
                            try await row.hub.act("bot_save", ProfileChange(id: row.bot.id, name: name))
                            try? await row.hub.refresh()
                        } catch { problem = readableError(error) }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("No se pudo renombrar", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("Aceptar", role: .cancel) {}
            } message: { Text(problem ?? "") }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .machines: NavigationStack { MachinesView() }
                case .newAgent: NewAgentView()
                case .newGroup: NewGroupView()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Agentes").font(.system(size: 34, weight: .bold))
            Spacer()
            Button { sheet = .machines } label: {
                RoundIcon(symbol: "desktopcomputer").overlay(alignment: .topTrailing) {
                    StatusDot(color: app.hubs.contains { !$0.isOnline } ? Theme.warn : Theme.good).padding(3)
                }
            }
            .accessibilityLabel("Computadoras")
            Menu {
                Button("Nuevo agente", systemImage: "person.crop.circle.badge.plus") { sheet = .newAgent }
                Button("Nuevo grupo", systemImage: "person.3") { sheet = .newGroup }
            } label: { RoundIcon(symbol: "plus") }
            .accessibilityLabel("Crear")
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases, id: \.self) { option in
                    Button {
                        Haptics.tap()
                        withAnimation(.snappy) { filter = option }
                    } label: { Text(option.rawValue) }
                        .buttonStyle(PillButtonStyle(tint: filter == option ? Theme.action : Theme.glass, color: filter == option ? .white : .secondary))
                        .accessibilityAddTraits(filter == option ? .isSelected : [])
                }
            }
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private var links: some View {
        ForEach(app.hubs) { hub in
            switch hub.link {
            case let .offline(reason): ProblemLabel("\(hub.name): \(reason)")
            case .revoked: ProblemLabel("\(hub.name) desvinculó este iPhone. Quítala y escanea un código nuevo.")
            case .connecting where hub.board == nil:
                HStack(spacing: 10) { ProgressView(); Text("Conectando con \(hub.name)…").foregroundStyle(.secondary) }
            default: EmptyView()
            }
        }
        if app.hubs.isEmpty {
            ContentUnavailableView("Computadoras apagadas aquí", systemImage: "desktopcomputer", description: Text("Activa una en «Computadoras»."))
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
                            Button("Renombrar", systemImage: "pencil") { newName = row.bot.name; renaming = row }
                        }
                    if row.id != rows.last?.id { RowLine(inset: 82) }
                }
            }
            .glass(26)
        } else if filter != .groups, app.hubs.contains(where: { $0.board != nil }) {
            ContentUnavailableView(search.isEmpty && filter == .all ? "Crea tu primer agente" : "Nada por aquí", systemImage: "sparkles",
                                   description: Text(search.isEmpty && filter == .all ? "Pulsa + y dile a qué se dedica." : "Prueba con otro filtro u otra palabra."))
        }
        if !groups.isEmpty {
            GlassSection("Grupos") {
                ForEach(groups, id: \.group.id) { item in
                    NavigationLink(value: Place.group(machine: item.hub.id, id: item.group.id)) { groupRow(item.hub, item.group) }.buttonStyle(.plain)
                    if item.group.id != groups.last?.group.id { RowLine(inset: 82) }
                }
            }
        } else if filter == .groups {
            ContentUnavailableView("Sin grupos", systemImage: "person.3", description: Text("Reúne a varios agentes en una misma conversación con el botón +."))
        }
        if !threads.isEmpty {
            GlassSection("Conversaciones recientes") {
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
            AgentPicture(hub: row.hub, agent: bot.id, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    StatusDot(color: bot.statusColor, pulsing: bot.isWorking).padding(2.5).background(Theme.background, in: Circle())
                }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(bot.name).font(.headline).lineLimit(1)
                    Spacer()
                    Text(When.short(bot.last?.at ?? 0)).font(.caption).foregroundStyle(.tertiary)
                }
                HStack(alignment: .top) {
                    Group {
                        if bot.waiting > 0 || bot.isWorking {
                            Text(bot.statusLabel).foregroundStyle(bot.statusColor)
                        } else {
                            Text(preview(bot)).foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline).lineLimit(2)
                    Spacer(minLength: 6)
                    if hasUnread(row.hub, bot) { Circle().fill(Theme.accent).frame(width: 9, height: 9).padding(.top, 5) }
                }
                if app.hubs.count > 1 { Label(row.hub.name, systemImage: "desktopcomputer").font(.caption2).foregroundStyle(.tertiary) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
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
                Text(group.name).font(.headline).lineLimit(1)
                Text(group.members.compactMap { hub.bot($0)?.name }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if group.unread { Circle().fill(Theme.accent).frame(width: 9, height: 9) }
            Text(When.short(group.at)).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func threadRow(_ hub: MachineHub, _ thread: BotThread) -> some View {
        HStack(spacing: 14) {
            AgentPicture(hub: hub, agent: thread.agent, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(thread.title).lineLimit(1)
                Text(hub.bot(thread.agent)?.name ?? "").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if thread.status == "working" { ProgressView().controlSize(.small) }
            if thread.unread { Circle().fill(Theme.accent).frame(width: 9, height: 9) }
            Text(When.short(thread.updatedAt)).font(.caption).foregroundStyle(.tertiary)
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
        ContentUnavailableView("Esa computadora no está conectada", systemImage: "desktopcomputer").background(Backdrop())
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
                    Text(hub.bot(request.agent)?.name ?? "Un agente").font(.subheadline.weight(.semibold))
                }
                Label(request.kind == "approve" ? "Pide permiso" : "Te pregunta", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.warn)
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) }
            }
            Text(verbatim: request.question).textSelection(.enabled)
            if let details = request.details, details != "{}", details != "null" {
                Button {
                    withAnimation(.snappy) { showsDetails.toggle() }
                } label: {
                    Label(showsDetails ? "Ocultar detalles" : "Ver detalles", systemImage: showsDetails ? "chevron.up" : "chevron.down").font(.footnote.weight(.medium))
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                if showsDetails {
                    ScrollView {
                        Text(verbatim: details).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 190).padding(10).background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            if request.desktopOnly {
                Label("Se aprueba en la computadora", systemImage: "desktopcomputer").font(.footnote).foregroundStyle(.secondary)
            } else if request.kind == "approve" {
                HStack(spacing: 8) {
                    Button("Permitir") { send(AnswerRequest(id: request.id, allow: true)) }.buttonStyle(PillButtonStyle(tint: Theme.action))
                    if request.always { Button("Siempre") { send(AnswerRequest(id: request.id, allow: true, always: true)) }.buttonStyle(PillButtonStyle()) }
                    Button("Rechazar") { send(AnswerRequest(id: request.id, allow: false)) }.buttonStyle(PillButtonStyle(color: Theme.bad))
                }
            } else {
                ForEach(Array(request.options.enumerated()), id: \.offset) { _, option in
                    Button { send(AnswerRequest(id: request.id, text: option)) } label: { Text(verbatim: option).frame(maxWidth: .infinity, alignment: .leading) }
                        .buttonStyle(PillButtonStyle())
                }
                HStack {
                    TextField("Tu respuesta", text: $draft, axis: .vertical).padding(.horizontal, 14).padding(.vertical, 9).glass(19)
                    Button { send(AnswerRequest(id: request.id, text: draft)) } label: { RoundIcon(symbol: "arrow.up", size: 38, tint: Theme.action) }
                        .buttonStyle(.plain).accessibilityLabel("Responder")
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.warn) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(24, tint: Theme.warn.opacity(0.13))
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
