import SwiftUI

struct AgentProfile: Decodable, Sendable {
    let id: String
    var name: String
    var title: String
    var description: String
    var instructions: String
    let connection: String
    let engine: String
    let model: String
    let effort: String
    var permission: String
    let paused: Bool
    let folders: [String]
    var avatar: BotLook?
    /// Missing on a computer whose Maquina cannot change looks and folders from here
    var looks: Bool?
}

struct ProfileChange: Encodable, Sendable {
    var id = ""
    var name: String?
    var title: String?
    var description: String?
    var instructions: String?
    var engine: String?
    var model: String?
    var effort: String?
    var permission: String?
    var paused: Bool?
    var avatar: BotLook?
    var folders: [String]?
}

struct CreatedReply: Decodable, Sendable { let id: String }

private struct MemoryRequest: Encodable, Sendable {
    let agent: String
    var op = ""
    var text: String?
    var id: String?
}

private struct MemoryPage: Decodable, Sendable {
    struct Entry: Decodable, Identifiable, Sendable {
        let id: String
        let text: String
        let at: Double
    }

    let memories: [Entry]
}

private struct ExtensionRequest: Encodable, Sendable {
    let agent: String
    var name: String?
    var enabled = false
}

private struct ExtensionPage: Decodable, Sendable {
    struct Server: Decodable, Identifiable, Sendable {
        let name: String
        let enabled: Bool
        let remote: Bool
        var id: String { name }
    }

    struct Skill: Decodable, Identifiable, Sendable {
        let name: String
        let description: String
        let instructions: String
        var id: String { name }
    }

    let servers: [Server]
    let skills: [Skill]
}

enum Permission {
    static let all = ["ask", "edits", "full"]

    static func label(_ id: String) -> String {
        switch id {
        case "edits": "Editar sin preguntar"
        case "full": "Acceso completo"
        default: "Preguntar siempre"
        }
    }
}

/// Who the agent is: its conversations, how it thinks, what it remembers and what it can use.
struct AgentDetailView: View {
    let hub: MachineHub
    let agent: String
    @State private var profile: AgentProfile?
    @State private var problem: String?
    @State private var picksModel = false
    @State private var editing = false
    @State private var dressing = false
    @State private var placing = false
    @State private var deleting = false
    @Environment(\.dismiss) private var dismiss

    private var bot: Bot? { hub.bot(agent) }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Button { dressing = true } label: {
                        AgentPicture(hub: hub, agent: agent, size: 108)
                            .overlay(alignment: .bottomTrailing) { if profile?.looks == true { RoundIcon(symbol: "paintbrush.pointed.fill", size: 34, tint: Theme.action) } }
                    }
                    .disabled(profile?.looks != true)
                    .accessibilityLabel("Cambiar aspecto")
                    Text(bot?.name ?? "Agente").font(.title.bold())
                    if let role = bot?.role, !role.isEmpty { Text(role).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    HStack(spacing: 7) {
                        StatusDot(color: bot?.statusColor ?? .secondary, pulsing: bot?.isWorking == true)
                        Text(bot?.statusLabel ?? "").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    NavigationLink(value: Place.chat(machine: hub.id, agent: agent, thread: "new")) { Label("Conversación nueva", systemImage: "square.and.pencil") }
                    Button { save(ProfileChange(id: agent, paused: !(bot?.paused ?? false))) } label: {
                        Label(bot?.paused == true ? "Reanudar" : "Pausar", systemImage: bot?.paused == true ? "play.fill" : "pause.fill")
                    }
                }
                .buttonStyle(PillButtonStyle())
                if let problem { ProblemLabel(problem) }
                if let profile {
                    GlassSection("Cómo trabaja", footer: profile.looks == true ? nil : "Para cambiar su aspecto y sus carpetas desde aquí, actualiza Maquina en la computadora.") {
                        Button { picksModel = true } label: { InfoRow(symbol: "cpu", title: "Modelo", detail: modelLabel(profile)) }
                        RowLine(inset: 56)
                        Menu {
                            Picker("Permisos", selection: Binding(get: { profile.permission }, set: { save(ProfileChange(id: agent, permission: $0)) })) {
                                ForEach(Permission.all, id: \.self) { Text(Permission.label($0)).tag($0) }
                            }
                        } label: { InfoRow(symbol: "hand.raised", title: "Permisos", detail: Permission.label(profile.permission)) }
                        RowLine(inset: 56)
                        Button { editing = true } label: { InfoRow(symbol: "text.quote", title: "Nombre e instrucciones", detail: profile.description) }
                        if profile.looks == true {
                            RowLine(inset: 56)
                            Button { dressing = true } label: { InfoRow(symbol: "paintbrush", title: "Aspecto", detail: "Bot, colores y acabado") }
                            if profile.connection != "api" {
                                RowLine(inset: 56)
                                Button { placing = true } label: { InfoRow(symbol: "folder", title: "Carpetas de trabajo", detail: FolderName.summary(profile.folders)) }
                            }
                        }
                    }
                    GlassSection("Lo que sabe y usa") {
                        NavigationLink { MemoryView(hub: hub, agent: agent) } label: { InfoRow(symbol: "brain", title: "Memoria") }
                        RowLine(inset: 56)
                        NavigationLink { ExtensionsView(hub: hub, agent: agent) } label: { InfoRow(symbol: "puzzlepiece.extension", title: "Habilidades y conexiones") }
                        RowLine(inset: 56)
                        NavigationLink { RoutineList(only: agent, hub: hub).navigationTitle("Rutinas") } label: { InfoRow(symbol: "clock.arrow.circlepath", title: "Rutinas") }
                    }
                    conversations
                    GlassSection {
                        Button { deleting = true } label: { InfoRow(symbol: "trash", title: "Eliminar agente", tint: Theme.bad) { EmptyView() } }
                    }
                } else if problem == nil { ProgressView() }
            }
            .buttonStyle(.plain)
            .padding(18)
        }
        .background(Backdrop())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task(id: hub.tick) { await load() }
        .sheet(isPresented: $picksModel) { ModelPicker(hub: hub, agent: agent) }
        .sheet(isPresented: $editing) { if let profile { EditAgentView(hub: hub, profile: profile) } }
        .sheet(isPresented: $dressing) {
            LookEditor(hub: hub, look: profile?.avatar) { look, _ in
                try await hub.act("bot_save", ProfileChange(id: agent, avatar: look ?? BotLook.absent))
            }
        }
        .sheet(isPresented: $placing) {
            FoldersEditor(hub: hub, folders: profile?.folders ?? []) { folders in
                try await hub.act("bot_save", ProfileChange(id: agent, folders: folders))
            }
        }
        .confirmationDialog("¿Eliminar a \(bot?.name ?? "este agente")?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                Task {
                    do {
                        try await hub.act("bot_delete", AgentRequest(agent: agent))
                        AppModel.shared.path.removeAll()
                    } catch { problem = readableError(error) }
                }
            }
        } message: { Text("Se borran su memoria y sus conversaciones en la computadora. No se puede deshacer.") }
    }

    @ViewBuilder
    private var conversations: some View {
        let threads = (hub.board?.threads ?? []).filter { $0.agent == agent }
        if !threads.isEmpty {
            GlassSection("Conversaciones") {
                ForEach(threads.prefix(15)) { thread in
                    NavigationLink(value: Place.chat(machine: hub.id, agent: agent, thread: thread.id)) {
                        InfoRow(symbol: thread.unread ? "circle.fill" : "bubble.left", title: thread.title, detail: When.long(thread.updatedAt))
                    }
                    if thread.id != threads.prefix(15).last?.id { RowLine(inset: 56) }
                }
            }
        }
    }

    private func modelLabel(_ profile: AgentProfile) -> String {
        let model = profile.model == "default" ? "Automático" : profile.model
        return "\(profile.engine.capitalized) · \(model)" + (profile.effort == "default" ? "" : " · \(profile.effort)")
    }

    private func load() async {
        do {
            profile = try await hub.client.request("bot_profile", body: AgentRequest(agent: agent))
            problem = nil
        } catch { if !Task.isCancelled { problem = readableError(error) } }
    }

    private func save(_ change: ProfileChange) {
        Haptics.tap()
        Task {
            do { try await hub.act("bot_save", change) } catch { problem = readableError(error) }
            await load()
        }
    }
}

private struct EditAgentView: View {
    let hub: MachineHub
    @State var profile: AgentProfile
    @State private var problem: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") { TextField("Nombre", text: $profile.name) }.nightRow()
                Section("A qué se dedica") { TextField("Rol", text: $profile.title); TextField("Descripción", text: $profile.description, axis: .vertical).lineLimit(1...5) }.nightRow()
                Section("Instrucciones") { TextField("Cómo debe trabajar y responder", text: $profile.instructions, axis: .vertical).lineLimit(6...24) }.nightRow()
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .navigationTitle("Editar agente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        saving = true
                        Task {
                            defer { saving = false }
                            do {
                                try await hub.act("bot_save", ProfileChange(id: profile.id, name: profile.name, title: profile.title, description: profile.description, instructions: profile.instructions))
                                dismiss()
                            } catch { problem = readableError(error) }
                        }
                    }
                    .disabled(saving || profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Model

private struct ModelsRequest: Encodable, Sendable {
    var engine: String?
    var model: String?
}

private struct Choice: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

private struct EnginePage: Decodable, Sendable { let engines: [Choice] }
private struct ModelPage: Decodable, Sendable {
    let models: [Choice]
    let efforts: [String]
}

struct ModelPicker: View {
    let hub: MachineHub
    let agent: String
    @State private var profile: AgentProfile?
    @State private var engines: [Choice] = []
    @State private var page: ModelPage?
    @State private var search = ""
    @State private var problem: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
                if let profile {
                    if profile.connection == "api" {
                        Section { Text("Este agente usa \(profile.engine.capitalized) con una clave de API. Cambia el proveedor en la computadora.").foregroundStyle(.secondary) }.nightRow()
                    } else {
                        Section("Motor") { ForEach(engines) { engine in option(engine.name, chosen: profile.engine == engine.id) { change(ProfileChange(id: agent, engine: engine.id)) } } }.nightRow()
                        if let page {
                            if !page.efforts.isEmpty {
                                Section("Esfuerzo de razonamiento") {
                                    Picker("Esfuerzo", selection: Binding(get: { profile.effort }, set: { change(ProfileChange(id: agent, effort: $0)) })) {
                                        Text("Automático").tag("default")
                                        ForEach(page.efforts.filter { $0 != "default" }, id: \.self) { Text($0.capitalized).tag($0) }
                                    }
                                }
                                .nightRow()
                            }
                            Section("Modelo") {
                                if search.isEmpty { option("Automático", chosen: profile.model == "default") { change(ProfileChange(id: agent, model: "default")) } }
                                ForEach(page.models.filter { $0.id != "default" && (search.isEmpty || $0.name.localizedStandardContains(search) || $0.id.localizedStandardContains(search)) }) { model in
                                    option(model.name, chosen: profile.model == model.id) { change(ProfileChange(id: agent, model: model.id)) }
                                }
                            }
                            .nightRow()
                        } else if problem == nil { ProgressView("Buscando modelos…").nightRow() }
                    }
                } else if problem == nil { ProgressView().nightRow() }
            }
            .nightList()
            .searchable(text: $search, prompt: "Buscar modelo")
            .navigationTitle("Modelo")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(busy)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .task { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private func option(_ name: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(name).foregroundStyle(.primary); Spacer(); if chosen { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func load() async {
        do {
            let profile: AgentProfile = try await hub.client.request("bot_profile", body: AgentRequest(agent: agent))
            self.profile = profile
            guard profile.connection != "api" else { return }
            if engines.isEmpty { let page: EnginePage = try await hub.client.request("bot_models", body: ModelsRequest()); engines = page.engines }
            page = try await hub.client.request("bot_models", body: ModelsRequest(engine: profile.engine, model: profile.model), within: .seconds(60))
        } catch { if !Task.isCancelled { problem = readableError(error) } }
    }

    private func change(_ change: ProfileChange) {
        busy = true
        problem = nil
        if change.engine != nil { page = nil }
        Task {
            do { try await hub.act("bot_save", change) } catch { problem = readableError(error) }
            await load()
            busy = false
        }
    }
}

// MARK: - Memory and extensions

private struct MemoryView: View {
    let hub: MachineHub
    let agent: String
    @State private var page: MemoryPage?
    @State private var problem: String?
    @State private var adding = false
    @State private var text = ""

    var body: some View {
        List {
            if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            if let page {
                if page.memories.isEmpty {
                    ContentUnavailableView("Aún no recuerda nada", systemImage: "brain", description: Text("Lo que aprenda de ti aparecerá aquí.")).listRowBackground(Color.clear)
                }
                ForEach(page.memories.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 5) { Text(entry.text).textSelection(.enabled); Text(When.long(entry.at)).font(.caption).foregroundStyle(.tertiary) }
                        .swipeActions { Button("Olvidar", systemImage: "trash", role: .destructive) { run(MemoryRequest(agent: agent, op: "forget", id: entry.id)) } }
                }
                .nightRow()
            } else if problem == nil { ProgressView().nightRow() }
        }
        .nightList()
        .navigationTitle("Memoria")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Añadir", systemImage: "plus") { text = ""; adding = true } } }
        .task { run(MemoryRequest(agent: agent)) }
        .alert("Algo que debe recordar", isPresented: $adding) {
            TextField("Prefiero respuestas cortas", text: $text)
            Button("Guardar") { run(MemoryRequest(agent: agent, op: "add", text: text)) }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func run(_ request: MemoryRequest) {
        Task {
            do { page = try await hub.client.request("bot_memory", body: request); problem = nil } catch { problem = readableError(error) }
        }
    }
}

private struct ExtensionsView: View {
    let hub: MachineHub
    let agent: String
    @State private var page: ExtensionPage?
    @State private var problem: String?

    var body: some View {
        List {
            if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            if let page {
                Section {
                    if page.servers.isEmpty { Text("Ninguna todavía").foregroundStyle(.secondary) }
                    ForEach(page.servers) { server in
                        Toggle(isOn: Binding(get: { server.enabled }, set: { run(ExtensionRequest(agent: agent, name: server.name, enabled: $0)) })) {
                            Label(server.name, systemImage: server.remote ? "cloud" : "shippingbox")
                        }
                    }
                } header: { Text("Conexiones") } footer: { Text("Para añadir una, pídeselo al agente o hazlo en la computadora.") }
                .nightRow()
                Section("Habilidades") {
                    if page.skills.isEmpty { Text("Ninguna todavía").foregroundStyle(.secondary) }
                    ForEach(page.skills) { skill in
                        DisclosureGroup {
                            Text(skill.instructions).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) { Text(skill.name); Text(skill.description).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                        }
                    }
                }
                .nightRow()
            } else if problem == nil { ProgressView().nightRow() }
        }
        .nightList()
        .navigationTitle("Habilidades")
        .task { run(ExtensionRequest(agent: agent)) }
    }

    private func run(_ request: ExtensionRequest) {
        Task {
            do { page = try await hub.client.request("bot_extensions", body: request); problem = nil } catch { problem = readableError(error) }
        }
    }
}

// MARK: - New agent and new group

private struct MachinePicker: View {
    @Binding var machine: String

    var body: some View {
        let hubs = AppModel.shared.hubs
        if hubs.count > 1 {
            Section { Picker("Computadora", selection: $machine) { ForEach(hubs) { Text($0.name).tag($0.id) } } }.nightRow()
        }
    }
}

struct NewAgentView: View {
    @State private var machine = AppModel.shared.hubs.first?.id ?? ""
    @State private var name = ""
    @State private var role = ""
    @State private var instructions = ""
    @State private var look: BotLook?
    @State private var picture: UIImage?
    @State private var folders: [String] = []
    /// Whether that computer takes looks and folders from the phone
    @State private var dresses = false
    @State private var dressing = false
    @State private var placing = false
    @State private var problem: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                MachinePicker(machine: $machine)
                Section("¿Cómo se llama?") { TextField("Nora", text: $name) }.nightRow()
                Section("¿A qué se dedica?") { TextField("Revisa mis correos y prepara respuestas", text: $role) }.nightRow()
                Section("Instrucciones (opcional)") { TextField("Tono, límites, qué debe hacer primero…", text: $instructions, axis: .vertical).lineLimit(4...14) }.nightRow()
                if dresses {
                    Section {
                        Button { dressing = true } label: {
                            HStack(spacing: 14) {
                                Group {
                                    if let picture { Image(uiImage: picture).resizable().scaledToFit() } else { Image(systemName: "paintbrush").foregroundStyle(Theme.accent) }
                                }
                                .frame(width: 34, height: 34)
                                Text("Aspecto").foregroundStyle(.primary)
                                Spacer()
                                Text(look == nil ? "Elegir" : "Cambiar").foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        Button { placing = true } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "folder").foregroundStyle(Theme.accent).frame(width: 34, height: 34)
                                Text("Carpetas de trabajo").foregroundStyle(.primary)
                                Spacer()
                                Text(folders.isEmpty ? "Elegir" : FolderName.summary(folders)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                    .nightRow()
                }
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .task(id: machine) {
                (look, picture, folders, dresses) = (nil, nil, [], false)
                let info: ComputerInfo? = try? await AppModel.shared.hub(machine)?.client.request("info")
                if !Task.isCancelled { dresses = info?.features.contains("looks") == true }
            }
            .sheet(isPresented: $dressing) {
                if let hub = AppModel.shared.hub(machine) {
                    LookEditor(hub: hub, look: look) { chosen, image in (look, picture) = (chosen, image) }
                }
            }
            .sheet(isPresented: $placing) {
                if let hub = AppModel.shared.hub(machine) {
                    FoldersEditor(hub: hub, folders: folders) { folders = $0 }
                }
            }
            .navigationTitle("Nuevo agente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Crear", action: create).disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func create() {
        guard let hub = AppModel.shared.hub(machine) else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let created: CreatedReply = try await hub.client.request("bot_save", body: ProfileChange(name: name, title: role, instructions: instructions, avatar: look, folders: folders.isEmpty ? nil : folders))
                try? await hub.refresh()
                dismiss()
                AppModel.shared.open(.chat(machine: hub.id, agent: created.id, thread: ""))
            } catch { problem = readableError(error) }
        }
    }
}

private struct GroupCreation: Encodable, Sendable {
    let name: String
    let purpose: String
    let members: [String]
}

struct NewGroupView: View {
    @State private var machine = AppModel.shared.hubs.first?.id ?? ""
    @State private var name = ""
    @State private var purpose = ""
    @State private var members: [String] = []
    @State private var problem: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                MachinePicker(machine: $machine).onChange(of: machine) { members = [] }
                Section("Grupo") { TextField("Nombre", text: $name); TextField("Para qué es", text: $purpose) }.nightRow()
                Section {
                    ForEach(AppModel.shared.hub(machine)?.bots ?? []) { bot in
                        Button {
                            if let index = members.firstIndex(of: bot.id) { members.remove(at: index) } else { members.append(bot.id) }
                        } label: {
                            HStack(spacing: 12) {
                                AgentPicture(hub: AppModel.shared.hub(machine), agent: bot.id, size: 34)
                                Text(bot.name)
                                Spacer()
                                Image(systemName: members.contains(bot.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(members.contains(bot.id) ? Theme.accent : .secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: { Text("Agentes") } footer: { Text("El primero que elijas coordina a los demás.") }
                .nightRow()
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .nightList()
            .navigationTitle("Nuevo grupo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Crear", action: create).disabled(saving || name.isEmpty || members.isEmpty) }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func create() {
        guard let hub = AppModel.shared.hub(machine) else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let created: CreatedReply = try await hub.client.request("group_new", body: GroupCreation(name: name, purpose: purpose, members: members))
                try? await hub.refresh()
                dismiss()
                AppModel.shared.open(.group(machine: hub.id, id: created.id))
            } catch { problem = readableError(error) }
        }
    }
}
