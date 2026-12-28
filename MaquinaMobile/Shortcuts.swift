import AppIntents

struct AgentEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Agente")
    static let defaultQuery = AgentQuery()
    /// «machine/agent»
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct AgentQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AgentEntity] { try await all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [AgentEntity] { try await all() }

    @MainActor
    private func all() async throws -> [AgentEntity] {
        for hub in AppModel.shared.hubs where hub.board == nil { try? await hub.refresh() }
        return AppModel.shared.hubs.flatMap { hub in hub.bots.map { AgentEntity(id: "\(hub.id)/\($0.id)", name: $0.name) } }
    }
}

struct SendToAgentIntent: AppIntent {
    static let title: LocalizedStringResource = "Enviar mensaje a un agente"
    static let description = IntentDescription("Manda un mensaje a uno de tus agentes de Maquina.")
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @Parameter(title: "Agente") var agent: AgentEntity
    @Parameter(title: "Mensaje", requestValueDialog: "¿Qué le digo?") var message: String

    static var parameterSummary: some ParameterSummary { Summary("Enviar \(\.$message) a \(\.$agent)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let parts = agent.id.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let hub = AppModel.shared.hub(parts[0]) else { throw ConnectionError.unreachable }
        let _: SendReply = try await hub.client.request("send", body: SendRequest(agent: parts[1], thread: "", requestId: UUID(), text: message))
        return .result(dialog: "Se lo dije a \(agent.name).")
    }
}

struct OpenAgentIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir un agente"
    static let openAppWhenRun = true

    @Parameter(title: "Agente") var agent: AgentEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let parts = agent.id.split(separator: "/", maxSplits: 1).map(String.init)
        if parts.count == 2 { AppModel.shared.open(.chat(machine: parts[0], agent: parts[1], thread: "")) }
        return .result()
    }
}

struct MaquinaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SendToAgentIntent(), phrases: ["Pregunta a \(.applicationName)", "Envía un mensaje con \(.applicationName)"], shortTitle: "Enviar mensaje", systemImageName: "bubble.left.fill")
        AppShortcut(intent: OpenAgentIntent(), phrases: ["Abre un agente en \(.applicationName)"], shortTitle: "Abrir agente", systemImageName: "sparkles")
    }
}
