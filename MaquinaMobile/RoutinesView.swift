import SwiftUI

/// When a routine runs, as the computer stores it.
struct Plan: Codable, Hashable, Sendable {
    /// once, interval, daily, cron or manual
    var kind: String
    var at: Int64?
    var minutes: Int?
    var time: String?
    /// 0 = Monday … 6 = Sunday; empty means every day
    var days: [Int]?
    var expr: String?

    static let dayLetters = ["L", "M", "X", "J", "V", "S", "D"]
    private static let dayNames = ["lun", "mar", "mié", "jue", "vie", "sáb", "dom"]

    var label: String {
        switch kind {
        case "once": return When.long(Double(at ?? 0))
        case "interval":
            let minutes = minutes ?? 0
            if minutes % 1440 == 0, minutes > 0 { return minutes == 1440 ? "Cada día" : "Cada \(minutes / 1440) días" }
            if minutes % 60 == 0, minutes > 0 { return minutes == 60 ? "Cada hora" : "Cada \(minutes / 60) horas" }
            return "Cada \(minutes) minutos"
        case "daily":
            let days = (days ?? []).sorted()
            let when = switch days {
            case [], [0, 1, 2, 3, 4, 5, 6]: "Todos los días"
            case [0, 1, 2, 3, 4]: "De lunes a viernes"
            case [5, 6]: "Fines de semana"
            default: days.compactMap { Self.dayNames.indices.contains($0) ? Self.dayNames[$0] : nil }.joined(separator: ", ").capitalizedFirst
            }
            return "\(when) a las \(time ?? "")"
        case "cron": return "Horario avanzado: \(expr ?? "")"
        default: return "Solo cuando la ejecutes"
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

struct AgentRoutine: Decodable, Identifiable, Hashable, Sendable {
    struct Run: Decodable, Identifiable, Hashable, Sendable {
        let id: String
        let status: String
        let summary: String
        let error: String?
        let thread: String
        let at: Double

        var label: String {
            switch status {
            case "running": "En marcha"
            case "queued": "En cola"
            case "failed": "Falló"
            case "skipped": "Omitida"
            case "interrupted": "Interrumpida"
            case "quiet": "Sin novedades"
            default: "Completada"
            }
        }

        var color: Color {
            switch status {
            case "failed", "interrupted": Theme.bad
            case "running", "queued": Theme.accent
            case "skipped", "quiet": Theme.muted
            default: Theme.good
            }
        }
    }

    let id: String
    let ownerKind: String
    let owner: String
    let name: String
    let instruction: String
    let schedule: Plan
    let runIn: String
    let paused: Bool
    let nextRun: Double?
    let runs: [Run]
}

private struct RoutinePage: Decodable, Sendable { let routines: [AgentRoutine] }
private struct RoutineOperation: Encodable, Sendable { let id: String; let op: String }

private struct RoutineDraft: Encodable, Sendable {
    let id: String
    let owner: String
    let name: String
    let instruction: String
    let schedule: Plan
    let runIn: String
}

struct RoutinesTab: View {
    var body: some View { NavigationStack { RoutineList().mainBar().navigationTitle("Rutinas") } }
}

struct RoutineList: View {
    /// Only the routines of this agent
    var only: String?
    var hub: MachineHub?
    @State private var routines: [String: [AgentRoutine]] = [:]
    @State private var problem: String?
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let id = UUID()
        let hub: MachineHub
        let routine: AgentRoutine?
    }

    private var hubs: [MachineHub] { hub.map { [$0] } ?? AppModel.shared.hubs }

    private func shown(_ hub: MachineHub) -> [AgentRoutine] {
        (routines[hub.id] ?? []).filter { only == nil || $0.owner == only }.sorted { ($0.paused ? 1 : 0, $0.nextRun ?? .infinity) < ($1.paused ? 1 : 0, $1.nextRun ?? .infinity) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if let problem { ProblemLabel(problem) }
                ForEach(hubs) { hub in
                    if hubs.count > 1 { Text(hub.name).font(.ui(.subheadline, .medium)).foregroundStyle(Theme.muted) }
                    ForEach(shown(hub)) { routine in card(hub, routine) }
                }
                if hubs.allSatisfy({ routines[$0.id] != nil && shown($0).isEmpty }) {
                    Blank("Sin rutinas", systemImage: "clock.arrow.circlepath",
                                           description: Text("Pídele a un agente «cada mañana a las 8, resume mis pendientes», o créala con +."))
                        .padding(.top, 60)
                }
            }
            .padding(18)
        }
        .background(Backdrop())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { if let hub = hubs.first { editing = Editing(hub: hub, routine: nil) } } label: { IconTile(symbol: "plus", size: 36) }
                    .buttonStyle(.plain).disabled(hubs.isEmpty).accessibilityLabel("Nueva rutina")
            }
            .flat()
        }
        .refreshable { await load() }
        .task(id: hubs.map(\.tick)) { await load() }
        .sheet(item: $editing) { item in RoutineEditor(hub: item.hub, routine: item.routine, owner: only) { await load() } }
    }

    private func card(_ hub: MachineHub, _ routine: AgentRoutine) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                AgentPicture(hub: hub, agent: routine.owner, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name).font(.ui(.headline)).lineLimit(1)
                    Text(routine.schedule.label).font(.ui(.subheadline)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                Toggle("Activa", isOn: Binding(get: { !routine.paused }, set: { run(hub, routine, $0 ? "resume" : "pause") })).labelsHidden()
            }
            Text(routine.instruction).font(.ui(.subheadline)).foregroundStyle(Theme.muted).lineLimit(3)
            if let next = routine.nextRun, !routine.paused { IconLabel("Próxima: \(When.long(next))", systemImage: "clock").font(.ui(.footnote)).foregroundStyle(Theme.faint) }
            if let last = routine.runs.max(by: { $0.at < $1.at }) {
                HStack(spacing: 7) {
                    Circle().fill(last.color).frame(width: 7, height: 7)
                    Text("\(last.label) · \(When.long(last.at))" + ((last.error ?? last.summary).isEmpty ? "" : " · \(last.error ?? last.summary)")).lineLimit(2)
                }
                .font(.ui(.footnote)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 8) {
                Button { run(hub, routine, "run") } label: { IconLabel("Ejecutar ahora", systemImage: "play.fill") }
                Button { editing = Editing(hub: hub, routine: routine) } label: { IconLabel("Editar", systemImage: "pencil") }
            }
            .buttonStyle(PillButtonStyle())
        }
        .padding(14)
        .panel()
        .opacity(routine.paused ? 0.65 : 1)
        .contextMenu { Button("Eliminar", systemImage: "trash", role: .destructive) { run(hub, routine, "delete") } }
    }

    private func load() async {
        for hub in hubs {
            do {
                let page: RoutinePage = try await hub.client.request("routines")
                guard !Task.isCancelled else { return }
                routines[hub.id] = page.routines
                problem = nil
            } catch { if !Task.isCancelled { problem = readableError(error) } }
        }
    }

    private func run(_ hub: MachineHub, _ routine: AgentRoutine, _ op: String) {
        Haptics.tap()
        Task {
            do { try await hub.act("routine_action", RoutineOperation(id: routine.id, op: op)) } catch { problem = readableError(error) }
            await load()
        }
    }
}

private struct RoutineEditor: View {
    let hub: MachineHub
    let routine: AgentRoutine?
    let saved: @MainActor () async -> Void
    @State private var owner: String
    @State private var name: String
    @State private var instruction: String
    @State private var kind: String
    @State private var time: Date
    @State private var date: Date
    @State private var days: Set<Int>
    @State private var minutes: Int
    @State private var expr: String
    @State private var apart: Bool
    @State private var problem: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    init(hub: MachineHub, routine: AgentRoutine?, owner: String?, saved: @escaping @MainActor () async -> Void) {
        self.hub = hub
        self.routine = routine
        self.saved = saved
        let plan = routine?.schedule ?? Plan(kind: "daily", time: "08:00", days: [])
        _owner = State(initialValue: routine?.owner ?? owner ?? hub.bots.first?.id ?? "")
        _name = State(initialValue: routine?.name ?? "")
        _instruction = State(initialValue: routine?.instruction ?? "")
        _kind = State(initialValue: plan.kind)
        let parts = (plan.time ?? "08:00").split(separator: ":").compactMap { Int($0) }
        _time = State(initialValue: Calendar.current.date(bySettingHour: parts.first ?? 8, minute: parts.last ?? 0, second: 0, of: Date()) ?? Date())
        _date = State(initialValue: plan.at.map { Date(timeIntervalSince1970: Double($0) / 1000) } ?? Date().addingTimeInterval(3600))
        _days = State(initialValue: Set(plan.days ?? []))
        _minutes = State(initialValue: plan.minutes ?? 60)
        _expr = State(initialValue: plan.expr ?? "0 8 * * *")
        _apart = State(initialValue: routine?.runIn == "thread")
    }

    private var plan: Plan {
        switch kind {
        case "once": return Plan(kind: kind, at: Int64(date.timeIntervalSince1970 * 1000))
        case "interval": return Plan(kind: kind, minutes: minutes)
        case "daily":
            let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
            return Plan(kind: kind, time: String(format: "%02d:%02d", parts.hour ?? 8, parts.minute ?? 0), days: days.sorted())
        case "cron": return Plan(kind: kind, expr: expr)
        default: return Plan(kind: "manual")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Resumen de la mañana", text: $name)
                    if routine?.ownerKind != "channel" { Picker("Agente", selection: $owner) { ForEach(hub.bots) { Text($0.name).tag($0.id) } } }
                }
                .pageRow()
                Section(titled: "Qué debe hacer") { TextField("Revisa mis pendientes y dime los tres más importantes", text: $instruction, axis: .vertical).lineLimit(3...12) }.pageRow()
                Section {
                    Picker("Se ejecuta", selection: $kind) {
                        Text("A una hora").tag("daily"); Text("Cada cierto tiempo").tag("interval"); Text("Una sola vez").tag("once")
                        Text("Solo a mano").tag("manual"); Text("Avanzado").tag("cron")
                    }
                    switch kind {
                    case "daily":
                        DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute)
                        HStack {
                            ForEach(0..<7, id: \.self) { day in
                                Button { if days.contains(day) { days.remove(day) } else { days.insert(day) } } label: {
                                    Text(Plan.dayLetters[day]).font(.ui(.subheadline, .strong)).frame(maxWidth: .infinity, minHeight: 36)
                                        .foregroundStyle(days.isEmpty || days.contains(day) ? Theme.accentInk : Theme.muted)
                                        .background(days.isEmpty || days.contains(day) ? Theme.accent : Theme.raised, in: Theme.shape(9))
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(days.contains(day) ? .isSelected : [])
                            }
                        }
                    case "interval":
                        Picker("Cada", selection: $minutes) {
                            ForEach(Array(Set([5, 15, 30, 60, 120, 240, 480, 720, 1440, minutes])).sorted(), id: \.self) { Text(Plan(kind: "interval", minutes: $0).label).tag($0) }
                        }
                    case "once": DatePicker("Cuándo", selection: $date, in: Date()...)
                    case "cron": TextField("0 8 * * 1-5", text: $expr).fontDesign(.monospaced).autocorrectionDisabled().textInputAutocapitalization(.never)
                    default: EmptyView()
                    }
                } header: { Text("Cuándo") } footer: { Text(plan.label) }
                .pageRow()
                if routine?.ownerKind != "channel" {
                    Section { Toggle("En una conversación aparte", isOn: $apart) }.pageRow()
                }
                if let problem { ProblemLabel(problem).listRowBackground(Color.clear) }
            }
            .pageList()
            .navigationTitle(routine == nil ? "Nueva rutina" : "Editar rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty || instruction.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .themed()
    }

    private func save() {
        saving = true
        let draft = RoutineDraft(id: routine?.id ?? "", owner: owner, name: name, instruction: instruction, schedule: plan, runIn: apart ? "thread" : "chat")
        Task {
            defer { saving = false }
            do {
                try await hub.act("routine_save", draft)
                await saved()
                dismiss()
            } catch { problem = readableError(error) }
        }
    }
}
