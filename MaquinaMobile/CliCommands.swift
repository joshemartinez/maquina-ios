import SwiftUI

/// One thing an agent takes after `/` (or `$`, for Codex skills), as the PC lists it for the agent of a pane.
struct CliCommand: Decodable, Identifiable, Hashable, Sendable {
    let name: String
    let description: String
    let argument: String
    let group: String
    let trigger: String

    var id: String { typed }
    var typed: String { trigger + name }
    /// What goes to the message when chosen: ready to send, or waiting for its argument.
    var draft: String { argument.isEmpty ? typed : typed + " " }
}

extension CliCommand {
    private enum Key: String, CodingKey { case name, description, argument, group, trigger }

    /// Agents describe their own commands with more or less detail: only the name is needed.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init(name: try values.decode(String.self, forKey: .name),
                  description: try values.decodeIfPresent(String.self, forKey: .description) ?? "",
                  argument: try values.decodeIfPresent(String.self, forKey: .argument) ?? "",
                  group: try values.decodeIfPresent(String.self, forKey: .group) ?? "Comandos",
                  trigger: try values.decodeIfPresent(String.self, forKey: .trigger) ?? "/")
    }
}

@MainActor
final class CommandCatalog: ObservableObject {
    private struct Reply: Decodable, Sendable { let commands: [CliCommand] }

    @Published private(set) var commands: [CliCommand] = []
    @Published private(set) var loading = false
    @Published private(set) var problem: String?
    let client: MobileClient
    let pane: String
    /// PCs from before 2.5 do not list them.
    let available: Bool

    init(client: MobileClient, pane: String, available: Bool) {
        self.client = client
        self.pane = pane
        self.available = available
    }

    func load() async {
        guard available else { return }
        loading = true
        defer { loading = false }
        do {
            let reply: Reply = try await client.request("terminal_command", body: TerminalCommand(op: "commands", pane: pane))
            commands = reply.commands
            problem = nil
        } catch {
            if !Task.isCancelled { problem = readableError(error) }
        }
    }

    /// Commands for what is being written: those that begin like it, then those that contain it.
    func matches(_ draft: String) -> [CliCommand] { Self.matches(draft, in: commands) }

    static func matches(_ draft: String, in commands: [CliCommand]) -> [CliCommand] {
        guard let mark = draft.first, mark == "/" || mark == "$", !draft.contains(where: \.isWhitespace) else { return [] }
        let query = draft.dropFirst().lowercased()
        let same = commands.filter { $0.trigger == String(mark) }
        guard !query.isEmpty else { return same }
        let begin = same.filter { $0.name.lowercased().hasPrefix(query) }
        if begin.count == 1, begin[0].name.lowercased() == query { return [] }
        return begin + same.filter { !$0.name.lowercased().hasPrefix(query) && $0.name.lowercased().contains(query) }
    }
}

private struct CommandRow: View {
    let command: CliCommand

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(command.typed).font(.callout.weight(.semibold).monospaced())
                if !command.argument.isEmpty {
                    Text(command.argument).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            if !command.description.isEmpty {
                Text(command.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// While a `/` is being written: what it can become.
struct CommandSuggestions: View {
    @ObservedObject var catalog: CommandCatalog
    @Binding var draft: String

    var body: some View {
        let found = Array(catalog.matches(draft).prefix(40))
        if !found.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found) { command in
                        Button { draft = command.draft } label: {
                            CommandRow(command: command).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: min(196, CGFloat(found.count) * 50))
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

/// Every command of an agent, by group, with a search.
struct CommandList: View {
    @ObservedObject var catalog: CommandCatalog
    let agent: String
    let choose: (CliCommand) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var groups: [(name: String, commands: [CliCommand])] {
        let shown = catalog.commands.filter {
            search.isEmpty || $0.name.localizedStandardContains(search) || $0.description.localizedStandardContains(search)
        }
        var order: [String] = []
        for command in shown where !order.contains(command.group) { order.append(command.group) }
        return order.map { group in (group, shown.filter { $0.group == group }) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.name) { group in
                    Section(group.name) {
                        ForEach(group.commands) { command in
                            Button {
                                dismiss()
                                choose(command)
                            } label: { CommandRow(command: command) }
                            .buttonStyle(.plain)
                        }
                    }
                    .nightRow()
                }
                if groups.isEmpty {
                    if !search.isEmpty {
                        ContentUnavailableView.search(text: search)
                    } else if catalog.loading {
                        ProgressView().frame(maxWidth: .infinity).nightRow()
                    } else {
                        ContentUnavailableView {
                            Label(catalog.problem == nil ? "Sin comandos" : "No se pudieron cargar", systemImage: "slash.circle")
                        } description: {
                            Text(catalog.problem ?? "Maquina no conoce los comandos de \(agent). Puedes escribirlos igualmente.")
                        } actions: {
                            Button("Reintentar") { Task { await catalog.load() } }
                        }
                    }
                }
            }
            .nightList()
            .searchable(text: $search, prompt: "Buscar un comando")
            .navigationTitle("Comandos de \(agent)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
        .task { if catalog.commands.isEmpty { await catalog.load() } }
    }
}
